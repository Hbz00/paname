import Metal
import AppKit
import simd

/// Textures and the material table. Surfaces are synthesised on the GPU at launch, pictures (signs, ironwork, leaves) are drawn.
final class Materials {
    var tex: [MTLTexture] = [], table: [GMaterial] = Array(repeating: GMaterial(), count: M.count)
    let lib: MTLLibrary
    private var pso: [String: MTLComputePipelineState] = [:]
    private let lock = NSLock()
    /// what every picture is worked out with, see `Press`
    static let kernels = [
        "giKernel", "reflKernel", "giPanel", "mirrorPanel", "paneKernel", "panePanel", "volKernel", "nookKernel", "nookPanel", "halfKernel",
        "halfGuide", "giTemporal", "giTemporal2", "atrous", "lampSoft", "reflTemporal", "nookSoft", "groupRefl", "carryKernel", "giList",
        "giPanelList", "mirrorList", "mirrorPanelList", "paneCount", "bloomDown", "bloomUp", "meterKernel", "meterWide",
        "bakeDent"
    ]
    // rough: the two pictures a surface of this size is worked out in, used again for the next one
    private var synthIx: [Int: (UInt32, UInt32)] = [:], rough: [Int: (MTLTexture, MTLTexture)] = [:]
    var exact: Set<UInt32> = []
    init(_ l: MTLLibrary) {
        lib = l
        let w = Materials.solid(255, 255, 255, 255)
        tex = [w, Materials.solid(128, 128, 255, 255)]
    }
    static func solid(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
        var p = [r, g, b, a]
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &p, bytesPerRow: 4)
        return t
    }
    func compute(_ n: String) -> MTLComputePipelineState {
        lock.lock()
        let known = pso[n]
        lock.unlock()
        if let known { return known }
        let function = GPU.program(lib.makeFunction(name: n))
        let p = GPU.program(try? GPU.dev.makeComputePipelineState(function: function))
        lock.lock()
        pso[n] = p
        lock.unlock()
        return p
    }
    func add(_ t: MTLTexture) -> UInt32 {
        tex.append(t)
        return UInt32(tex.count - 1)
    }
    static func blank(_ w: Int, _ h: Int, _ f: MTLPixelFormat, mips: Bool, _ u: MTLTextureUsage) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: mips)
        d.usage = u
        d.storageMode = .private
        return GPU.need(GPU.dev.makeTexture(descriptor: d))
    }
    /// a synthesised tiling surface: colour + height, and normal + roughness + occlusion
    func synth(_ id: Int, _ size: Int, _ k: Float, _ ao: Float = 14) -> (UInt32, UInt32) {
        if let s = synthIx[id] { return s }
        return autoreleasepool {
            if rough[size] == nil {
                rough[size] = (
                    Materials.blank(size, size, .rgba16Float, mips: false, [.shaderRead, .shaderWrite]),
                    Materials.blank(size, size, .r16Float, mips: false, [.shaderRead, .shaderWrite])
                )
            }
            let (a, b) = rough[size]!
            let oa = Materials.blank(size, size, .rgba8Unorm, mips: true, [.shaderRead, .shaderWrite, .pixelFormatView]),
                on = Materials.blank(size, size, .rgba8Unorm, mips: true, [.shaderRead, .shaderWrite])
            let view = GPU.need(oa.makeTextureView(pixelFormat: .rgba8Unorm_srgb))
            GPU.once { [self] cb in
                var u: (UInt32, UInt32, Float, Float) = (UInt32(id), UInt32(size), k, ao)
                for (n, t) in [("bakeA", [a, b]), ("bakeB", [a, b, oa, on])] {
                    let e = GPU.need(cb.makeComputeCommandEncoder())
                    e.setComputePipelineState(compute(n))
                    e.setTextures(t, range: 0..<t.count)
                    e.setBytes(&u, length: 16, index: 0)
                    e.dispatchThreads(
                        MTLSize(width: size, height: size, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
                    e.endEncoding()
                }
                let bl = GPU.need(cb.makeBlitCommandEncoder())
                bl.generateMipmaps(for: view)
                bl.generateMipmaps(for: on)
                bl.endEncoding()
            }
            let r = (add(view), add(on))
            synthIx[id] = r
            return r
        }
    }
    /// a drawn picture. It ends up in the chip's own storage, where it takes less room and is read faster; the drawing is handed over in a buffer that is thrown away
    func picture(_ i: CGImage, srgb: Bool = true, then: ((MTLCommandBuffer, MTLTexture) -> Void)? = nil) -> UInt32 {
        autoreleasepool {
            let w = i.width, h = i.height,
                d = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h, mipmapped: true)
            d.usage = [.shaderRead]
            d.storageMode = .private
            let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
            var px = [UInt8](repeating: 0, count: w * h * 4)
            // the drawing's own bytes are read: when CoreGraphics draws one picture into another it keeps a converted copy for good, 120 MB after all the sheets
            if i.bitsPerPixel == 32, i.bytesPerRow == w * 4, let d = i.dataProvider?.data, CFDataGetLength(d) >= w * h * 4 {
                px.withUnsafeMutableBytes { _ = memcpy($0.baseAddress!, CFDataGetBytePtr(d), w * h * 4) }
                if i.alphaInfo == .noneSkipLast { for k in 0..<(w * h) { px[k * 4 + 3] = 255 } }
            } else {
                px.withUnsafeMutableBytes { b in
                    let c = GPU.need(
                        CGContext(
                            data: b.baseAddress!, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                    c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
            }
            for k in 0..<(w * h) {
                let a = Int(px[k * 4 + 3])
                if a > 0 && a < 255 { for j in 0..<3 { px[k * 4 + j] = UInt8(min(255, Int(px[k * 4 + j]) * 255 / a)) } }
            }
            let raw = GPU.need(GPU.dev.makeBuffer(bytes: px, length: w * h * 4, options: .storageModeShared))
            GPU.once { cb in
                let bl = GPU.need(cb.makeBlitCommandEncoder())
                bl.copy(
                    from: raw, sourceOffset: 0, sourceBytesPerRow: w * 4, sourceBytesPerImage: w * h * 4,
                    sourceSize: MTLSize(width: w, height: h, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0,
                    destinationOrigin: MTLOrigin())
                bl.generateMipmaps(for: t)
                bl.endEncoding()
                then?(cb, t)
            }
            return add(t)
        }
    }
    /// eight upright bars to the metre, for the shadow of a fence
    static func pickets() -> CGImage {
        let c = GPU.need(
            CGContext(
                data: nil, width: 512, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        for k in 0..<8 { c.fill(CGRect(x: 32 + k * 64 - 6, y: 0, width: 12, height: 16)) }
        return GPU.need(c.makeImage())
    }
    /// normal map from a drawn height (red) and roughness (green) picture
    func normals(_ i: CGImage, _ k: Float, _ ao: Float = 10) -> UInt32 {
        autoreleasepool {
            let o = Materials.blank(i.width, i.height, .rgba8Unorm, mips: true, [.shaderRead, .shaderWrite])
            _ = picture(i, srgb: false) { [self] cb, src in
                var u: (UInt32, UInt32, Float, Float) = (0, 0, k, ao)
                let e = GPU.need(cb.makeComputeCommandEncoder())
                e.setComputePipelineState(compute("bakeN"))
                e.setTexture(src, index: 0)
                e.setTexture(o, index: 1)
                e.setBytes(&u, length: 16, index: 0)
                e.dispatchThreads(
                    MTLSize(width: i.width, height: i.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
                e.endEncoding()
                let b = GPU.need(cb.makeBlitCommandEncoder())
                b.generateMipmaps(for: o)
                b.endEncoding()
            }
            tex.removeLast()
            return add(o)
        }
    }
    /// copies a synthesised colour texture back so that drawn facades can use the same stone
    func image(_ t: UInt32) -> CGImage {
        autoreleasepool {
            let x = tex[Int(t)], w = x.width, h = x.height, b = GPU.need(GPU.dev.makeBuffer(length: w * h * 4, options: .storageModeShared))
            GPU.settle()
            GPU.once {
                let e = GPU.need($0.makeBlitCommandEncoder())
                e.copy(
                    from: x, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                    to: b, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4)
                e.endEncoding()
            }
            GPU.settle()
            for i in 0..<(w * h) { b.contents().storeBytes(of: 255, toByteOffset: i * 4 + 3, as: UInt8.self) }
            let context = GPU.need(
                CGContext(
                    data: b.contents(), width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            return GPU.need(context.makeImage())
        }
    }
    struct F {
        static let bark: UInt32 = 1048576, gRoad: UInt32 = 1 << 26, gFoot: UInt32 = 1 << 27, gSlab: UInt32 = 1 << 28,
            gSett: UInt32 = 1 << 29, gKerb: UInt32 = 1 << 30, gPaint: UInt32 = 1 << 31
        static let paved: UInt32 = 4194304, metalMap: UInt32 = 8388608, scan: UInt32 = 16777216
        static let world: UInt32 = 1, ground: UInt32 = 2, window: UInt32 = 4, water: UInt32 = 8, leaf: UInt32 = 16, night: UInt32 = 32,
            paint: UInt32 = 64, shopwin: UInt32 = 128, cut: UInt32 = 256, facade: UInt32 = 512, skin: UInt32 = 1024, hair: UInt32 = 2048,
            cloth: UInt32 = 4096, lamp: UInt32 = 8192, stone: UInt32 = 16384, asphalt: UInt32 = 32768, glass: UInt32 = 65536,
            marker: UInt32 = 131072, decal: UInt32 = 262144, tintOnly: UInt32 = 524288, plate: UInt32 = 33554432, road: UInt32 = 2097152
    }
    func set(
        _ m: M, _ t: (UInt32, UInt32) = (0, 1), emi: UInt32 = 0, _ flags: UInt32 = 0, scale: Float = 1, rough: Float = 0.5,
        metal: Float = 0, bump: Float = 1, coat: Float = 0, sss: Float = 0, emis: Float = 0, relief: Float = 0
    ) {
        table[m.rawValue] = GMaterial(
            alb: t.0, nrm: t.1, emi: emi, flags: flags, scale: scale, rough: rough, metal: metal, nstr: bump, coat: coat, sss: sss,
            relief: relief, emis: emis)
    }

    /// carriageway, pavement, kerbs and paint. `emi` holds the shared noise map: two soft noises, cracks, blotches
    func streets(_ t: Textures) {
        let n = noise(1024), tar = synth(30, 2048, 3.2, 10), mas = synth(31, 1024, 2.2, 8), gra = synth(32, 1024, 2.0, 6),
            set = synth(33, 1024, 9, 26)
        exact.insert(tar.1)
        self.set(.road, tar, emi: n, F.world | F.ground | F.gRoad, scale: 1 / 2.4, bump: 1)
        self.set(.mark, (0, tar.1), emi: n, F.world | F.ground | F.gRoad | F.gPaint, scale: 1 / 2.4, bump: 1)
        self.set(.foot, mas, emi: n, F.world | F.ground | F.gFoot, scale: 1 / 1.5, bump: 1)
        self.set(.slabs, gra, emi: n, F.ground | F.gSlab, scale: 1, bump: 1)
        self.set(.kerb, gra, emi: n, F.ground | F.gKerb, scale: 1, bump: 1)
        self.set(.sett, set, emi: n, F.ground | F.gSett, scale: 1 / 1.28, bump: 1)
        self.set(.stencil, (picture(t.roadSigns()), tar.1), emi: n, F.ground | F.gRoad | F.gPaint, scale: 1, bump: 1)
        self.set(.stain, (picture(t.stains()), 1), F.gPaint, rough: 0.5)
        self.set(.print, (picture(t.objects()), 1), rough: 0.3, coat: 0.5)
        self.set(.vinyl, (0, 1), rough: 0.36, sss: 0.3)
    }
    /// the noise map shared by all ground surfaces
    func noise(_ s: Int) -> UInt32 {
        let o = Materials.blank(s, s, .rgba8Unorm, mips: true, [.shaderRead, .shaderWrite])
        GPU.once { [self] cb in
            let e = GPU.need(cb.makeComputeCommandEncoder())
            e.setComputePipelineState(compute("bakeNoise"))
            e.setTexture(o, index: 0)
            e.dispatchThreads(MTLSize(width: s, height: s, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            e.endEncoding()
            let b = GPU.need(cb.makeBlitCommandEncoder())
            b.generateMipmaps(for: o)
            b.endEncoding()
        }
        let r = add(o)
        exact.insert(r)
        return r
    }

    /// when all pictures are there: what nothing refers to any more gives its memory back (the surfaces a scan has replaced), and the others among the first `n`, those the game made itself, move into copies that take half the room.
    /// Such a copy can only be looked at and is off by a shade or two in 255; the shared noise map and the leaves stay as they are, their exact values are reckoned with
    func settle(_ n: Int) {
        autoreleasepool {
            GPU.settle()
            if Town.source?.wholeSixth == true {
                func pictures(_ a: GMaterial) -> Set<UInt32> { [a.alb, a.nrm, a.emi] }
                let here = M.allCases.filter { !M.elsewhere.contains($0) }.reduce(into: Set<UInt32>([0, 1])) {
                    $0.formUnion(pictures(table[$1.rawValue]))
                }
                let idle = M.elsewhere.reduce(into: Set<UInt32>()) { $0.formUnion(pictures(table[$1.rawValue])) }.subtracting(here)
                for i in table.indices where !idle.isDisjoint(with: pictures(table[i])) {
                    (table[i].alb, table[i].nrm, table[i].emi) = (0, 1, 0)
                }
                for i in idle where i >= UInt32(n) { tex[Int(i)] = tex[0] }
            }
            let used = Set(table.flatMap { [$0.alb, $0.nrm, $0.emi] }), half = GPU.dev.supportsFamily(.apple8)
            var copies: [(Int, MTLTexture, MTLTexture)] = []
            for i in 2..<max(n, 2) {
                let t = tex[i]
                if !used.contains(UInt32(i)) {
                    tex[i] = tex[0]
                    continue
                }
                if !half || exact.contains(UInt32(i)) { continue }
                let d = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: t.pixelFormat, width: t.width, height: t.height, mipmapped: true)
                d.mipmapLevelCount = t.mipmapLevelCount
                d.usage = .shaderRead
                d.storageMode = .private
                d.compressionType = .lossy
                if let o = GPU.dev.makeTexture(descriptor: d) { copies.append((i, t, o)) }
            }
            if copies.isEmpty { return }
            GPU.once { [copies] cb in
                let e = GPU.need(cb.makeBlitCommandEncoder())
                for (_, t, o) in copies {
                    e.copy(
                        from: t, sourceSlice: 0, sourceLevel: 0, to: o, destinationSlice: 0, destinationLevel: 0, sliceCount: 1,
                        levelCount: t.mipmapLevelCount)
                }
                e.endEncoding()
            }
            if GPU.settle(optional: true) { for (i, _, o) in copies { tex[i] = o } }
        }
    }

    private(set) var streetInk: StreetInk.Report?

    // Painted town shops have no gallery interiors. Reuse that slot and keep the fine strokes lossless.
    private func enamel(_ ink: StreetInk, _ start: UInt64) {
        let w = StreetInk.width, h = StreetInk.height
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        let sheet = GPU.need(GPU.dev.makeTexture(descriptor: d))
        ink.pixels.withUnsafeBytes {
            sheet.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w)
        }
        GPU.once { cb in
            let blit = GPU.need(cb.makeBlitCommandEncoder())
            blit.generateMipmaps(for: sheet)
            blit.endEncoding()
        }
        let id = add(sheet)
        exact.insert(id)
        set(.gallery, (id, 1), F.tintOnly, rough: 0.14, coat: 0.65)
        streetInk = ink.report
        streetInk?.bytes = sheet.allocatedSize
        streetInk?.waitMS = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    func build(_ t: Textures) {
        let lettering = Town.wanted ? Later { Town.source.map { StreetInk($0.names) } } : nil
        defer { rough = [:] }
        let asph = synth(1, 1024, 5), sett = synth(2, 1024, 9, 22), slab = synth(3, 1024, 5, 16), ash = synth(4, 1024, 5, 12),
            pla = synth(5, 1024, 4), sla = synth(6, 1024, 6), zin = synth(7, 1024, 10, 12), met = synth(8, 512, 2), gra = synth(9, 1024, 6),
            san = synth(10, 512, 4), til = synth(12, 1024, 8), wea = synth(13, 512, 3), den = synth(14, 512, 3), lea = synth(15, 512, 3),
            qua = synth(16, 1024, 8, 26), soi = synth(17, 512, 5), boa = synth(18, 512, 4), gls = synth(19, 512, 1.5),
            sto = synth(20, 1024, 4), rub = synth(21, 256, 2), kni = synth(22, 512, 4), wat = synth(23, 1024, 26)
        // the weave of clothing is as fine as the picture itself
        for t in [den, kni, wea, lea] {
            exact.insert(t.0)
            exact.insert(t.1)
        }
        if ProcessInfo.processInfo.environment["PANAME_MEANS"] != nil {
            for (n, t) in [
                ("asphalt", asph), ("sett", sett), ("slab", slab), ("ashlar", ash), ("plaster", pla), ("slate", sla), ("zinc", zin),
                ("stone", sto), ("quay", qua)
            ] {
                let i = image(t.0), d = i.dataProvider!.data! as Data
                var m = V3(0, 0, 0)
                for k in stride(from: 0, to: d.count, by: 4 * 97) {
                    m += V3(pow(Float(d[k]) / 255, 2.2), pow(Float(d[k + 1]) / 255, 2.2), pow(Float(d[k + 2]) / 255, 2.2))
                }
                print("mean", n, m / Float(d.count / (4 * 97)))
            }
        }
        set(.asphalt, asph, F.world | F.ground | F.road | F.asphalt, scale: 0.29, bump: 0.8)
        set(.pave, sett, F.world | F.ground | F.road | F.paved, scale: 0.42, bump: 1.0, relief: 0.022)
        set(.sidewalk, slab, F.ground | F.road | F.paved, scale: 1, bump: 0.8, relief: 0.007)
        set(.plain, sto, F.world | F.stone, scale: 0.34, bump: 0.8)
        set(.ashlar, ash, F.world | F.stone, scale: 0.3125, bump: 0.9, relief: 0.012)
        set(.dressed, synth(24, 1024, 5, 12), F.world | F.stone, scale: 0.3125, bump: 0.9)
        set(.plaster, pla, F.world | F.stone, scale: 0.33, bump: 0.8)
        set(.quay, qua, F.world | F.stone, scale: 0.22, bump: 1.1, relief: 0.022)
        set(.curb, sto, F.world | F.stone | F.ground, scale: 0.5, bump: 0.9)
        set(.slate, sla, 0, scale: 0.5, bump: 1)
        set(.zinc, zin, 0, scale: 0.385, metal: 0.35, bump: 0.8)
        set(.tile, til, 0, scale: 0.5)
        set(.iron, met, 0, scale: 1, rough: 0.42, metal: 0.25, bump: 0.6)
        set(.chrome, (0, 1), rough: 0.12, metal: 1)
        set(.alloy, met, rough: 0.52, metal: 1, bump: 0.3)
        set(.gold, met, rough: 0.28, metal: 1, bump: 0.5)
        set(.grass, gra, F.world | F.ground | F.road, scale: 0.4, bump: 1)
        set(.sand, san, F.world | F.ground | F.road, scale: 0.45, bump: 0.8)
        if M.count > M.gravel.rawValue { set(.gravel, san, F.world | F.ground | F.road | F.tintOnly, scale: 0.45, bump: 0.68) }
        set(.soil, soi, F.world | F.ground, scale: 0.6)
        set(.wood, gls, 0, scale: 1, rough: 0.5, bump: 0.6, coat: 0.25)
        set(.boards, boa, 0, scale: 1.1)
        set(.slat, synth(25, 1024, 5), 0, scale: 1.0, rough: 0.5, bump: 0.9, coat: 0.18)
        set(.water, (0, wat.1), F.water, rough: 0.05)
        set(.window, (0, 1), F.window)
        set(.shopWin, (0, 1), F.shopwin)
        set(.flat, (0, 1), rough: 0.8)
        set(.cloth, wea, F.cloth, scale: 5, rough: 0.5, bump: 0.6)
        set(.knit, kni, F.cloth, scale: 3.2, bump: 0.9)
        set(.denim, den, F.cloth, scale: 4, bump: 0.7)
        set(.leather, lea, 0, scale: 5, rough: 0.55, bump: 0.6)
        set(.canvas, wea, 0, scale: 3, bump: 0.5, sss: 0.35)
        set(.seat, wea, 0, scale: 6, bump: 0.6)
        set(.skin, (0, 1), F.skin)
        set(.hair, (0, 1), F.hair)
        set(.rubber, rub, 0, scale: 4, rough: 0.5)
        set(.tyre, rub, 0, scale: 6, rough: 0.5)
        set(.paint, (0, 1), F.paint, rough: 0.5, metal: 0.18, coat: 1)
        set(.lens, (0, 1), rough: 0.1, metal: 0, coat: 1)
        set(.glass, (0, 1), F.glass, rough: 0.30)
        set(.glassWin, (0, 1), rough: 0.08, metal: 0.2, coat: 0.6)
        streets(t)
        set(.lamp, (0, 1), F.night | F.lamp, rough: 0.3, emis: 34)
        set(.head, (0, 1), F.night | F.lamp, rough: 0.2, emis: 70)
        set(.tail, (0, 1), F.night | F.lamp, rough: 0.25, coat: 1, emis: 7)
        set(.signal, (0, 1), F.lamp, rough: 0.3, emis: 3)
        set(.marker, (0, 1), F.marker, emis: 0.5)
        set(.beam, (0, 1), F.lamp, emis: 6)
        let sheet = picture(t.carSheet())
        set(.glowCard, (sheet, 1), F.decal, emis: 1)
        let po = picture(t.posters())
        set(.poster, (po, 1), emi: po, F.night, rough: 0.35, coat: 0.6, emis: 1.4)
        if Town.wanted { set(.bars, (picture(Materials.pickets()), 1), F.cut | F.gPaint, rough: 0.42, metal: 0.2) }
        let ra = t.railing()
        set(.rail, (picture(ra), 1), F.cut, rough: 0.42, metal: 0.2)
        Foliage.shared.install(self)
        set(.limb, synth(40, 1536, 9, 16), F.bark, scale: 1, rough: 0.5, bump: 0.8)
        set(.rind, synth(41, 512, 5, 16), F.bark, scale: 1, rough: 0.5, bump: 1)
        if M.count > M.chestnutBark.rawValue {
            set(.chestnutBark, synth(42, 256, 1.6, 4), F.bark | F.tintOnly, bump: 0.63)
        }
        set(.decal, (sheet, 1), rough: 0.35, coat: 0.7)
        set(.trim, (0, 1), rough: 0.27)
        set(.plate, (picture(t.plates()), 1), F.plate, rough: 0.16, coat: 0.5)
        let sg = picture(t.signSheet(false))
        set(.sign, (sg, 1), emi: picture(t.signSheet(true)), F.night, rough: 0.4, coat: 0.3, emis: 2.8)
        let stone = image(ash.0), render = image(pla.0)
        for (st, m) in [M.facadeH, .facadeF, .facadeM].enumerated() {
            set(
                m, (picture(t.facade(st, st == 0 ? stone : render, 0)), normals(t.facade(st, nil, 2), 5)),
                emi: picture(t.facade(st, nil, 1)), F.facade, emis: 0.75)
        }
        set(.pane, (0, 1), F.glass, rough: 0.025)
        set(.brick, synth(26, 1024, 7, 14), F.world | F.stone, scale: 1.0638, bump: 1)
        if M.count > M.paleBrick.rawValue { set(.paleBrick, synth(43, 1024, 7, 14), F.world | F.stone, scale: 1.0638, bump: 1) }
        set(.food, synth(27, 512, 5), 0, scale: 4.5, rough: 0.5, bump: 0.8, coat: 0.08, sss: 0.15)
        set(.crust, synth(29, 1024, 4), 0, rough: 0.5, bump: 1, coat: 0.10, sss: 0.10)
        let inkStart = DispatchTime.now().uptimeNanoseconds
        if let ink = lettering?.value {
            enamel(ink, inkStart)
        } else {
            set(.gallery, (picture(Gallery.sheet()), 1), 0, rough: 0.42, coat: 0.25)
        }
        set(.wares, (picture(t.goods()), 1), 0, rough: 0.35, coat: 0.12)
        set(.prints, (picture(t.prints()), 1), 0, rough: 0.38, coat: 0.12)
        set(.felt, synth(28, 512, 3), 0, scale: 3, rough: 0.5, bump: 0.6)
        let vi = picture(t.vitrail(1))
        set(.vitrail, (picture(t.vitrail(0)), normals(t.vitrail(2), 5)), emi: vi, F.night, rough: 0.13, metal: 0.05, emis: 1.1)
        set(.shop, (picture(t.street(0)), normals(t.street(2), 4)), emi: picture(t.street(1)), F.facade, emis: 2.2)
    }
}

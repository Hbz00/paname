import CoreGraphics
import Metal
import simd

/// Draws cut paper into the picture of the renderer: letters behind roofs and people (`Words`) and the chapter card (`Plate`).
/// Both use the depth the street already has. Both cache their lettering.
final class PaperPass {
    var words: Words?
    var plate: Plate? {
        didSet { if plate != oldValue { age = 0 } }
    }
    /// the street behind the letters is darker, or painted over: the eye of the camera must not get used to that
    var hold: Bool { plate != nil || (words?.dark ?? 0) > 0 }
    /// pictures since the card came; from `still` on the finished card is only shown again, so nothing in it can move
    private(set) var age = 0
    static let still = 14
    private var under: MTLRenderPipelineState?, portrait: MTLRenderPipelineState?, held: MTLRenderPipelineState?
    private var resting: MTLRenderPipelineState?, laid: ([V4], MTLTexture)?
    private var sheet: MTLTexture?
    private(set) var signature: MTLTexture?
    private struct Key: Hashable {
        let content: AnyHashable, width: Int, height: Int, inScene: Bool
    }
    private var sheets: [Key: MTLTexture] = [:]

    private func program(_ m: Materials, _ v: String, _ f: String, _ edit: (MTLRenderPipelineDescriptor) -> Void) -> MTLRenderPipelineState?
    {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = m.lib.makeFunction(name: v)
        d.fragmentFunction = m.lib.makeFunction(name: f)
        edit(d)
        return try? GPU.dev.makeRenderPipelineState(descriptor: d)
    }
    private func texture(_ w: Int, _ h: Int, _ f: MTLPixelFormat, _ use: MTLTextureUsage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
        d.usage = use
        return GPU.dev.makeTexture(descriptor: d)
    }
    private func cached(_ key: AnyHashable, _ w: Int, _ h: Int, inScene: Bool = false, _ draw: (CGContext, CGSize) -> Void) -> MTLTexture? {
        let k = Key(content: key, width: w, height: h, inScene: inScene)
        if let t = sheets[k] { return t }
        guard let t = texture(w, h, .rgba8Unorm, .shaderRead),
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        draw(c, CGSize(width: w, height: h))
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: w * 4)
        if sheets.count >= 2 { sheets.removeAll() }
        sheets[k] = t
        return t
    }

    /// Before the upscaler: `out` is the size of the finished picture.
    func lay(
        _ cb: MTLCommandBuffer, _ m: Materials, _ hdr: MTLTexture, _ mot: MTLTexture, _ dep: MTLTexture, _ seen: (MTLTexture, MTLTexture),
        _ out: (Int, Int),
        _ frame: UnsafeRawBufferPointer, _ balance: V3
    ) {
        laid = nil
        signature = nil
        guard words != nil || plate != nil else { return }
        if under == nil {
            under = program(m, "vsPaper", "fsPaper") {
                for (i, f) in [hdr.pixelFormat, mot.pixelFormat].enumerated() {
                    let a = $0.colorAttachments[i]!
                    a.pixelFormat = f
                    a.isBlendingEnabled = true
                    a.sourceRGBBlendFactor = .one
                    a.destinationRGBBlendFactor = .sourceAlpha
                    a.sourceAlphaBlendFactor = .zero
                    a.destinationAlphaBlendFactor = .one
                }
                $0.depthAttachmentPixelFormat = .depth32Float
            }
        }
        var u = [V4(0, 0.5, 0, 0), V4(0, 0, 0, 0)], tex: MTLTexture?
        if let p = plate {
            u[1].x = p.far.map { 0.12 / $0 } ?? 1
        } else if let w = words {
            guard let image = cached(w, out.0, out.1, inScene: true, { w.draw($0, $1, inScene: true) }) else { return }
            // Keep the exact sRGB fills for the final frame. The scene pass still smooths the roof edges.
            if w.hasMark {
                signature = cached(w, out.0, out.1) { w.draw($0, $1) }
            }
            tex = image
            // The first two frames fade up from a white balance of zero.
            let light = Paper.exposure / simd_max(balance, V3(repeating: 1 / 60))
            u = [V4(light, 0), V4(0.12 / w.far, pow(1 - w.dark, 1.7), 1, w.people ? 1 : 0)]
            laid = (u, image)
        }
        let p = MTLRenderPassDescriptor()
        for (i, t) in [hdr, mot].enumerated() {
            p.colorAttachments[i].texture = t
            p.colorAttachments[i].loadAction = .load
            p.colorAttachments[i].storeAction = .store
        }
        p.depthAttachment.texture = dep
        p.depthAttachment.loadAction = .load
        p.depthAttachment.storeAction = .store
        guard let under, let e = cb.makeRenderCommandEncoder(descriptor: p) else { return }
        e.label = "paper"
        e.setRenderPipelineState(under)
        e.setDepthStencilState(PaperPass.itself)
        e.setVertexBytes(&u, length: 32, index: 0)
        e.setFragmentBytes(&u, length: 32, index: 0)
        e.setFragmentBytes(frame.baseAddress!, length: frame.count, index: 2)
        e.setFragmentTexture(tex, index: 0)
        e.setFragmentTexture(seen.0, index: 1)
        e.setFragmentTexture(seen.1, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }
    /// After the upscaler: the letters take no part in the blur of what moves behind them.
    func rest(_ cb: MTLCommandBuffer, _ m: Materials, _ mot: MTLTexture, _ seen: (MTLTexture, MTLTexture), _ frame: UnsafeRawBufferPointer)
    {
        guard let (how, tex) = laid else { return }
        var u = how
        if resting == nil { resting = program(m, "vsPaper", "fsStill") { $0.colorAttachments[0].pixelFormat = mot.pixelFormat } }
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = mot
        p.colorAttachments[0].loadAction = .load
        p.colorAttachments[0].storeAction = .store
        guard let resting, let e = cb.makeRenderCommandEncoder(descriptor: p) else { return }
        e.label = "paper rests"
        e.setRenderPipelineState(resting)
        e.setVertexBytes(&u, length: 32, index: 0)
        e.setFragmentBytes(&u, length: 32, index: 0)
        e.setFragmentBytes(frame.baseAddress!, length: frame.count, index: 2)
        for (i, t) in [tex, seen.0, seen.1].enumerated() { e.setFragmentTexture(t, index: i) }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }
    /// the shader compares by itself; depth is large near by and small far away
    private static let itself: MTLDepthStencilState? = {
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .always
        d.isDepthWriteEnabled = true
        return GPU.dev.makeDepthStencilState(descriptor: d)
    }()

    /// Instead of the film: the card. False if there is none.
    func card(_ cb: MTLCommandBuffer, _ m: Materials, _ up: MTLTexture, _ target: MTLTexture, _ balance: V3) -> Bool {
        guard let c = plate else { return false }
        if portrait == nil {
            portrait = program(m, "vsCard", "fsCard") { $0.colorAttachments[0].pixelFormat = .bgra8Unorm }
            held = program(m, "vsFull", "fsHeld") { $0.colorAttachments[0].pixelFormat = .bgra8Unorm }
        }
        if sheet?.width != up.width || sheet?.height != up.height {
            sheet = texture(up.width, up.height, .bgra8Unorm, [.renderTarget, .shaderRead])
            age = 0
        }
        guard let sheet, let portrait, let held else { return false }
        func pass(_ t: MTLTexture, _ f: (MTLRenderCommandEncoder) -> Void) {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = t
            p.colorAttachments[0].loadAction = .dontCare
            p.colorAttachments[0].storeAction = .store
            guard let e = cb.makeRenderCommandEncoder(descriptor: p) else { return }
            f(e)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        if age < PaperPass.still {
            guard let words = cached(c.key, up.width, up.height, c.draw) else { return false }
            func ink(_ c: CGColor, _ w: Float) -> V4 {
                let q = c.components ?? [0, 0, 0]
                return V4(Float(q[0]), Float(q[1]), Float(q[2]), w)
            }
            var u = [
                c.head, ink(Paper.ink, c.far == nil ? 0 : 1), ink(Paper.rose, 0), V4(balance, 0)
            ]
            pass(sheet) { e in
                e.label = "card"
                e.setRenderPipelineState(portrait)
                e.setVertexTexture(up, index: 0)
                e.setVertexBytes(&u, length: 64, index: 0)
                e.setFragmentBytes(&u, length: 64, index: 0)
                e.setFragmentTexture(up, index: 0)
                e.setFragmentTexture(words, index: 1)
            }
        }
        age += 1
        pass(target) { e in
            e.label = "card"
            e.setRenderPipelineState(held)
            e.setFragmentTexture(sheet, index: 0)
        }
        return true
    }
}

import Metal
import AppKit
import MetalFX
import SpriteKit
import simd
import QuartzCore

struct FrameU {
    var vp = matrix_identity_float4x4, vpNJ = matrix_identity_float4x4, prevNJ = matrix_identity_float4x4, inv = matrix_identity_float4x4,
        view = matrix_identity_float4x4
    var shadow = (matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4)
    var cam = V4.zero, prevCam = V4.zero, sun = V4.zero, sunCol = V4.zero, jitter = V4.zero, res = V4.zero, out = V4.zero, cascR = V4.zero,
        fog = V4.zero, env = V4.zero, expo = V4.zero, grid = V4.zero
    var idx = SIMD4<UInt32>.zero, moon = V4.zero, fwd = V4.zero, right = V4.zero, up = V4.zero
    var room = V4.zero, nook = V4.zero, glow = V4.zero
    var dome = V4.zero, air = V4.zero, org = V4.zero, deep = V4(1, 1, 1, 1)
}

/// Programs for the graphics chip, prepared side by side. At the very first start on a Mac the system translates each of them for its chip; one after another that took over a minute.
struct Press {
    private var jobs: [(name: String, make: () -> MTLRenderPipelineState)] = []
    var count: Int { jobs.count }
    mutating func add(_ name: String, _ make: @escaping () -> MTLRenderPipelineState) { jobs.append((name, make)) }
    /// with `m`, the kernels of a picture are prepared along with them
    func run(_ m: Materials? = nil) -> [String: MTLRenderPipelineState] {
        GPU.dev.shouldMaximizeConcurrentCompilation = true
        let lock = NSLock(), kernels = m == nil ? [] : Materials.kernels
        var made: [String: MTLRenderPipelineState] = [:]
        DispatchQueue.concurrentPerform(iterations: kernels.count + jobs.count) { i in
            autoreleasepool {
                if i < kernels.count {
                    _ = m!.compute(kernels[i])
                } else {
                    let j = jobs[i - kernels.count], p = j.make()
                    lock.lock()
                    made[j.name] = p
                    lock.unlock()
                }
                Startup.progress(.programDone)
            }
        }
        return made
    }
}

/// The picture-making machine: shadow maps, a surface pass, ray-traced bounce light and reflections, lighting, glass, upscaling and film response.
final class Renderer {
    let dev = GPU.dev, lib: MTLLibrary, mats: Materials, sky = SkyMaps()
    var world: World!
    /// pieces of a larger town, drawn exactly like `world`; the drawing origin then follows the camera in steps of 512 m, so that numbers stay small however far out it is
    private var level: Float = 0  // height of the ground below the camera, in a town
    var pieces: [World] = [] { didSet { version += 1 } }
    private(set) var version = 0, org = V3(0, 0, 0), moved = V3(0, 0, 0)
    private var all: [World] = [], pieceBlas: [MTLAccelerationStructure] = []
    // only for tests: as if everything lay this much farther out
    var away = V3(Renderer.env("AWAY", V2(0, 0)).x, 0, Renderer.env("AWAY", V2(0, 0)).y)
    @inline(__always) func rel(_ p: V3) -> V3 { (p + away) - org }
    private func moveOrigin(_ cam: V3) {
        let c = cam + away, old = org
        if pieces.isEmpty && away == V3(0, 0, 0) {
            org = V3(0, 0, 0)
        } else if abs(c.x - org.x) > 384 || abs(c.z - org.z) > 384 {
            org = V3((c.x / 512).rounded() * 512, 0, (c.z / 512).rounded() * 512)
        }
        // what is left from the last picture moves with it
        moved = old - org
        if moved != V3(0, 0, 0) {
            var back = matrix_identity_float4x4
            back.columns.3 = V4(-moved, 1)
            prevVP = prevVP * back
            prevCam += moved
            for i in 0..<4 {
                cascVP[i] = cascVP[i] * back
                cascC[i] += moved
                still[i].c += moved
                if let q = early[i] { early[i] = (q.vp * back, q.c + moved) }
            }
        }
        all = [world] + pieces
        let ip = instB[ring].contents().bindMemory(to: SInst.self, capacity: all.count + 1)
        instUsed = 1
        for w in all {
            w.shift = (w.origin + away) - org
            w.first = 0
            if w.shift != V3(0, 0, 0) {
                w.first = instUsed
                ip[instUsed] = SInst.at(w.shift)
                instUsed += 1
            }
        }
    }
    // pipelines
    private var gb: [String: MTLRenderPipelineState] = [:], ds: [String: MTLDepthStencilState] = [:]
    private var askP: [MTLRenderPipelineState] = [], finalP: MTLRenderPipelineState
    // targets
    var W = 0, H = 0, OW = 0, OH = 0, scale: Float = 0.6
    private(set) var t: [String: MTLTexture] = [:], shadowMap: MTLTexture, scaler: MTLFXTemporalScaler?
    private(set) var bloom: [MTLTexture] = [], bloomU: [MTLTexture] = []
    /// tests only: one of the targets below read back, `n` numbers a point
    func grab(_ name: String, _ n: Int) -> [Float] {
        let x = GPU.need(t[name]), w = x.width, h = x.height, b = GPU.need(dev.makeBuffer(length: w * h * 4, options: .storageModeShared)),
            cb = GPU.need(GPU.queue.makeCommandBuffer()), e = GPU.need(cb.makeBlitCommandEncoder())
        e.copy(
            from: x, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: w, height: h, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: w * 4,
            destinationBytesPerImage: w * h * 4)
        e.endEncoding()
        guard GPU.submit(cb).wait(timeout: .now() + 30) == .success, cb.error == nil else { GPU.stop("bike readback failed") }
        if n == 2 {
            let p = b.contents().bindMemory(to: Float16.self, capacity: w * h * 2)
            return (0..<(w * h * 2)).map { Float(p[$0]) }
        }
        return Array(UnsafeBufferPointer(start: b.contents().bindMemory(to: Float.self, capacity: w * h), count: w * h))
    }
    private var dentCache = DentCache()
    // ring buffers
    private static let rings = 3
    private var instB: [MTLBuffer], dynB: [MTLBuffer], dentB: [MTLBuffer], boneB: [MTLBuffer], lightB: [MTLBuffer], gridB: [MTLBuffer],
        partB: [MTLBuffer],
        recB: [MTLBuffer], tlasB: [MTLBuffer], paneB: [MTLBuffer], soleB: [MTLBuffer]
    private var soles = 0
    private var ask: MTLBuffer?, asked: MTLBuffer?, rays: MTLBuffer?
    private(set) var meter: MTLBuffer
    private let matB: MTLBuffer, texB: MTLBuffer
    private var sem = DispatchSemaphore(value: 2)
    private var instUsed = 0, boneUsed = 0, ring = 0
    // tracing
    private var tlas: [MTLAccelerationStructure] = [], tlasScratch: MTLBuffer?, blasList: [MTLAccelerationStructure] = []
    // state
    var frame: UInt32 = 0, exposure: Float = 0.3, reset = true, prevVP = matrix_identity_float4x4, prevCam = V3(0, 0, 0),
        jitterSign = Renderer.env("JIT", V2(1, 1)), motionSign: Float = Renderer.env("MOT", V2(1, 0)).x
    /// cut letters behind the roofs, and the card of a chapter
    let paper = PaperPass()
    var wet: Float = 0, rain: Float = 0, gpuMS: Double = 0, bias: Float = 0, blurOn = true, bare: MTLTexture? = nil, traceOn = true,
        debug = 0, stats = ""  // bare: for tests, the same picture once more without the blur of motion
    private var cascVP = Array(repeating: matrix_identity_float4x4, count: 4), cascC = Array(repeating: V3(0, 0, 0), count: 4),
        cascBasis = (V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1))
    // of a real town. front: how far towards the sun a map shows ground; slack: how far the map inside it may have moved on before this one is drawn again
    static let cascR: [Float] = [11, 38, 130, 480], behind: [Float] = [22, 64, 200, 300], front: [Float] = [50, 110, 300, 300],
        slack: [Float] = [0, 2.2, 8, 28]
    private var skr: SKRenderer?
    private let passTimer = NSLock()

    static func library() -> MTLLibrary {
        let d = GPU.dev, b = Bundle.main
        if let u = b.url(forResource: "default", withExtension: "metallib"), let l = try? d.makeLibrary(URL: u) { return l }
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        if let l = try? d.makeLibrary(URL: exe.appendingPathComponent("default.metallib")) { return l }
        for u in [b.url(forResource: "Shaders", withExtension: "metal"), exe.appendingPathComponent("Shaders.metal")] {
            if let u = u, let s = try? String(contentsOf: u, encoding: .utf8) {
                let o = MTLCompileOptions()
                o.languageVersion = .version3_1
                return GPU.program(try? d.makeLibrary(source: s, options: o))
            }
        }
        Startup.fail(.file("default.metallib"))
    }

    init(_ l: MTLLibrary, _ m: Materials) {
        func shader(_ name: String, _ values: MTLFunctionConstantValues? = nil) -> MTLFunction {
            if let values { return GPU.program(try? l.makeFunction(name: name, constantValues: values)) }
            return GPU.program(l.makeFunction(name: name))
        }
        func pipeline(_ descriptor: MTLRenderPipelineDescriptor) -> MTLRenderPipelineState {
            GPU.program(try? GPU.dev.makeRenderPipelineState(descriptor: descriptor))
        }
        lib = l
        mats = m
        func ringOf(_ n: Int, _ name: String) -> [MTLBuffer] {
            (0..<Renderer.rings).map { _ in
                let b = GPU.need(GPU.dev.makeBuffer(length: n, options: .storageModeShared))
                b.label = name
                return b
            }
        }
        instB = ringOf(1 << 20, "instances")
        dynB = ringOf(4096 * 128, "moving")
        dentB = ringOf(Damage.capacity * 16, "vehicle damage")
        boneB = ringOf(Renderer.boneMax * 48, "bones")
        lightB = ringOf(1024 * 64, "lights")
        gridB = ringOf(96 * 96 * 64 + 96 * 32, "light grid")
        partB = ringOf(4096 * 48, "particles")
        recB = ringOf(8192 * 48, "records")
        tlasB = ringOf(8192 * MemoryLayout<MTLAccelerationStructureUserIDInstanceDescriptor>.stride, "tlas")
        paneB = ringOf(80, "pane rays")
        soleB = ringOf(SolePrint.most * 48, "soles")
        meter = GPU.need(GPU.dev.makeBuffer(length: Renderer.rings * 256, options: .storageModeShared))
        meter.contents().storeBytes(of: 0.3, as: Float.self)
        matB = m.table.withUnsafeBytes {
            GPU.need(GPU.dev.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared))
        }
        if Town.wanted { TownSky.install(m) }
        guard m.tex.count <= 512 else { GPU.stop("too many textures in the table") }
        let many = max(512, m.tex.count)
        texB = GPU.need(GPU.dev.makeBuffer(length: many * 8, options: .storageModeShared))
        let ids = texB.contents().bindMemory(to: MTLResourceID.self, capacity: many)
        for i in 0..<many { ids[i] = m.tex[i < m.tex.count ? i : 0].gpuResourceID }
        let width = Settings.read().quality.shadow
        shadowMap = Renderer.shadowMaps(4, width)
        stillMap = Renderer.shadowMaps(3, width)
        stillMap.label = "still shadows"
        func fc(_ cut: Bool, _ fade: Bool) -> MTLFunctionConstantValues {
            let c = MTLFunctionConstantValues()
            var a = cut, b = fade, s = false
            c.setConstantValue(&a, type: .bool, index: 0)
            c.setConstantValue(&b, type: .bool, index: 1)
            c.setConstantValue(&s, type: .bool, index: 2)
            return c
        }
        let gf: [MTLPixelFormat] = [.rgba8Unorm_srgb, .rgba16Unorm, .rg16Float, .rg11b10Float, .rgba8Unorm]
        var press = Press()
        for v in ["Static", "Dyn", "Dent", "Baked", "Skin"] {
            for cut in [false, true] {
                for fade in [false, true] where !fade || v != "Skin" {
                    for thin in v == "Skin" ? [false] : [false, true] {
                        press.add((thin ? "t" : "") + "g\(v)\(cut)\(fade)") {
                            let d = MTLRenderPipelineDescriptor()
                            d.vertexFunction = shader(v == "Skin" ? "vsPerson" : "vs" + v + (thin ? "T" : ""))
                            d.fragmentFunction = shader(
                                v == "Skin" ? "fsPerson" : (v == "Dent" || v == "Baked" ? "fsDent" : "fsG") + (thin ? "T" : ""),
                                fc(cut, fade))
                            for (i, f) in gf.enumerated() { d.colorAttachments[i].pixelFormat = f }
                            d.colorAttachments[5].pixelFormat = .r8Uint
                            d.colorAttachments[5].writeMask = []
                            d.depthAttachmentPixelFormat = .depth32Float
                            return pipeline(d)
                        }
                    }
                }
                for thin in cut ? [false] : [false, true] {
                    press.add((thin ? "ts" : "s") + "\(v)\(cut)") {
                        let d = MTLRenderPipelineDescriptor()
                        d.vertexFunction = shader((thin ? "vsPl" : "vsSh") + v)
                        d.fragmentFunction = cut ? shader("fsShCut") : nil
                        d.depthAttachmentPixelFormat = .depth32Float
                        return pipeline(d)
                    }
                }
            }
        }
        for (k, v, f) in [
            ("gHair", "vsHair", "fsHair"), ("sHair", "vsShHair", ""), ("gMane", "vsMane", "fsMane"), ("sMane", "vsShMane", "")
        ] {
            press.add(k) {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader(v)
                if !f.isEmpty {
                    d.fragmentFunction = shader(f)
                    for (i, x) in gf.enumerated() { d.colorAttachments[i].pixelFormat = x }
                    d.colorAttachments[5].pixelFormat = .r8Uint
                    d.colorAttachments[5].writeMask = []
                }
                d.depthAttachmentPixelFormat = .depth32Float
                return pipeline(d)
            }
        }
        for thin in [false, true] {
            for fade in [false, true] {
                press.add((thin ? "t" : "") + "gStand\(fade)") {
                    let d = MTLRenderPipelineDescriptor()
                    d.vertexFunction = shader(thin ? "vsStandT" : "vsStand")
                    d.fragmentFunction = shader(thin ? "fsGT" : "fsG", fc(false, fade))
                    for (i, f) in gf.enumerated() { d.colorAttachments[i].pixelFormat = f }
                    d.colorAttachments[5].pixelFormat = .r8Uint
                    d.colorAttachments[5].writeMask = []
                    d.depthAttachmentPixelFormat = .depth32Float
                    return pipeline(d)
                }
            }
        }
        for fade in [false, true] {
            press.add("gLeaf\(fade)") {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader("vsLeaf")
                d.fragmentFunction = shader("fsLeaf", fc(true, fade))
                for (i, f) in gf.enumerated() { d.colorAttachments[i].pixelFormat = f }
                d.colorAttachments[5].pixelFormat = .r8Uint
                d.colorAttachments[5].writeMask = []
                d.depthAttachmentPixelFormat = .depth32Float
                return pipeline(d)
            }
        }
        do {
            press.add("sAgain") {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader("vsFull")
                d.fragmentFunction = shader("fsAgain")
                d.depthAttachmentPixelFormat = .depth32Float
                return pipeline(d)
            }
        }
        do {
            press.add("sLeaf") {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader("vsShLeaf")
                d.fragmentFunction = shader("fsShLeaf")
                d.depthAttachmentPixelFormat = .depth32Float
                return pipeline(d)
            }
        }
        do {
            press.add("sky") {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader("vsFull")
                d.fragmentFunction = shader("fsSkyG")
                for (i, f) in gf.enumerated() { d.colorAttachments[i].pixelFormat = f }
                d.colorAttachments[5].pixelFormat = .r8Uint
                d.colorAttachments[5].writeMask = []
                d.depthAttachmentPixelFormat = .depth32Float
                return pipeline(d)
            }
        }
        do {
            press.add("print") {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader("vsPrint")
                d.fragmentFunction = shader("fsPrint")
                for (i, f) in gf.enumerated() {
                    d.colorAttachments[i].pixelFormat = f
                    if i > 0 { d.colorAttachments[i].writeMask = [] }
                }
                d.colorAttachments[5].pixelFormat = .r8Uint
                d.colorAttachments[5].writeMask = []
                d.depthAttachmentPixelFormat = .depth32Float
                let c = d.colorAttachments[0]!
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .zero
                c.destinationRGBBlendFactor = .oneMinusSourceColor
                c.sourceAlphaBlendFactor = .zero
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return pipeline(d)
            }
        }
        func fw(_ v: String, _ f: String, _ form: MTLPixelFormat) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = shader(v)
            d.fragmentFunction = shader(f)
            let c = d.colorAttachments[0]!
            c.pixelFormat = form
            c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.sourceAlphaBlendFactor = .zero
            c.destinationAlphaBlendFactor = .one
            d.colorAttachments[1].pixelFormat = .r8Uint
            if f != "fsForward" { d.colorAttachments[1].writeMask = [] }
            d.depthAttachmentPixelFormat = .depth32Float
            return pipeline(d)
        }
        let shapes = ["vsStatic", "vsDyn", "vsDent", "vsBaked"]
        func forward(_ f: MTLPixelFormat) -> Press {
            var press = Press()
            for v in shapes { press.add(v) { fw(v, "fsForward", f) } }
            press.add("part") { fw("vsPart", "fsPart", f) }
            press.add("rain") { fw("vsRain", "fsRain", f) }
            return press
        }
        overP = { f in
            let p = forward(f).run()
            return Over(form: f, panes: shapes.map { p[$0]! }, part: p["part"]!, rain: p["rain"]!)
        }
        for v in shapes {
            press.add("ask" + v) {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shader(v)
                d.fragmentFunction = shader("fsPane")
                for (i, f) in gf.enumerated() {
                    d.colorAttachments[i].pixelFormat = f
                    d.colorAttachments[i].writeMask = []
                }
                d.colorAttachments[5].pixelFormat = .r8Uint
                d.depthAttachmentPixelFormat = .depth32Float
                return pipeline(d)
            }
        }
        press.add("final") {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = shader("vsFull")
            d.fragmentFunction = shader("fsFinal")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            return pipeline(d)
        }
        Startup.progress(.programs(press.count + Materials.kernels.count + forward(Renderer.colours).count))
        let made = press.run(m)
        gb = made
        askP = shapes.map { made["ask" + $0]! }
        finalP = made["final"]!
        over = overP(Renderer.colours)
        func dst(_ n: String, _ c: MTLCompareFunction, _ w: Bool) {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = c
            d.isDepthWriteEnabled = w
            ds[n] = GPU.need(GPU.dev.makeDepthStencilState(descriptor: d))
        }
        dst("all", .always, true)
        dst("g", .greater, true)
        dst("sky", .equal, false)
        dst("s", .less, true)
        dst("f", .greaterEqual, false)
        sky.setup(m)
    }

    // MARK: targets
    /// the lit picture, small and enlarged: three colours of nine bits with one shared exponent. Half the room of three half floats, steps of at most 1/256 of the brightest colour, and the upscaler and all that follow read half as much
    static var colours: MTLPixelFormat { on(22) ? .rgb9e5Float : .rgba16Float }
    private struct Over {
        var form: MTLPixelFormat, panes: [MTLRenderPipelineState], part: MTLRenderPipelineState, rain: MTLRenderPipelineState
    }
    private var over: Over!, overP: ((MTLPixelFormat) -> Over)!
    func shadows(_ size: Int) {
        if shadowMap.width == size { return }
        shadowMap = Renderer.shadowMaps(4, size)
        stillMap = Renderer.shadowMaps(3, size)
        stillMap.label = "still shadows"
        shadowsNew = true
        for i in still.indices {
            still[i].ok = false
            early[i] = nil
        }
    }
    private static func shadowMaps(_ layers: Int = 4, _ size: Int = 2048) -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .depth32Float
        d.width = size
        d.height = size
        d.arrayLength = layers
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return GPU.need(GPU.dev.makeTexture(descriptor: d))
    }
    private var ceiling = Float.greatestFiniteMagnitude
    private var resized = false, before: [String: MTLTexture] = [:]
    /// what depends on the size at which the picture is drawn
    private struct Targets {
        var ow = 0, oh = 0, W = 0, H = 0, scale: Float = 0, t: [String: MTLTexture] = [:], scaler: MTLFXTemporalScaler?, ask: MTLBuffer?,
            asked: MTLBuffer?, rays: MTLBuffer?
    }
    private var coming: Targets?, requested = false, making = false, generation = 0
    private let hand = NSLock()
    private static func targets(_ OW: Int, _ OH: Int, _ s: Float, calm: Bool, plain: Bool, full: Bool, colours: MTLPixelFormat) -> Targets {
        let W = max(64, Int(Float(OW) * s)) & ~7, H = max(64, Int(Float(OH) * s)) & ~7
        var o = Targets(ow: OW, oh: OH, W: W, H: H, scale: s)
        func mk(_ n: String, _ w: Int, _ h: Int, _ f: MTLPixelFormat, _ u: MTLTextureUsage) {
            if let x = Renderer.target(n, w, h, f, u) { o.t[n] = x } else { o.W = 0 }
        }
        let rt: MTLTextureUsage = [.renderTarget, .shaderRead], rw: MTLTextureUsage = [.shaderRead, .shaderWrite]
        mk("alb", W, H, .rgba8Unorm_srgb, rt)
        mk("nrm", W, H, .rgba16Unorm, rt)
        mk("mot", W, H, .rg16Float, rt)
        mk("emi", W, H, .rg11b10Float, rt)
        mk("misc", W, H, .rgba8Unorm, rt)
        mk("dep", W, H, .depth32Float, rt)
        mk("hdr", W, H, colours, [.renderTarget, .shaderRead, .shaderWrite])
        mk("depC", W, H, .r32Float, rw)
        mk("mirror", W, H, .rg11b10Float, rw)
        let w = W / 2, h = H / 2
        for i in 0..<2 {
            mk("hz\(i)", w, h, .r32Float, rw)
            mk("hn\(i)", w, h, .rgba16Unorm, rw)
            mk("gh\(i)", w, h, .rgba16Float, rw)
            mk("rh\(i)", w, h, .rgba16Float, rw)
            mk("vol\(i)", W / 4, H / 4, .rgba16Float, rw)
        }
        for n in ["gi", "ga", "gb", "rc", "gd"] { mk(n, w, h, .rgba16Float, rw) }
        for n in ["ls", "lh0", "lh1", "lf"] { mk(n, w, h, .r16Float, rw) }
        if Town.wanted { for n in ["nk", "nl"] { mk(n, w, h, .r8Unorm, rw) } }
        // how many panes so far, lives only while a picture is drawn
        do {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Uint, width: W, height: H, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = .memoryless
            o.t["panes"] = GPU.dev.makeTexture(descriptor: d)
        }
        o.ask = GPU.dev.makeBuffer(length: W * H * 16, options: .storageModePrivate)
        o.asked = GPU.dev.makeBuffer(length: W * H * 12, options: .storageModePrivate)
        o.rays = GPU.dev.makeBuffer(length: w * h * 8, options: .storageModePrivate)
        o.rays?.label = "lists of rays"
        o.ask?.label = "pane rays"
        o.asked?.label = "rays of a pixel"
        if full {
            mk("up", OW, OH, colours, [.renderTarget, .shaderRead, .shaderWrite])
            var bw = OW / 4, bh = OH / 4
            for i in 0..<6 {
                mk("b\(i)", bw, bh, .rgba16Float, rw)
                mk("u\(i)", bw, bh, .rgba16Float, rw)
                bw = max(bw / 2, 1)
                bh = max(bh / 2, 1)
            }
        }
        guard o.W > 0, o.t["panes"] != nil, o.ask != nil, o.asked != nil, o.rays != nil else { return Targets(ow: OW, oh: OH, scale: s) }
        if !plain { o.scaler = scalerPlan(W, H, OW, OH, calm, colours).makeTemporalScaler(device: GPU.dev) }
        return o
    }
    private static func target(_ n: String, _ w: Int, _ h: Int, _ f: MTLPixelFormat, _ u: MTLTextureUsage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(w, 1), height: max(h, 1), mipmapped: false)
        d.usage = u
        d.storageMode = .private
        let x = GPU.dev.makeTexture(descriptor: d)
        x?.label = n
        return x
    }
    /// `calm`: a new sharpness is prepared beside the game, which goes on at the old one until everything is ready (a new upscaler takes up to a second)
    func resize(_ ow: Int, _ oh: Int, _ s: Float, calm: Bool = false) {
        let colours = Renderer.colours
        if over.form != colours {
            over = overP(colours)
            W = 0
        }
        if ow != OW || oh != OH { ceiling = .greatestFiniteMagnitude }
        let s = min(s, ceiling)
        if ow == OW && oh == OH && s == scale && W > 0 {
            // sharpness came back before the other set was taken
            if requested {
                hand.lock()
                generation += 1
                coming = nil
                hand.unlock()
                requested = false
            }
            return
        }
        let same = ow == OW && oh == OH && W > 0 && !reset && Renderer.on(4), off = plain > 0
        var n: Targets
        if same && calm {
            hand.lock()
            let c = coming, id = generation
            coming = nil
            let match = c?.scale == s && c?.ow == ow && c?.oh == oh && (c?.scaler == nil || !off), start = !match && !making
            if start { making = true }
            hand.unlock()
            if !match {
                requested = true
                if start {
                    DispatchQueue.global(qos: .utility).async { [self] in
                        let n = autoreleasepool { Renderer.targets(ow, oh, s, calm: true, plain: off, full: false, colours: colours) }
                        hand.lock()
                        if generation == id { coming = n }
                        making = false
                        hand.unlock()
                    }
                }
                return
            }
            n = c!
        } else {
            hand.lock()
            generation += 1
            coming = nil
            hand.unlock()
            n = autoreleasepool { Renderer.targets(ow, oh, s, calm: false, plain: off, full: !same, colours: colours) }
        }
        requested = false
        guard n.W > 0 else {
            guard s > 0.5 else { GPU.stop("cannot make picture targets") }
            resize(ow, oh, 0.5)
            ceiling = 0.5
            return
        }
        door.lock()
        trial += 1
        proven = nil
        door.unlock()
        // a change of sharpness alone keeps the sky, the shadow maps, the exposure and the gathered light; only the upscaler starts afresh
        if same {
            if !resized { before = t }
            resized = true
            n.t["up"] = t["up"]
        } else {
            reset = true
            before = [:]
            resized = false
            bloom = []
            bloomU = []
            for i in 0..<6 {
                bloom.append(GPU.need(n.t.removeValue(forKey: "b\(i)")))
                bloomU.append(GPU.need(n.t.removeValue(forKey: "u\(i)")))
            }
        }
        OW = ow
        OH = oh
        scale = s
        W = n.W
        H = n.H
        t = n.t
        ask = GPU.need(n.ask)
        asked = GPU.need(n.asked)
        rays = GPU.need(n.rays)
        bias = log2(Float(W) / Float(OW))
        young = true
        careful = 4
        scaler = off ? nil : n.scaler
        if scaler == nil && !off { plain = CACurrentMediaTime() + rest }
    }
    private static func scalerPlan(_ W: Int, _ H: Int, _ OW: Int, _ OH: Int, _ calm: Bool, _ colours: MTLPixelFormat)
        -> MTLFXTemporalScalerDescriptor
    {
        let d = MTLFXTemporalScalerDescriptor()
        d.inputWidth = W
        d.inputHeight = H
        d.outputWidth = OW
        d.outputHeight = OH
        d.colorTextureFormat = colours
        d.depthTextureFormat = .depth32Float
        d.motionTextureFormat = .rg16Float
        d.outputTextureFormat = colours
        d.isAutoExposureEnabled = false
        d.requiresSynchronousInitialization = calm
        return d
    }
    /// After a loss a new upscaler first has to show beside the game that it answers: it enlarges one picture for nobody, on a queue of its own. Until it has done so the game enlarges its pictures itself, so none ever waits for a second dead one
    private func tryScaler() {
        guard trials.wait(timeout: .now()) == .success else { return }
        door.lock()
        proven = nil
        trial += 1
        let n = trial
        door.unlock()
        let d = Renderer.scalerPlan(W, H, OW, OH, false, over.form)
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            guard let s = d.makeTemporalScaler(device: dev), let q = dev.makeCommandQueue(), let cb = q.makeCommandBuffer() else {
                trials.signal()
                return
            }
            // The trial runs on another queue while the game keeps drawing into its own targets.
            func input(_ f: MTLPixelFormat) -> MTLTexture? {
                Renderer.target("trial", d.inputWidth, d.inputHeight, f, [.shaderRead, .renderTarget])
            }
            let o = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: d.outputTextureFormat, width: d.outputWidth, height: d.outputHeight, mipmapped: false)
            o.usage = [.renderTarget, .shaderRead, .shaderWrite]
            o.storageMode = .private
            guard let c = input(d.colorTextureFormat), let z = input(.depth32Float), let m = input(.rg16Float),
                let x = dev.makeTexture(descriptor: o)
            else {
                trials.signal()
                return
            }
            let p = MTLRenderPassDescriptor()
            p.depthAttachment.texture = z
            p.depthAttachment.loadAction = .clear
            p.depthAttachment.storeAction = .store
            p.depthAttachment.clearDepth = 0
            for (i, t) in [c, m].enumerated() {
                let a = p.colorAttachments[i]!
                a.texture = t
                a.loadAction = .clear
                a.storeAction = .store
            }
            guard let e = cb.makeRenderCommandEncoder(descriptor: p) else {
                trials.signal()
                return
            }
            e.endEncoding()
            s.colorTexture = c
            s.depthTexture = z
            s.motionTexture = m
            s.outputTexture = x
            s.inputContentWidth = d.inputWidth
            s.inputContentHeight = d.inputHeight
            s.isDepthReversed = true
            s.reset = true
            s.encode(commandBuffer: cb)
            Drill.stall(s, cb)
            cb.addCompletedHandler { [self] c in
                withExtendedLifetime(q) {
                    defer { trials.signal() }
                    if Drill.lost(c) { return }
                    door.lock()
                    if n == trial { proven = s }
                    door.unlock()
                }
            }
            cb.commit()
        }
    }

    /// what the chip's memory is used for, in bytes
    func memory() -> [(String, Int)] {
        func sum(_ b: [MTLBuffer]) -> Int { b.reduce(0) { $0 + $1.allocatedSize } }
        let arenas = GPU.arenas
        return [
            ("garden indices", sum(gardenIndices.compactMap { $0 })),
            ("surfaces and pictures, scans among them", mats.tex.reduce(0) { $0 + $1.allocatedSize }),
            ("shapes of people, vehicles, trees and all repeated parts", sum(arenas)),
            ("ray tracing for those", blasList.reduce(0) { $0 + $1.size }), ("pages of the town", Pages.shared.held),
            ("ray tracing for the town", pieces.reduce(0) { $0 + ($1.chunks + $1.lit).reduce(0) { $0 + ($1.blas?.size ?? 0) } }),
            ("pictures in the making, for this window size", t.values.reduce(0) { $0 + $1.allocatedSize }),
            ("shadow maps", shadowMap.allocatedSize), ("shadows of what stands still", stillMap.allocatedSize),
            ("bent panels", dentCache.buffer.allocatedSize),
            ("lists written anew for every picture", sum(instB + dynB + dentB + boneB + lightB + gridB + partB + recB + tlasB))
        ]
    }

    // MARK: ray tracing structures
    func traceable(_ list: [Geo]) {
        var tries = 0, seen = Set<Int>()
        var pend: [(Geo, MTLPrimitiveAccelerationStructureDescriptor, MTLAccelerationStructureSizes)] = []
        for g in list where g.blas == nil && g.opaque.count + g.extra.count > 0 && seen.insert(g.gid).inserted {
            let d = MTLAccelerationStructureTriangleGeometryDescriptor()
            d.vertexBuffer = g.vb
            d.vertexBufferOffset = g.vo
            d.vertexStride = 32
            d.vertexFormat = .float3
            d.indexBuffer = g.ib
            d.indexBufferOffset = g.io
            d.indexType = g.kind
            d.triangleCount = (g.opaque.count + g.extra.count - g.rasterOnly) / 3
            d.opaque = true
            let p = MTLPrimitiveAccelerationStructureDescriptor()
            p.geometryDescriptors = [d]
            pend.append((g, p, dev.accelerationStructureSizes(descriptor: p)))
        }
        // built in batches side by side in one shared working space, then each moved into a structure of just the size it turned out to need
        let most = 64 << 20
        func round(_ n: Int) -> Int { (max(n, 256) + 255) & ~255 }
        var room: MTLBuffer?
        var i = 0
        while i < pend.count {
            autoreleasepool {
                let i0 = i
                var tot = 0
                repeat {
                    tot += round(pend[i].2.buildScratchBufferSize)
                    i += 1
                } while i < pend.count && tot + round(pend[i].2.buildScratchBufferSize) <= most
                if room == nil || room!.length < tot {
                    room = nil
                    room = GPU.need(
                        dev.makeBuffer(
                            length: max(tot, min(most, pend[i0...].reduce(0) { $0 + round($1.2.buildScratchBufferSize) })),
                            options: .storageModePrivate))
                }
                let n = i - i0, sizes = GPU.need(dev.makeBuffer(length: n * 4, options: .storageModeShared)),
                    cb = GPU.need(GPU.queue.makeCommandBuffer()), e = GPU.need(cb.makeAccelerationStructureCommandEncoder())
                var at = 0, big: [MTLAccelerationStructure] = []
                for (_, p, s) in pend[i0..<i] {
                    let a = GPU.need(dev.makeAccelerationStructure(size: s.accelerationStructureSize))
                    e.build(accelerationStructure: a, descriptor: p, scratchBuffer: room!, scratchBufferOffset: at)
                    at += round(s.buildScratchBufferSize)
                    big.append(a)
                }
                e.endEncoding()
                let e2 = GPU.need(cb.makeAccelerationStructureCommandEncoder())
                for k in 0..<n { e2.writeCompactedSize(accelerationStructure: big[k], buffer: sizes, offset: k * 4) }
                e2.endEncoding()
                guard GPU.submit(cb).wait(timeout: .now() + 60) == .success else { GPU.stop("tracing structures timed out") }
                let want = sizes.contents().assumingMemoryBound(to: UInt32.self)
                if cb.error == nil && !Drill.eats("structure") && (0..<n).allSatisfy({ want[$0] > 0 && Int(want[$0]) <= big[$0].size }) {
                    let c2 = GPU.need(GPU.queue.makeCommandBuffer()), e = GPU.need(c2.makeAccelerationStructureCommandEncoder()),
                        tight = (0..<n).map { GPU.need(dev.makeAccelerationStructure(size: max(Int(want[$0]), 256))) }
                    for k in 0..<n { e.copyAndCompact(sourceAccelerationStructure: big[k], destinationAccelerationStructure: tight[k]) }
                    e.endEncoding()
                    guard GPU.submit(c2).wait(timeout: .now() + 60) == .success else {
                        GPU.stop("packing the tracing structures timed out")
                    }
                    if c2.error == nil && !Drill.eats("packing") {
                        for k in 0..<n { pend[i0 + k].0.blas = tight[k] }
                        blasList += tight
                        tries = 0
                        return
                    }
                }
                GPU.queue = GPU.need(dev.makeCommandQueue())
                tries += 1
                if tries < 5 {
                    i = i0
                    usleep(UInt32(tries) * 50_000)
                } else {
                    tries = 0
                    unmade += pend[i0..<i].map(\.0)
                    Startup.log("graphics: \(i - i0) things missing in mirrors for now")
                }
            }
        }
    }

    // MARK: gathering
    private struct Batch { var gid: Int, fade: Int32, n: Int32, src: UnsafePointer<SInst>, w: Int32 }
    private struct Draw { var geo: Geo, fade: Bool, first: Int, n: Int, far: Range<Int>?, near: Float = 0, w = 0, packed: Int = -1 }
    private var gardenIndices = [MTLBuffer?](repeating: nil, count: Renderer.rings)

    // Long views across the gardens leave thousands of short runs after back-face and skyline tests.
    // Copy only the surviving indices, in order. Keep big ranges in their original buffers.
    private func joinGarden(_ list: inout [Draw]) {
        guard list.count > 360 else { return }
        let capacity = 2560 * 1024
        if gardenIndices[ring] == nil {
            gardenIndices[ring] = dev.makeBuffer(length: capacity, options: .storageModeShared)
            gardenIndices[ring]?.label = "garden indices"
        }
        guard let buffer = gardenIndices[ring] else { return }
        let dst = buffer.contents()
        var used = 0, put = 0, i = 0
        func bytes(_ d: Draw) -> Int {
            guard !d.fade, let r = d.far, r != d.geo.cut else { return 0 }
            return r.count * d.geo.step
        }
        var sizes = [Int](repeating: 0, count: 32)
        for d in list {
            let n = bytes(d)
            if n < 8192 { sizes[n / 256] += n + 4 }
        }
        var limit = 0
        for n in sizes {
            if used + n > capacity { break }
            used += n
            limit += 256
        }
        used = 0
        while i < list.count {
            var d = list[i]
            let n = bytes(d)
            var j = i + 1
            if n > 0 && n < limit {
                while j < list.count && list[j].geo === d.geo && list[j].w == d.w {
                    let s = bytes(list[j])
                    if s == 0 || s >= limit { break }
                    j += 1
                }
            }
            if j > i + 1 {
                used = (used + 3) & ~3
                d.packed = used
                let src = d.geo.ib.contents() + d.geo.io
                for k in i..<j {
                    let r = list[k].far!
                    let size = r.count * d.geo.step
                    memcpy(dst + used, src + r.lowerBound * d.geo.step, size)
                    used += size
                }
                d.far = 0..<((used - d.packed) / d.geo.step)
            }
            list[put] = d
            put += 1
            i = j
        }
        list.removeLast(list.count - put)
    }

    private let hz = Horizon()
    private var squares: [(Int, Geo, Range<Int>, Int, Int)] = []
    /// the shapes of all that is repeated in the town, by number, for the sorting in `collect`; they stay as long as the town does. Never put in here what comes and goes, such as a finest car body or a door cut out of one: it would be held for good, and these lists would grow with every new number. What moves holds its shape itself, and a picture on its way holds the buffers it draws from
    private var allGeos: [Geo?] = []
    private func reg(_ g: Geo) {
        while allGeos.count <= g.gid { allGeos.append(nil) }
        allGeos[g.gid] = g
    }
    private var counts: [Int] = [], starts: [Int] = []
    /// for the memory test: how many geometries are held here, and how long the lists by their number are
    var known: (geos: Int, rows: Int) { (allGeos.reduce(0) { $0 + ($1 == nil ? 0 : 1) }, allGeos.count + counts.count + starts.count) }
    private struct DynDraw {
        var node: Node, geo: Geo, idx: Int, c: V3, r: Float, skin: Bool, shadow: Bool, by: (Geo, Geo, Geo), hair: HairGeo? = nil,
            sway: Sway? = nil, near: Float = 0, shell = 0, bare = false, part = false, dentSource: Geo? = nil,
            baked = SIMD4<Int32>(repeating: -1)
        // Simpler changes the index buffer alone. Bake the original vertices once for all index lists.
        var dented: Bool { dentSource != nil }
        func at(_ casc: Int) -> Geo { casc < 0 ? geo : (casc == 0 ? by.0 : (casc == 1 ? by.1 : by.2)) }
    }
    // seconds since the last picture, time and wetness, for hair that swings
    private var beat: Float = 0, clock: Float = 0, damp: Float = 0
    private var zoom: Float = 1  // through a long lens hair looks as close as it is large
    /// the distance from which a point of each shadow map is as large as a point of the picture: versions made for that distance are fine enough to throw a shadow into it
    private static let shadeFrom: [Float] = cascR.map { $0 * 2 / 2048 / 0.001124 }
    private var dyn: [DynDraw] = [], batches: ContiguousArray<Batch> = []
    private let ident = UnsafeMutablePointer<SInst>.allocate(capacity: 1)
    private struct Planes {
        var p: [V4]
        func hit(_ c: V3, _ r: Float) -> Bool {
            for q in p where q.x * c.x + q.y * c.y + q.z * c.z + q.w < -r { return false }
            return true
        }
        /// is any of an upright box in view? A little wider than it is, for the shift of the points from picture to picture
        func hit(_ lo: V3, _ hi: V3) -> Bool {
            let c = (lo + hi) * 0.5, h = (hi - lo) * 0.5
            for q in p where q.x * c.x + q.y * c.y + q.z * c.z + q.w < -(abs(q.x) * h.x + abs(q.y) * h.y + abs(q.z) * h.z + 0.3) {
                return false
            }
            return true
        }
    }
    private static func planes(_ m: simd_float4x4) -> Planes {
        let t = simd_transpose(m)
        var a: [V4] = [t.columns.3 + t.columns.0, t.columns.3 - t.columns.0, t.columns.3 + t.columns.1, t.columns.3 - t.columns.1]
        for i in a.indices { a[i] /= simd_length(V3(a[i].x, a[i].y, a[i].z)) }
        return Planes(p: a)
    }

    // Only the view through the shop front can reach the street. Keep the reveals inside the opening.
    private func opening(_ s: ShopFloor, _ eye: V3) -> Planes {
        let o = world.shift, e = eye - o, a = s.local(V2(e.x, e.z)), d = -a.y - 0.28
        guard d > 0 else { return Planes(p: []) }
        let out = v3(s.room.out, 0), t = v3(s.room.t, 0), up = V3(0, 1, 0)
        let w = s.room.half + 0.08, y = e.y - s.room.y
        let right: V3 = out * (w - a.x) - t * d
        let left: V3 = out * (w + a.x) + t * d
        let top: V3 = out * (s.ceiling - y) - up * d
        let bottom: V3 = out * (y + 0.10) + up * d
        let normals = [out, right, left, top, bottom]
        return Planes(
            p: normals.map {
                let n = simd_normalize($0)
                return V4(n, -simd_dot(n, eye))
            })
    }

    // The walkthrough records the actual batches, including the transition to drawn windows.
    final class ShopSurvey {
        var buildings: [Int: [(V3, V3)]] = [:]
        var goods = 0, skipped = 0, neighbours = 0, host = -1
    }
    var survey: ShopSurvey?

    func through(_ s: ShopFloor, _ lens: V3, _ drawn: ShopSurvey) -> Set<Int> {
        let p = opening(s, rel(lens))
        return Set(
            drawn.buildings.compactMap { id, boxes in
                boxes.contains { p.hit($0.0, $0.1) } ? id : nil
            })
    }

    // Project the solid counter fronts from the eye. A whole bounding sphere must be behind one.
    private struct StockView {
        let picture: Planes
        var hidden: [Planes] = []

        init(_ at: SInst, _ eye: V3, _ view: Planes, _ counters: [V4]) {
            let m = simd_transpose(simd_float4x4(columns: (at.r0, at.r1, at.r2, V4(0, 0, 0, 1))))
            picture = Planes(p: view.p.map { m.transpose * $0 })
            let e = m.inverse * V4(eye, 1)
            for c in counters {
                let d = e.z - c.w
                if d < 0.05 { continue }
                let normals = [V3(d, 0, c.x - e.x), V3(-d, 0, e.x - c.y), V3(0, -d, e.y - c.z)]
                var p = normals.map {
                    let n = simd_normalize($0)
                    return V4(n, -simd_dot(V4(n, 0), e))
                }
                p.append(V4(0, 0, -1, c.w))
                hidden.append(Planes(p: p))
            }
        }

        func sees(_ a: GStand, _ g: Geo) -> Bool {
            let b = V4(g.center, 1), c = V3(simd_dot(a.r0, b), simd_dot(a.r1, b), simd_dot(a.r2, b))
            let size = a.r0 * a.r0 + a.r1 * a.r1 + a.r2 * a.r2
            let r = g.radius * sqrt(max(size.x, size.y, size.z)) + 0.01
            if !picture.hit(c, r) { return false }
            for q in hidden where q.hit(c, -r) { return false }
            return true
        }
    }

    static let boneMax = 96000
    private func addFade(_ f: Float) -> Int32 { Int32(clampf((f + 1) * 64, 1, 128)) }
    /// far building faces that survive culling, as runs of indices, and near ones as repeated parts
    private func collect(
        _ eye: V3, _ vis: (V3, Float) -> Bool, _ limit: Float, main: Bool, casc: Int,
        shop: ShopFloor? = nil, street: Bool = true, box: (V3, V3) -> Bool = { _, _ in true }
    ) -> [Draw] {
        batches.removeAll(keepingCapacity: true)
        var out: [Draw] = []
        let town = !pieces.isEmpty
        let garden = main && town ? City.town?.garden : nil
        let plan = V2(eye.x, eye.z) + V2(org.x - away.x, org.z - away.z)
        let grove = TownGarden.inside(plan) ? garden : nil
        let tiny: Float = town && !main ? [0, 0, 0.26, 0.9][casc] : 0, plainer = town && main ? 1 + 0.35 * sky.lights : 1
        let fine = Renderer.on(1)
        squares.removeAll(keepingCapacity: true)
        hz.fine.removeAll(keepingCapacity: true)
        if fine && street {
            var base = 0
            for (wi, W) in all.enumerated() {
                let o = W.shift
                defer { base += W.chunks.count }
                if let q = W.bound, !vis(q.0 + o, q.1) { continue }
                for (gi, k) in W.chunks.enumerated() where casc < k.casts && vis(k.center + o, k.radius) {
                    let d = simd_distance(k.center + o, eye) - k.radius
                    if d >= limit { continue }
                    let g = k.simple != nil && d > 170 ? k.simple! : k
                    for (ci, c) in g.cells.enumerated() where vis(c.1 + o, c.2) {
                        squares.append((base + gi, g, c.0, wi, ci))
                        if main { hz.fine.append((c.1 + o, c.2)) }
                    }
                }
                // fronts and yards close by, and what lies on the ground, go by squares too: those behind houses are left out
                for g in W.details where !g.cells.isEmpty && (main || casc < min(2, g.casts)) && vis(g.center + o, g.radius) {
                    let far = min(limit, g.upTo)
                    for (ci, c) in g.cells.enumerated() where simd_distance(c.1 + o, eye) - c.2 < far && vis(c.1 + o, c.2) {
                        squares.append((-1, g, c.0, wi, ci))
                        if main { hz.fine.append((c.1 + o, c.2)) }
                    }
                }
            }
        }
        if main {
            if street { hz.update(all, version, eye, vis, open: shop?.host ?? -1) }
            survey?.host = shop?.host ?? -1
        }
        // walls and roofs that only show their backs are left out, and those behind the first row of houses
        let turn = main && Renderer.on(39), behind = turn && Renderer.on(29) && !Renderer.everything
        if fine {
            var run: (Geo, Range<Int>, Int)? = nil
            func end() {
                if let r = run {
                    out.append(Draw(geo: r.0, fade: false, first: 0, n: 1, far: r.1, w: r.2))
                    run = nil
                }
            }
            for (i, q) in squares.enumerated() {
                if main && (hz.fineHid[i] || (q.0 >= 0 && hz.chunks[q.0])) { continue }
                func add(_ a: Range<Int>) {
                    if let r = run, r.0 === q.1, r.1.upperBound == a.lowerBound {
                        run = (r.0, r.1.lowerBound..<a.upperBound, r.2)
                    } else {
                        end()
                        run = (q.1, a, q.3)
                    }
                }
                if turn {
                    let e = eye - all[q.3].shift, c = q.1.cells[q.4], most = simd_distance(e, c.1) + c.2
                    let o = all[q.3].shift, off = simd_distance(e, c.1) + c.2 > 12
                    for s in q.1.sides[q.4] where !s.away(e, most) {
                        if behind && s.r.count > 30 && (!box(s.lo + o, s.hi + o) || off && hz.hides(eye, s.lo + o, s.hi + o)) { continue }
                        add(s.r)
                    }
                } else {
                    add(q.2)
                }
            }
            end()
        }
        // trees and other single things one by one: those behind houses are left out
        let eye0 = eye, vis0 = vis, alone = main && Renderer.on(34), each = Renderer.on(29), simple = main && Renderer.on(36)
        for (wi, W) in all.enumerated() {
            let o = W.shift, eye = eye0 - o
            func vis(_ p: V3, _ r: Float) -> Bool { vis0(p + o, r) }
            let h0 = main && street ? hz.from[wi] : (b: 0, c: 0, k: 0)
            if let q = W.bound, !vis(q.0, q.1) || simd_distance(q.0, eye) - q.1 > limit { continue }
            for (gi, k) in W.chunks.enumerated()
            where street && !(main && hz.chunks[h0.k + gi]) && casc < k.casts && vis(k.center, k.radius)
                && simd_distance(k.center, eye) - k.radius < limit
            {
                let g = k.simple != nil && simd_distance(k.center, eye) - k.radius > 170 ? k.simple! : k
                if !fine && !g.opaque.isEmpty { out.append(Draw(geo: g, fade: false, first: 0, n: 1, far: g.opaque, w: wi)) }
                if !g.cut.isEmpty { out.append(Draw(geo: g, fade: false, first: 0, n: 1, far: g.cut, w: wi)) }
            }
            for g in W.details where street {
                let d = simd_distance(g.center, eye) - g.radius
                if d < min(limit, g.upTo), main || casc < min(2, g.casts), vis(g.center, g.radius) {
                    if !g.opaque.isEmpty && !(fine && !g.cells.isEmpty) {
                        out.append(Draw(geo: g, fade: false, first: 0, n: 1, far: g.opaque, w: wi))
                    }
                    if !g.cut.isEmpty { out.append(Draw(geo: g, fade: false, first: 0, n: 1, far: g.cut, w: wi)) }
                }
            }
            let near = main ? World.near : (casc < 2 ? World.near : 0), fw = World.fade
            var last: (Geo, Range<Int>)? = nil
            func flush() {
                if let l = last {
                    out.append(Draw(geo: l.0, fade: false, first: 0, n: 1, far: l.1, w: wi))
                    last = nil
                }
            }
            for (ci, cell) in W.bldCells.enumerated() where street {
                let (cc, cr) = W.bldBounds[ci]
                if simd_distance(cc, eye) - cr > limit || !vis(cc, cr) { continue }
                for bi in cell {
                    if main && hz.blds[h0.b + bi] { continue }
                    let b = W.blds[bi]
                    let d = simd_distance(b.center, eye) - b.radius
                    if d > limit || !vis(b.center, b.radius) { continue }
                    let g = W.chunks[b.chunk]
                    let f =
                        near <= 0 || (b.own == nil && W.bound != nil) ? 0 : (main ? clampf((near + fw - d) / fw, 0, 1) : (d < near ? 1 : 0))
                    // 1 = fully modelled
                    if f < 1 {
                        if main, let survey {
                            let a = v3(b.a, b.center.y - b.radius), z = v3(b.b, b.hi)
                            survey.buildings[bi, default: []].append((simd_min(a, z) + o, simd_max(a, z) + o))
                        }
                        let far = d > Bld.away && Renderer.on(42) ? b.lean ?? b.far : b.far
                        if let paint = b.painted, main || d > 60 {
                            out.append(Draw(geo: g, fade: f > 0, first: f > 0 ? Int(addFade(f - 1)) : 0, n: 1, far: paint, w: wi))
                        }
                        if f > 0 {
                            flush()
                            out.append(Draw(geo: g, fade: true, first: Int(addFade(f - 1)), n: 1, far: b.far, w: wi))
                        } else if let l = last, l.0 === g, l.1.upperBound == far.lowerBound {
                            last = (g, l.1.lowerBound..<far.upperBound)
                        } else {
                            flush()
                            last = (g, far)
                        }
                    }
                    if f > 0 {
                        for r in b.runs {
                            let m = W.models[r.model]
                            var k = main ? 0 : min(max(casc, 0) + m.cast, m.lods.count - 1)
                            if !main && casc >= 0 && Renderer.on(18) {
                                let e = max(d, Renderer.shadeFrom[casc])
                                while k < m.lods.count - 1 && e > m.dist[k] { k += 1 }
                            }
                            while k < m.lods.count - 1 && d > m.dist[k] { k += 1 }
                            if d > m.dist[k] { continue }
                            if !main && d > m.shadow { continue }
                            let g = m.lods[k], gid = (simple ? g.seen(d) : g).gid,
                                src = (b.own ?? UnsafePointer(W.insts.baseAddress!)) + r.first, fade = f < 1 ? addFade(f) : 0
                            if !(main && each) {
                                if main, let survey {
                                    for i in 0..<r.count { survey.buildings[bi, default: []].append(g.bounds(src[i], o, 0.1)) }
                                }
                                batches.append(Batch(gid: gid, fade: fade, n: Int32(r.count), src: src, w: Int32(wi)))
                                continue
                            }
                            // window by window: those beside the picture and behind other houses are left out
                            let much: Float = g.leafy ? 0.6 : 0.1
                            var from = 0
                            for i in 0...r.count {
                                if i < r.count {
                                    let e = g.bounds(src[i], o, much)
                                    if box(e.0, e.1) && !hz.hides(eye0, e.0, e.1) {
                                        survey?.buildings[bi, default: []].append(e)
                                        continue
                                    }
                                }
                                if i > from {
                                    batches.append(Batch(gid: gid, fade: fade, n: Int32(i - from), src: src + from, w: Int32(wi)))
                                }
                                from = i + 1
                            }
                        }
                    }
                }
            }
            flush()
            for (ni, (cc, cr, list)) in W.cells.enumerated() {
                if main && street && hz.cells[h0.c + ni] { continue }
                let cd = simd_distance(cc, eye) - cr
                if cd > min(limit, 900) || !vis(cc, cr) { continue }
                list.withUnsafeBufferPointer { lp in
                    for i in 0..<lp.count {
                        let q = lp[i]
                        let off = simd_distance(q.p, eye), low = simple ? off - q.r : 0
                        if off - q.r > limit || !vis(q.p, q.r) { continue }
                        let model: Int
                        if let grove, q.model == grove.streetTree {
                            model = grove.treeWithDistance
                        } else {
                            model = q.model
                        }
                        let m = W.models[model]
                        if let s = shop, q.model != s.roomModel && q.model != s.frontModel {
                            if !street { continue }
                            // Another room is only visible from in front of its own glass.
                            if m.shadow == 0 && W.shops.contains(where: { $0.roomModel == q.model }) {
                                let a = q.inst, n = V3(a.r0.z, a.r1.z, a.r2.z)
                                if simd_dot(eye - q.p, n) <= 0 {
                                    survey?.neighbours += 1
                                    continue
                                }
                            }
                        }
                        if !main && (off > m.shadow || q.r < tiny) { continue }
                        let d = main && m.shade > 0 ? max(off, min(off * plainer, 600)) : off
                        var k = main ? 0 : min(max(casc, casc == 2 && town ? m.shade + 1 : m.shade) + m.cast, m.lods.count - 1)
                        if !main && casc >= 0 && Renderer.on(18) && !m.lods[0].leafy {
                            let e = max(d, Renderer.shadeFrom[casc])
                            while k < m.lods.count - 1 && e > m.dist[k] { k += 1 }
                        }
                        while k < m.lods.count - 1 && d > m.dist[k] { k += 1 }
                        if d > m.dist[k] { continue }
                        if alone {
                            let g = m.lods[k], much: Float = g.leafy ? 0.6 : 0.1
                            if each {
                                let e = g.bounds(q.inst, o, much)
                                if !box(e.0, e.1) || street && hz.hides(eye0, e.0, e.1) { continue }
                            } else if street && g.tris > 60 && off > 30 && hz.hides(eye0, q.p + o, q.r + much) {
                                continue
                            }
                        }
                        let src = UnsafeRawPointer(lp.baseAddress! + i).advanced(by: MemoryLayout<Placed>.offset(of: \Placed.inst)!)
                            .assumingMemoryBound(to: SInst.self)
                        let e = m.dist[k]
                        if main && k < m.lods.count - 1 && d > e * (1 - m.soft) {
                            let f = clampf((e - d) / (e * m.soft), 0.02, 0.98)
                            batches.append(Batch(gid: m.lods[k].seen(low).gid, fade: addFade(f), n: 1, src: src, w: Int32(wi)))
                            batches.append(Batch(gid: m.lods[k + 1].seen(low).gid, fade: addFade(f - 1), n: 1, src: src, w: Int32(wi)))
                        } else if main && k == m.lods.count - 1 && d > e * 0.9 {
                            batches.append(
                                Batch(gid: m.lods[k].seen(low).gid, fade: addFade((e - d) / (e * 0.1)), n: 1, src: src, w: Int32(wi)))
                        } else {
                            batches.append(Batch(gid: m.lods[k].seen(low).gid, fade: 0, n: 1, src: src, w: Int32(wi)))
                        }
                    }
                }
            }
        }
        if garden != nil && TownGarden.longView(plan) {
            let before = out.count
            joinGarden(&out)
            if prof { tris["garden runs"] = "static runs \(before) → \(out.count)" }
        }
        // sort into one instanced draw per mesh
        let G = allGeos.count * 2
        if counts.count < G {
            counts = Array(repeating: 0, count: G)
            starts = counts
        }
        for i in 0..<G { counts[i] = 0 }
        for b in batches { counts[b.gid * 2 + (b.fade > 0 ? 1 : 0)] += Int(b.n) }
        var o = instUsed
        for i in 0..<G {
            starts[i] = o
            if counts[i] > 0, let g = allGeos[i / 2] { out.append(Draw(geo: g, fade: i & 1 == 1, first: o, n: counts[i], far: nil)) }
            o += counts[i]
        }
        // grows with what it once had to hold; what was drawn from the old one keeps it
        if (o + out.count) * 64 > instB[ring].length {
            let old = instB[ring],
                b = GPU.need(dev.makeBuffer(length: max(old.length * 2, (o + out.count) * 96), options: .storageModeShared))
            b.label = "instances"
            memcpy(b.contents(), old.contents(), instUsed * 64)
            instB[ring] = b
            if Memory.on { print("room for \(b.length / 64) things in picture \(frame)") }
        }
        let dst = instB[ring].contents().bindMemory(to: SInst.self, capacity: instB[ring].length / 64)
        for b in batches {
            let i = b.gid * 2 + (b.fade > 0 ? 1 : 0)
            let s = starts[i]
            memcpy(dst + s, b.src, Int(b.n) * 64)
            let o = all[Int(b.w)].shift
            if o != V3(0, 0, 0) {
                for k in 0..<Int(b.n) {
                    dst[s + k].r0.w += o.x
                    dst[s + k].r1.w += o.y
                    dst[s + k].r2.w += o.z
                }
            }
            if b.fade > 0 { for k in 0..<Int(b.n) { dst[s + k].tint.w += 2 * Float(b.fade) } }
            starts[i] = s + Int(b.n)
        }
        instUsed = o
        // leaves and other things with holes from near to far: what lies behind a leaf is then left out before it is coloured. The solid parts need no order
        if main && Renderer.on(27) {
            for i in out.indices {
                let d = out[i]
                if d.far != nil {
                    out[i].near = max(simd_distance(d.geo.center + all[d.w].shift, eye) - d.geo.radius, 0)
                    continue
                }
                if d.geo.cut.isEmpty { continue }
                func far(_ q: SInst) -> Float { simd_distance(V3(q.r0.w, q.r1.w, q.r2.w), eye) }
                var b = UnsafeMutableBufferPointer(start: dst + d.first, count: d.n)
                if d.n > 1 && d.geo.leafy { b.sort { far($0) < far($1) } }
                out[i].near = b.reduce(Float(1e9)) { min($0, far($1)) }
            }
        }
        for i in out.indices where out[i].far != nil {
            let f = out[i].fade ? out[i].first : 0
            if f == 0 {
                out[i].first = all[out[i].w].first
            } else {
                var q = SInst.at(all[out[i].w].shift)
                q.tint.w = 2 * Float(f)
                dst[instUsed] = q
                out[i].first = instUsed
                instUsed += 1
            }
        }
        return out
    }

    private func measure(_ e: MTLComputeCommandEncoder, wide: Bool, into b: MTLBuffer, offset: Int = 0) {
        let p = mats.compute("meterWide"), many = wide && p.maxTotalThreadsPerThreadgroup >= 864,
            one = MTLSize(width: 1, height: 1, depth: 1)
        e.setComputePipelineState(many ? p : mats.compute("meterKernel"))
        e.setTexture(bloom[3], index: 0)
        e.setBuffer(b, offset: offset, index: 0)
        if many { e.setThreadgroupMemoryLength(256, index: 0) }
        e.dispatchThreadgroups(one, threadsPerThreadgroup: many ? MTLSize(width: 36, height: 24, depth: 1) : one)
    }
    /// for the self test: the brightness of the last picture as both meters see it
    func meters() -> (Float, Float) {
        let a = GPU.need(dev.makeBuffer(length: 16)), b = GPU.need(dev.makeBuffer(length: 16)),
            cb = GPU.need(GPU.queue.makeCommandBuffer()), e = GPU.need(cb.makeComputeCommandEncoder())
        measure(e, wide: false, into: a)
        measure(e, wide: true, into: b)
        e.endEncoding()
        guard GPU.submit(cb).wait(timeout: .now() + 30) == .success, cb.error == nil else { GPU.stop("meter test failed") }
        func f(_ x: MTLBuffer) -> Float { x.contents().load(as: Float.self) }
        return (f(a), f(b))
    }
    /// for the self test: how many lamps are missing from the square of a point they light, and the usual length of a list
    func missing(_ sc: Scene, points: Int) -> (Int, Int, Float) {
        let gp = gridB[ring].contents().bindMemory(to: UInt16.self, capacity: 96 * 96 * 32), side = Int(gridAt.w),
            lp = lightB[ring].contents().bindMemory(to: GLight.self, capacity: 1024), n = lampN, go = V2(gridAt.x, gridAt.y), gs = gridAt.z
        var bad = 0, lit = 0, len = 0, cells = 0, dice = RNG(11)
        for c in 0..<side * side {
            let c = Int(gp[c * 32] & 255)
            if c > 0 {
                len += c
                cells += 1
            }
        }
        for i in 0..<n {
            let l = lp[i], R = l.pos.w
            for _ in 0..<points {
                let q = V3(l.pos.x, l.pos.y, l.pos.z) + V3(dice.r(-R, R), dice.r(-R, R), dice.r(-R, R)),
                    v = q - V3(l.pos.x, l.pos.y, l.pos.z), d = simd_length(v)
                if d > R || d < 1e-3 { continue }
                let c = simd_dot(v / d, V3(l.dir.x, l.dir.y, l.dir.z))
                if l.col.w > 2.5 { if c * 1.15 + 0.02 <= 0 { continue } } else if l.col.w == 1, c <= l.dir.w { continue }
                let x = Int(((q.x - go.x) / gs).rounded(.down)), y = Int(((q.z - go.y) / gs).rounded(.down))
                if x < 0 || y < 0 || x >= side || y >= side { continue }
                lit += 1
                let g = gp + (y * side + x) * 32, k = Int(g[0] & 255)
                if k >= 31 { continue }
                var found = false
                for j in 1...max(k, 1) where Int(g[j]) == i { found = true }
                if !found { bad += 1 }
            }
        }
        return (bad, lit, Float(len) / Float(max(cells, 1)))
    }
    /// shadow maps 1 to 3: when, where and under which sun the things that stand still were last drawn; maps 1 and 2 keep them in a store of their own, on which cars and people are drawn anew
    private var still = [(ok: Bool, at: Int, c: V3, sun: V3)](repeating: (false, 0, .zero, .zero), count: 4)
    private(set) var stillMap: MTLTexture
    /// stores drawn beside the light of the last picture (part 32), with their view and middle: they are taken into use at the start of the next one
    private var early: [(vp: simd_float4x4, c: V3)?] = [nil, nil, nil, nil]
    private let lines = (0..<8).map { _ in SunLine() }  // for the four maps, three stores that are drawn early, and the light itself
    private var shadeB = (0..<rings).map { _ in GPU.need(GPU.dev.makeBuffer(length: SunLine.bytes, options: .storageModeShared)) }
    /// parked cars, benches, signs: what has not moved for half a second is kept along with the houses in the stores of maps 1 and 2, until one of them moves off
    private var kept: [[Node]] = [[], [], []]
    private var gridAt = V4.zero, lampN = 0
    // how strong each lamp of a square is; written before it is read
    private let gridKey = UnsafeMutablePointer<Float>.allocate(capacity: 96 * 96 * 32)
    private var tInst: [(MTLAccelerationStructure, simd_float4x4, Geo, V4, UInt32, UInt32, UInt32)] = []
    private var full = Set<String>()
    private func limit(_ name: String) { if full.insert(name).inserted { Startup.log("graphics: \(name) full, some things left out") } }
    private func walk(_ root: Node, _ eye: V3) -> Bool {
        dyn.removeAll(keepingCapacity: true)
        let strikes = dentB[ring].contents().assumingMemoryBound(to: V4.self)
        var nextStrike = 1
        let db = dynB[ring].contents().bindMemory(to: DInst.self, capacity: 4096),
            bb = boneB[ring].contents().bindMemory(to: V4.self, capacity: Renderer.boneMax * 3)
        var n = 0
        boneUsed = 0
        soles = 0
        let f = Int(frame), simple = Renderer.on(36),
            prints = soleB[ring].contents().bindMemory(to: SolePrint.self, capacity: SolePrint.most)
        func rows(_ m: simd_float4x4) -> (V4, V4, V4) {
            let t = simd_transpose(m)
            return (t.columns.0, t.columns.1, t.columns.2)
        }
        let jump = moved != V3(0, 0, 0), mv = V4(moved, 0)
        func here(_ m: simd_float4x4) -> simd_float4x4 {
            var m = m
            m.columns.3 += mv
            return m
        }
        // kin: whatever it hangs on was there in the last picture too
        func go(_ x: Node, _ p: simd_float4x4, _ shadow: Bool, _ kin: Bool, _ reflect: Bool, _ hub: Bool = false) {
            if x.isHidden && !x.shadowOnly {
                x.seen = -10
                return
            }
            let w = p * x.local
            let known = kin && x.seen == f - 1, turn = x.was, old = jump ? here(x.world) : x.world,
                pr = known ? (hub ? x.parent.map { $0.prev * x.local } : turn.map { old * simd_float4x4($0) }) ?? old : w
            if turn != nil { x.was = nil }
            let rest = x.rest
            x.rest = 0
            x.prev = pr
            x.world = w
            x.seen = x.shadowOnly ? -10 : f
            let sh = shadow && x.castsShadow, mirrors = reflect && x.reflects
            if !x.shadowOnly {
                for c in x.children { go(c, w, sh, known, mirrors, turn != nil) }
            }
            if let q = x.close, simd_distance(V3(w.columns.3.x, w.columns.3.y, w.columns.3.z), eye) < q.0 {
                go(q.1, w, sh, known, mirrors)
                return
            }
            guard let base = x.geometry else { return }
            var g = base
            if n >= 4090 {
                limit("moving instances")
                return
            }
            let o3 = x.lodSource == nil ? w.columns.3 : p.columns.3, s = max(x.simdScale.x, x.simdScale.y, x.simdScale.z),
                c4 = w * V4(g.center, 1), c = V3(c4.x, c4.y, c4.z), d = simd_distance(V3(o3.x, o3.y, o3.z), eye)
            for (a, l) in x.lods where d > a { g = l }
            func coarse(_ i: Int) -> Geo {
                var o = g
                if Renderer.on(17) && !(i == 0 && (x.rig != nil || x.bones != nil)) {
                    if g.trace != nil, let l = x.lods.first, d <= l.0 { o = l.1 }
                    let e = max(d, Renderer.shadeFrom[i])
                    for (a, l) in x.lods where e > a { o = l }
                }
                return o
            }
            var i = DInst()
            (i.r0, i.r1, i.r2) = rows(w)
            (i.p0, i.p1, i.p2) = rows(pr)
            i.tint = V4(x.tint, x.seed)
            i.ids.z = x.override.map { UInt32($0.rawValue + 1) } ?? 0
            i.ids.w = x.rig == nil && x.bones == nil ? (known ? 0 : 1) : x.who
            i.ids.y = x.sweep.bitPattern
            let damage = d <= 25 ? x.damage : nil
            let dents = damage?.write(x, f, strikes, &nextStrike) ?? 0
            var r = g.radius * s
            if let rig = x.rig {
                let nb = rig.palette.count
                if boneUsed + nb * 2 > Renderer.boneMax {
                    limit("bones")
                    return
                }
                i.ids.x = UInt32(boneUsed)
                i.ids.y = UInt32(boneUsed + nb)
                let now = rig.palette.map { w * $0 }, valid = known && x.palette == f - 1 && x.lastPalette.count == nb,
                    old = valid ? x.lastPalette : now
                if !valid { i.ids.y = i.ids.x }
                x.palette = f
                x.lastPalette = now
                for k in 0..<nb {
                    let q = rows(now[k]), z = rows(valid && jump ? here(old[k]) : old[k])
                    let a = (boneUsed + k) * 3, b = (boneUsed + nb + k) * 3
                    bb[a] = q.0
                    bb[a + 1] = q.1
                    bb[a + 2] = q.2
                    bb[b] = z.0
                    bb[b + 1] = z.1
                    bb[b + 2] = z.2
                }
                boneUsed += nb * 2
                r = 1.5
                if !x.shadowOnly && d < SolePrint.far, let q = x.soles { SolePrint.add(q, w, d, s, to: prints, &soles) }
                if d < 45 && mirrors {
                    for (j, (k, q, _)) in x.rtParts.enumerated() {
                        if let b = q.blas {
                            let t = j < x.rtTint.count ? x.rtTint[j] : V4(0, 0, 0, 0), own = t.w < 0.5
                            tInst.append(
                                (b, now[k], q, own ? V4(1, 1, 1, 0) : V4(t.x, t.y, t.z, 0), own ? 0 : UInt32(M.flat.rawValue + 1), 0, 0))
                        }
                    }
                }
                if let h = x.hair, h.hang > 0, d * zoom < 26 {
                    if x.sway == nil { x.sway = Sway() }
                    let q = h.carried(h.rest), b = h.bones, p = V4(h.rest, 1),
                        a: V4 = (now[Int(b.x)] * p) * q.x + (now[Int(b.y)] * p) * q.y + (now[Int(b.z)] * p) * q.z, at = V3(a.x, a.y, a.z)
                    x.sway!.step(
                        at, h.hang, beat, f, moved, Sway.wind(at, clock), damp * (1 - clampf(x.shelter, 0, 1)),
                        V3(now[Int(b.x)].columns.2.x, 0, now[Int(b.x)].columns.2.z))
                } else {
                    x.sway = nil
                }
            } else if let bones = x.bones {
                if boneUsed + bones.count * 2 > Renderer.boneMax {
                    limit("bones")
                    return
                }
                i.ids.x = UInt32(boneUsed)
                i.ids.y = UInt32(boneUsed + bones.count)
                var now: [simd_float4x4] = []
                now.reserveCapacity(bones.count)
                for (k, b) in bones.enumerated() {
                    var m = b.world
                    let j = x.bind[k]
                    m.columns.3 = m * V4(-j, 1)
                    now.append(m)
                }
                let valid = known && x.palette == f - 1 && x.lastPalette.count == now.count, old = valid ? x.lastPalette : now
                if !valid { i.ids.y = i.ids.x }
                x.palette = f
                x.lastPalette = now
                for (k, m) in now.enumerated() {
                    let q = rows(m), z = rows(valid && jump ? here(old[k]) : old[k])
                    let a = (boneUsed + k) * 3, b = (boneUsed + bones.count + k) * 3
                    bb[a] = q.0
                    bb[a + 1] = q.1
                    bb[a + 2] = q.2
                    bb[b] = z.0
                    bb[b + 1] = z.1
                    bb[b + 2] = z.2
                }
                boneUsed += bones.count * 2
                r = 1.5
                if d < 45 && mirrors {
                    for (k, q, m) in x.rtParts { if let b = q.blas { tInst.append((b, bones[k].world * m, q, V4(1, 1, 1, 0), 0, 0, 0)) } }
                }
            } else if d < 110, sh, let q = g.trace ?? (g.blas != nil ? g : nil), let b = q.blas {
                let proxy = damage?.traceTransform(w) ?? w
                let owner = damage.map { Damage.rayTag(dents >> 3, $0.dents) } ?? 0
                let material = x.seed >= 2 && g.trace != nil ? UInt32(M.flat.rawValue + 1) : i.ids.z
                tInst.append((b, proxy, q, i.tint, material, i.ids.y, owner))
            }
            // rigid passengers: below the range of fades and wipers
            if x.rig != nil || x.bones != nil { i.ids.z = x.room } else if x.shelter == 1 { i.ids.y = Float(-2).bitPattern }
            let fresh = (x.lodSource ?? g).fresh
            var part: Float = 1, mate: Geo? = nil
            if x.rig == nil, x.bones == nil {
                if x.fade < 1 {
                    part = x.fade
                } else if n + 1 < 4090, x.soft > 0, let (a, l) = x.lods.first(where: { d <= $0.0 }), fresh < 1 || d > a * (1 - x.soft),
                    l.vb !== g.vb || l.vo != g.vo
                {
                    part = min(fresh, (a - d) / (a * x.soft))
                    mate = l
                }
                if part < 1 {
                    part = clampf(part, 0.02, 0.98)
                    i.ids.x = part.bitPattern
                }
            }
            // Expand the culling sphere only after choosing the same detail as the clean car.
            let low = simple ? d * zoom - r : 0
            if dents != 0 {
                i.ids.w |= dents
                r += 0.30
            }
            let casts = sh && d < 120, by = casts ? (coarse(0), coarse(1), coarse(2)) : (g, g, g)
            if casts && part == 1 && x.rig == nil && x.bones == nil && x.hair == nil {
                x.park(known ? rest : -1, SIMD4(base.version, g.version, by.1.version, by.2.version))
            }
            db[n] = i
            dyn.append(
                DynDraw(
                    node: x, geo: g.seen(low), idx: n, c: x.bones != nil || x.rig != nil ? V3(o3.x, o3.y + 0.9, o3.z) : c, r: r,
                    skin: x.bones != nil || x.rig != nil, shadow: casts, by: by, hair: x.hair, sway: x.sway, near: d * zoom, shell: x.shell,
                    bare: x.override != nil, part: part < 1, dentSource: dents != 0 ? g : nil))
            n += 1
            if let m = mate {
                i.ids.x = (part - 1).bitPattern
                db[n] = i
                dyn.append(
                    DynDraw(
                        node: x, geo: m.seen(low), idx: n, c: c, r: max(r, m.radius * s), skin: false, shadow: false, by: (m, m, m),
                        bare: x.override != nil, part: true, dentSource: dents != 0 ? m : nil))
                n += 1
            }
        }
        var base = matrix_identity_float4x4
        base.columns.3 = V4(away - org, 1)
        go(root, base, true, !reset, true)
        return nextStrike > 1
    }

    // MARK: timing of each pass, only for tests
    /// every speed-up has its own bit, so that one run can draw the old and the new way in turn: a cleared bit is the old way
    static var cfg = ProcessInfo.processInfo.environment["CFG"].flatMap { Int($0) } ?? ~0
    static func on(_ bit: Int) -> Bool { cfg >> bit & 1 == 1 }
    /// for tests: leave nothing out that lies behind houses or beside a shop window
    static var everything = false { didSet { Horizon.off = everything } }
    /// a part of the picture (from and to, -1...1) widened until a ball fits in as well; all of it when the ball reaches behind the eye
    static func around(_ c: V3, _ r: Float, _ vp: simd_float4x4, _ old: SIMD4<Float>) -> SIMD4<Float> {
        var a = old
        for i in 0..<8 {
            let q = vp * V4(c + V3(i & 1 > 0 ? r : -r, i & 2 > 0 ? r : -r, i & 4 > 0 ? r : -r), 1)
            if q.w < 0.02 { return SIMD4(-1, -1, 1, 1) }
            let u = V2(q.x, q.y) / q.w
            a = SIMD4(min(a.x, u.x), min(a.y, u.y), max(a.z, u.x), max(a.w, u.y))
        }
        return a
    }
    /// for tests: a slow picture whose bounced light is gathered over hundreds of pictures, with a full ray for every point and no smoothing, to judge the quick way by
    static var truth = false
    // Only drive dents changes this, after timing the ordinary path.
    enum DentProbe {
        case full, filteredRays, direct
    }
    var dentProbe = DentProbe.full

    // Installed during warm-up only in drive dents.
    final class CarCount {
        let root: Node
        var triangles = 0, vertices = 0, draws = 0, shadows = 0, shadowTriangles = 0, direct = 0
        let bodies: Set<ObjectIdentifier>
        var versions = [SIMD4<Int>]()
        var fills = 0, filtered = false, surfaces = 0, casters = 0
        init(_ root: Node, _ cars: [Vehicle]) {
            self.root = root
            bodies = Set(cars.map { ObjectIdentifier($0.shell) })
        }

        func add(_ node: Node, _ indices: Int, _ shadow: Bool, _ fallback: Bool) {
            if fallback { direct += 1 }
            if bodies.contains(ObjectIdentifier(node)) {
                if shadow { casters += 1 } else { surfaces += 1 }
            }
            var part: Node? = node
            while let n = part, n !== root { part = n.parent }
            if part == nil { return }
            if shadow {
                shadows += 1
                shadowTriangles += indices / 3
            } else {
                draws += 1
                triangles += indices / 3
            }
        }
    }
    var carCount: CarCount?
    var lastMS = 0.0, parts: [(String, MTLCommandBuffer)] = []
    var prof = false, passMS: [String: [Double]] = [:]
    private var ctr: MTLCounterSampleBuffer?, names: [String] = []
    /// `line`: the picture is drawn just as in the game and every pass only notes when it began and ended, in milliseconds since the first began: shows what runs side by side and where the chip waits
    var line = false, times: [String: [(Double, Double)]] = [:]
    private func slot(_ n: String) -> (MTLCounterSampleBuffer, Int)? {
        if !prof && !line { return nil }
        if ctr == nil, let s = dev.counterSets?.first(where: { $0.name == MTLCommonCounterSet.timestamp.rawValue }) {
            let d = MTLCounterSampleBufferDescriptor()
            d.counterSet = s
            d.storageMode = .shared
            d.sampleCount = 128
            ctr = try? dev.makeCounterSampleBuffer(descriptor: d)
        }
        guard let c = ctr, names.count < 60 else { return nil }
        names.append(n)
        return (c, names.count * 2 - 2)
    }
    private func timed(_ p: MTLRenderPassDescriptor, _ n: String) {
        if let (c, i) = slot(n), let (_, k) = slot(n + " vertices") {
            let a = p.sampleBufferAttachments[0]!
            a.sampleBuffer = c
            a.startOfVertexSampleIndex = k
            a.endOfVertexSampleIndex = k + 1
            a.startOfFragmentSampleIndex = i
            a.endOfFragmentSampleIndex = i + 1
        }
    }
    private func compute(_ cb: MTLCommandBuffer, _ n: String, side: Bool = false) -> MTLComputeCommandEncoder {
        let p = MTLComputePassDescriptor()
        if side { p.dispatchType = .concurrent }
        if let (c, i) = slot(n) {
            let a = p.sampleBufferAttachments[0]!
            a.sampleBuffer = c
            a.startOfEncoderSampleIndex = i
            a.endOfEncoderSampleIndex = i + 1
        }
        let e = GPU.need(cb.makeComputeCommandEncoder(descriptor: p))
        e.label = n
        return e
    }
    private func readTimes() {
        guard prof || line, let c = ctr, !names.isEmpty, let d = try? c.resolveCounterRange(0..<(names.count * 2)) else { return }
        d.withUnsafeBytes { b in
            let q = b.bindMemory(to: MTLCounterResultTimestamp.self)
            if line {
                let
                    ok = names.indices.filter {
                        q[$0 * 2].timestamp > 0 && q[$0 * 2 + 1].timestamp >= q[$0 * 2].timestamp
                            && q[$0 * 2 + 1].timestamp != MTLCounterErrorValue
                    }, t0 = ok.map { q[$0 * 2].timestamp }.min() ?? 0
                for i in ok {
                    times[names[i], default: []].append((Double(q[i * 2].timestamp - t0) / 1e6, Double(q[i * 2 + 1].timestamp - t0) / 1e6))
                }
                return
            }
            for (i, n) in names.enumerated() {
                let a = q[i * 2].timestamp, e = q[i * 2 + 1].timestamp
                if e > a && e != MTLCounterErrorValue { passMS[n, default: []].append(Double(e - a) / 1e6) }
            }
        }
        names = []
    }
    /// the passes of a picture in the order in which they begin
    func plan() -> String {
        func mid(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        return times.map { ($0.key, mid($0.value.map(\.0)), mid($0.value.map(\.1))) }.sorted { $0.1 < $1.1 }.map {
            String(format: "%@ %.2f-%.2f", $0.0, $0.1, $0.2)
        }.joined(separator: ", ")
    }

    /// where the triangles of the last frame came from, only for tests
    private func census(_ n: String, _ ds: [Draw], _ eye: V3) {
        guard prof else { return }
        var by: [Int: Int] = [:], tot = 0
        for d in ds {
            var t = d.far?.count ?? (d.geo.opaque.count + d.geo.cut.count)
            t = t / 3 * d.n
            tot += t
            by[d.far != nil ? -1 : d.geo.gid, default: 0] += t
        }
        let top = by.sorted { $0.value > $1.value }.prefix(Fit.count ? 45 : 7).map { k, v -> String in
            var s = "chunks"
            if k >= 0 {
                for (i, m) in world.models.enumerated() {
                    if let l = m.lods.firstIndex(where: { $0.gid == k }) {
                        s = "m\(i).\(l)(\((m.lods[l].opaque.count + m.lods[l].cut.count) / 3))"
                    }
                }
            }
            return "\(s) \(v / 1000)k"
        }
        tris[n] = "\(tot / 1000)k: " + top.joined(separator: ", ")
        // what the squares are made of: triangles by material, and the squares with the most of them
        var thin = [String: (Int, Int, Int, Int)]()
        var made: [String: Int] = [:], squares: [ObjectIdentifier: (Int, Geo, V3)] = [:]
        for d in ds {
            guard let r = d.far else { continue }
            let o = all[d.w].shift, id = ObjectIdentifier(d.geo)
            squares[id] = ((squares[id]?.0 ?? 0) + r.count / 3, d.geo, d.geo.center + o)
            let v = d.geo.vb.contents() + d.geo.vo, ib = d.geo.ib.contents() + d.geo.io
            for i in stride(from: r.lowerBound, to: r.upperBound, by: 3 * 16) {
                let k =
                    d.geo.step == 2
                    ? Int(ib.load(fromByteOffset: i * 2, as: UInt16.self)) : Int(ib.load(fromByteOffset: i * 4, as: UInt32.self))
                let aux = (v + k * MemoryLayout<PV>.stride).assumingMemoryBound(to: PV.self).pointee.aux
                if simd_distance(d.geo.center + o, eye) - d.geo.radius > 400 {
                    // how thin the triangle is: its smallest height
                    func corner(_ n: Int) -> V3 {
                        let k =
                            d.geo.step == 2
                            ? Int(ib.load(fromByteOffset: n * 2, as: UInt16.self)) : Int(ib.load(fromByteOffset: n * 4, as: UInt32.self))
                        let f = (v + k * MemoryLayout<PV>.stride).assumingMemoryBound(to: Float.self)
                        return V3(f[0], f[1], f[2])
                    }
                    let a = corner(i), b = corner(i + 1), c = corner(i + 2),
                        l = max(simd_distance(a, b), simd_distance(b, c), simd_distance(c, a)),
                        h = l > 0 ? simd_length(simd_cross(b - a, c - a)) / l : 0, name = M(rawValue: Int(aux & 255)).map { "\($0)" } ?? "?"
                    var q = thin[name] ?? (0, 0, 0, 0)
                    if h < 0.1 { q.0 += 16 } else if h < 0.25 { q.1 += 16 } else if h < 0.5 { q.2 += 16 } else { q.3 += 16 }
                    thin[name] = q
                }
                made[M(rawValue: Int(aux & 255)).map { "\($0)" } ?? "?", default: 0] += 16
            }
        }
        if n == "main" {
            tris["main far, thinner than 0.1, 0.25, 0.5 m, more"] = thin.sorted {
                $0.value.0 + $0.value.1 + $0.value.2 + $0.value.3 > $1.value.0 + $1.value.1 + $1.value.2 + $1.value.3
            }.prefix(14).map { "\($0.key) \($0.value.0 / 1000) \($0.value.1 / 1000) \($0.value.2 / 1000) \($0.value.3 / 1000)" }.joined(
                separator: ", ")
        }
        tris[n + " squares"] =
            made.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key) \($0.value / 1000)k" }.joined(separator: ", ") + "; "
            + squares.values.sorted { $0.0 > $1.0 }.prefix(16).map {
                String(
                    format: "%dk of %dk%@ at %.0f m", $0.0 / 1000, ($0.1.opaque.count + $0.1.cut.count) / 3000,
                    $0.1.simple == nil ? "" : " (has a simple one)", simd_distance($0.2, eye) - $0.1.radius)
            }.joined(separator: ", ")
    }
    /// how fine the meshes are for their size in the picture: triangles by how many of them fall on one pixel of their outline, and the finest
    private func fineness(_ ds: [Draw], _ eye: V3) {
        guard prof else { return }
        let F = Float(H) / 2 / tan(31 * .pi / 180), ip = instB[ring].contents().bindMemory(to: SInst.self, capacity: instUsed)
        var bins = [Int](repeating: 0, count: 6), by: [Int: (Int, Int, Float, Float)] = [:]
        for d in ds where d.far == nil {
            let T = (d.geo.opaque.count + d.geo.cut.count) / 3
            for k in d.first..<d.first + d.n {
                let i = ip[k], c = V4(d.geo.center, 1), p = V3(simd_dot(i.r0, c), simd_dot(i.r1, c), simd_dot(i.r2, c)),
                    s = simd_length(V3(i.r0.x, i.r1.x, i.r2.x)), r = d.geo.radius * s, z = max(simd_distance(p, eye) - r * 0.5, 0.5),
                    px = r * F / z, q = Float(T) / (px * px * 2)
                bins[q < 0.05 ? 0 : (q < 0.15 ? 1 : (q < 0.4 ? 2 : (q < 1 ? 3 : (q < 3 ? 4 : 5))))] += T
                if q >= 0.4 {
                    var o = by[d.geo.gid] ?? (0, T, 1e9, 0)
                    o.0 += 1
                    o.2 = min(o.2, z)
                    o.3 = max(o.3, z)
                    by[d.geo.gid] = o
                }
            }
        }
        tris["fineness"] =
            "under 0.05, 0.15, 0.4, 1, 3, above: " + bins.map { "\($0 / 1000)k" }.joined(separator: " ") + "; finest: "
            + by.sorted { $0.value.0 * $0.value.1 > $1.value.0 * $1.value.1 }.prefix(24).map { k, v -> String in
                var s = "?"
                for (i, m) in world.models.enumerated() {
                    if let l = m.lods.firstIndex(where: { $0.gid == k }) {
                        s = "m\(i).\(l)/\(m.lods.count)\(m.lods[0].leafy ? " leaf" : "")"
                    }
                }
                return s + String(format: " %d x%d at %.0f-%.0f m", v.1, v.0, v.2, v.3)
            }.joined(separator: ", ")
    }
    var tris: [String: String] = [:], paneRays = (0, 0, 0)

    // MARK: one frame
    func render(
        _ sc: Scene, time: Float, dt: Float, hud: SKScene?, target: MTLTexture, drawable: CAMetalDrawable? = nil, wait: Bool = false
    ) {
        if over.form != Renderer.colours { resize(OW, OH, scale) }
        let lose = Drill.picture(), w0 = CACurrentMediaTime()
        guard var pass = place() else { return }
        waitMS = (CACurrentMediaTime() - w0) * 1000
        let q = GPU.queue, cam = sc.cam
        moveOrigin(cam.pos)
        ident.pointee = SInst.at(V3(0, 0, 0))
        instB[ring].contents().bindMemory(to: SInst.self, capacity: 1)[0] = ident.pointee
        if allGeos.isEmpty {
            for m in world.models {
                for l in m.lods {
                    reg(l)
                    for q in l.far { reg(q.1) }
                }
            }
        }
        // the camera has jumped: two pictures stay black until the light of the new place is known, then it comes up within a tenth of a second
        if sc.cut {
            reset = true
            sc.cut = false
            fresh = 0
        }
        fresh += 1
        let dawn = clampf(Float(fresh - 2) / 8, 0, 1)
        // camera
        zoom = min(1, tan(cam.fieldOfView * .pi / 360) / 0.6009)
        let eye = rel(cam.pos), f = simd_normalize(cam.look - cam.pos)
        var r = simd_normalize(simd_cross(f, V3(0, 1, 0))), u = simd_cross(r, f)
        if cam.roll != 0 {
            r = r * cos(cam.roll) - u * sin(cam.roll)
            u = simd_cross(r, f)
        }
        var view = simd_float4x4(rows: [V4(r, -simd_dot(r, eye)), V4(u, -simd_dot(u, eye)), V4(-f, simd_dot(f, eye)), V4(0, 0, 0, 1)])
        let asp = Float(OW) / Float(OH), fv = 1 / tan(cam.fieldOfView * .pi / 360 / max(1, 1)),
            P = simd_float4x4(columns: (V4(fv / asp, 0, 0, 0), V4(0, fv, 0, 0), V4(0, 0, 0, -1), V4(0, 0, 0.12, 0)))
        func halton(_ i: UInt32, _ b: UInt32) -> Float {
            var i = i, f: Float = 1, r: Float = 0
            while i > 0 {
                f /= Float(b)
                r += f * Float(i % b)
                i /= b
            }
            return r
        }
        let ph = frame % 32 + 1, jx = halton(ph, 2) - 0.5, jy = halton(ph, 3) - 0.5
        var PJ = P
        // shifts the picture by (jx, jy) pixels, y down
        PJ.columns.2.x = -jx * 2 / Float(W)
        PJ.columns.2.y = jy * 2 / Float(H)
        var U = FrameU()
        U.vpNJ = P * view
        U.vp = PJ * view
        U.view = view
        U.inv = simd_inverse(U.vp)
        if reset {
            prevVP = U.vpNJ
            prevCam = eye
        }
        U.prevNJ = prevVP
        let shop = world.shops.first { $0.containsLens(cam.pos) }
        U.cam = V4(eye, shop == nil ? 0 : 1)
        U.prevCam = V4(prevCam, 0)
        U.fwd = V4(f, 0)
        U.right = V4(r, !pieces.isEmpty && City.town?.garden != nil ? 1 : 0)
        U.up = V4(u, fv * Float(H) * 0.5)
        _ = view
        view = U.view
        // degrees since the last picture
        let turned = acos(clampf(simd_dot(f, prevFwd), -1, 1)) * 180 / .pi
        prevFwd = f
        // sun, exposure
        let S = sky
        S.weather(wet: wet, rain: rain)
        // the eye follows the light, but not all the way: shade stays shade and night stays night
        let avg = max(light, 1e-5), want = clampf(0.150 / avg * pow(clampf(avg / 0.5, 0.01, 4), 0.26) * (1 - 0.22 * S.night), 0.05, 5)
        if paper.hold && exposure > 0 {
            // as it was
        } else if fresh < 10 || !(exposure > 0) {
            exposure = settled ? want : exposure
        } else {
            exposure *= exp(clampf(log(want / exposure), -3, 3) * (1 - exp(-dt * (want < exposure ? 2.2 : 0.9))))
        }
        settled = frame > 1
        U.sun = V4(S.lightDir, 0)
        U.sunCol = V4(S.lightCol, S.cover)
        U.moon = V4(S.moon, 0)
        U.res = V4(Float(W), Float(H), 1 / Float(W), 1 / Float(H))
        U.out = V4(Float(OW), Float(OH), exp2(bias - 0.35), TownSky.slot)
        U.fog = V4(S.fog, S.haze, 0, 0)
        U.env = V4(S.night, wet, rain, time)
        U.expo = V4(exposure, S.lights, S.blend, reset ? 0 : clampf(time - lastTime, 0, 0.1))
        lastTime = time
        U.idx = SIMD4(frame, 0, reset || S.stale || S.fresh > 1 ? 1 : 0, UInt32(truncatingIfNeeded: Renderer.cfg))
        U.jitter = V4(jx, jy, 0, 0)
        U.air = V4(S.falloff, 0, S.lights > 0.02 ? 1 : 0, Renderer.truth ? 1 : 0)
        U.nook = .zero
        if let r = sc.room {
            let q = rel(v3(r.front, r.y))
            U.room = V4(q.x, q.z, r.out.x, r.out.y)
            U.nook = V4(r.half, r.deep, q.y, r.share)
            U.glow = r.light
        }
        if !pieces.isEmpty {
            let g = max(City.ground(V2(U.cam.x + org.x - away.x, U.cam.z + org.z - away.z)), 0)
            level = abs(g - level) > 25 ? g : level + clampf(g - level, -0.15, 0.15)
        }
        U.org = V4(org - away, pieces.isEmpty ? 0 : 1 + level)
        if !pieces.isEmpty {
            let eye = V2(U.cam.x + U.org.x, U.cam.z + U.org.z)
            U.out.w = TownSky.select(eye)
            U.fog.z = TownSky.share(eye, U.cam.y - level)
        }
        U.air.y = pieces.isEmpty ? 0 : clampf((S.hour - 5) * 2, 0, 1) * clampf((9.5 - S.hour) * 2, 0, 1) * (1 - wet)
        if !pieces.isEmpty { for i in 0..<4 { U.deep[i] = (Renderer.front[i] + Renderer.behind[i]) / 600 } }
        tInst.removeAll(keepingCapacity: true)
        beat = dt
        clock = time
        damp = U.env.y
        let bent = walk(sc.rootNode, eye)
        if let count = carCount {
            for d in dyn where count.bodies.contains(ObjectIdentifier(d.node)) {
                if d.node.parent === count.root { count.vertices += d.geo.vn }
                count.versions.append(SIMD4(d.geo.version, d.by.0.version, d.by.1.version, d.by.2.version))
            }
        }
        // shadow boxes
        let shadowWidth = Float(shadowMap.width)
        let L = S.lightDir, sx = simd_normalize(simd_cross(abs(L.y) > 0.98 ? V3(1, 0, 0) : V3(0, 1, 0), L)), sy = simd_cross(L, sx)
        var todo: [Int] = []
        let ff = simd_normalize(V3(f.x, 0, f.z) + V3(1e-5, 0, 0))
        if S.shadows != hadShadows {
            hadShadows = S.shadows
            shadowsNew = true
        }
        let newShadows = shadowsNew
        shadowsNew = false
        func forget(_ i: Int) {
            for n in kept[i] { n.kept &= ~(1 << i) }
            kept[i].removeAll(keepingCapacity: true)
        }
        if newShadows && !S.shadows {
            forget(1)
            forget(2)
        }
        let keep = Renderer.on(15), stays = keep && Renderer.on(26), beside = keep && Renderer.on(25) && Renderer.on(32)
        var again: [Int] = [], ahead: [Int] = []
        func boxView(_ c0: V3, _ R: Float, _ i: Int) -> simd_float4x4 {
            let tx = R * 2 / shadowWidth
            var c = V3(simd_dot(c0, sx), simd_dot(c0, sy), simd_dot(c0, L))
            c.x = (c.x / tx).rounded() * tx
            c.y = (c.y / tx).rounded() * tx
            return simd_float4x4(rows: [
                V4(sx / R, -c.x / R), V4(sy / R, -c.y / R), V4(-L / 600, (pieces.isEmpty ? 0.5 : Renderer.front[i] / 600) + c.z / 600),
                V4(0, 0, 0, 1)
            ])
        }  // clip z: 0 nearest the sun, 1 farthest
        for i in 0..<4 {
            let came = early[i]
            early[i] = nil
            if !S.shadows { continue }
            let come = came != nil && still[i].ok
            if come, let e = came {
                cascVP[i] = e.vp
                cascC[i] = e.c
            }
            // A stored shadow must go even on a picture that would have skipped this map.
            let changed = (i == 1 || i == 2) && kept[i].contains { !stays || $0.seen != Int(frame) || $0.rest < 30 },
                must = changed || reset || newShadows, k = still[i]
            let pause = i == 1 && frame % 2 != 0 || i == 2 && frame % 4 != 1 || i == 3 && frame % 8 != 3
            if !must && pause && !beside { continue }
            let R = Renderer.cascR[i], c0 = eye + ff * R * [0.62, 0.6, 0.45, 0][i], tx = R * 2 / shadowWidth
            // what does not move keeps its shadows until the sun has gone round by half a texel, the camera has left the middle, or the leaves have swung on
            if i > 0 && keep {
                let turn = 0.5 * tx / (15 / max(L.y, 0.1)),
                    old = max(
                        Float(Int(frame) - k.at) / [1, 8, 16, 120][i], simd_distance(k.c, c0) / [1, 1.5, 6.5, 20][i],
                        simd_distance(k.sun, L) / turn)
                // a new store is drawn beside the light of this picture, never two in the same one, and is used from the next one on
                if !must && k.ok && beside && old < 3 {
                    if old >= 1 && !(come && i == 3) && [false, frame % 2 == 1, frame % 4 == 0, frame % 4 == 2][i] {
                        ahead.append(i)
                        early[i] = (boxView(c0, R, i), c0)
                        still[i] = (true, Int(frame), c0, L)
                    }
                    if i < 3 ? !pause || come : come { again.append(i) }
                    continue
                }
                if !must && pause && k.ok {
                    if come { again.append(i) }
                    continue
                }
                if !must && k.ok && old < 1 {
                    if i < 3 { again.append(i) }
                    continue
                }
                still[i] = (true, Int(frame), c0, L)
            } else {
                still[i].ok = false
            }
            cascVP[i] = boxView(c0, R, i)
            cascC[i] = c0
            todo.append(i)
        }
        cascBasis = (sx, sy, L)
        let B = simd_float4x4(rows: [V4(0.5, 0, 0, 0.5), V4(0, -0.5, 0, 0.5), V4(0, 0, 1, 0), V4(0, 0, 0, 1)])
        U.shadow = (B * cascVP[0], B * cascVP[1], B * cascVP[2], B * cascVP[3])
        U.cascR = V4(Renderer.cascR[0], Renderer.cascR[1], Renderer.cascR[2], Renderer.cascR[3]) * 2 / shadowWidth
        // lights into the grid
        let small = !pieces.isEmpty && Renderer.on(37), side = small ? 96 : 48, gs: Float = small ? 5.5 : 11, half = Float(side / 2) * gs,
            go = V2((eye.x / gs).rounded() * gs - half, (eye.z / gs).rounded() * gs - half)
        U.grid = V4(go.x, go.y, gs, Float(side))
        let gp = gridB[ring].contents().bindMemory(to: UInt16.self, capacity: 96 * 96 * 32 + 96 * 16)
        memset(gp, 0, side * side * 64)
        memset(gp + 96 * 96 * 32, 0, 96 * 32)
        let faint = 0.004 / max(U.expo.x, 1e-3) * 0.999
        let lp = lightB[ring].contents().bindMemory(to: GLight.self, capacity: 1024)
        var ln = 0, roomLamps: [UInt16] = []
        let shape = Renderer.on(5)
        for var l in sc.lights where ln < 1000 {
            let local = l.ext.z < 0 && shop?.containsLens(V3(l.pos.x, l.pos.y, l.pos.z)) == true
            l.pos = V4(rel(V3(l.pos.x, l.pos.y, l.pos.z)), l.pos.w)
            let p = l.pos, R = p.w
            let x0 = Int(((p.x - R - go.x) / gs).rounded(.down)), x1 = Int(((p.x + R - go.x) / gs).rounded(.down)),
                y0 = Int(((p.z - R - go.y) / gs).rounded(.down)), y1 = Int(((p.z + R - go.y) / gs).rounded(.down))
            if x1 < 0 || y1 < 0 || x0 >= side || y0 >= side { continue }
            lp[ln] = l
            if local { roomLamps.append(UInt16(ln)) }
            let lu = l.col.x + l.col.y + l.col.z, top = max(l.col.x, l.col.y, l.col.z, 0.001)
            // a beam reaches only the squares inside its angle seen from above, a shop front only those before it
            // in a town also the two lamps of a car: past 66 degrees to the side less than a thousandth of their light is left
            let flat = hypotf(l.dir.x, l.dir.z), h = V2(l.dir.x, l.dir.z) / max(flat, 1e-4),
                cars = shape && !pieces.isEmpty && l.col.w == 1 && l.ext.z > 0
            let sa = cars ? 0.9135 : sqrtf(max(0, 1 - l.dir.w * l.dir.w)) / max(flat, 1e-4),
                beam = cars || shape && l.col.w == 1 && l.dir.w > 0 && sa < 0.99, ca = sqrtf(max(0, 1 - sa * sa)),
                front = shape && l.col.w > 2.5, hr = gs * 0.7072 + 0.05 + (cars ? l.ext.z : 0), back = -hr - R * 0.0175
            let R2 = R * R, sort = l.col.w > 2.5 ? 3 : (l.col.w > 1.5 ? 2 : (l.col.w > 0.5 ? 1 : 0)), px = p.x - go.x, py = p.z - go.y,
                key = gridKey
            for y in max(y0, 0)...min(y1, side - 1) {
                let ly = Float(y) * gs - py, dy = max(ly, -ly - gs, 0), dy2 = dy * dy, my = ly + 0.5 * gs
                if dy2 > R2 { continue }
                for x in max(x0, 0)...min(x1, side - 1) {
                    let lx = Float(x) * gs - px, dx = max(lx, -lx - gs, 0), d2 = dx * dx + dy2
                    if d2 > R2 { continue }
                    let ci = (y * side + x) * 32, c = gp + ci, mx = lx + 0.5 * gs
                    if beam || front {
                        let al = mx * h.x + my * h.y
                        if front ? al < back : abs(mx * h.y - my * h.x) * ca - al * sa > hr { continue }
                    }
                    var k = lu / (mx * mx + my * my + 12)
                    // the most that lightAtt can give in this square: the last light pass leaves out what is fainter than that anyway, so those lamps come after the others
                    if small {
                        let e = d2 / R2, w = (1 - e * e) * (1 - e * e), most: Float
                        switch sort {
                        case 3: most = w / (d2 + 2.2)
                        case 2: most = w * 2.858 / (d2 + 7)
                        case 1: most = w * 1.02 / (d2.squareRoot() + 11)
                        default: most = w / (d2 + 0.12)
                        }
                        if most * top <= faint { k = -1 / k }
                    }
                    // the strongest first: some passes read only the first few
                    var j = Int(c[0]) + 1
                    if j > 31 {
                        // Keep room lamps without changing the order used for haze and reflections.
                        j = 31
                        while j > 0 && roomLamps.contains(c[j]) { j -= 1 }
                        if j == 0 || !local && key[ci + j] >= k { continue }
                        while j < 31 && key[ci + j + 1] >= k {
                            key[ci + j] = key[ci + j + 1]
                            c[j] = c[j + 1]
                            j += 1
                        }
                    } else {
                        c[0] += 1
                    }
                    while j > 1 && key[ci + j - 1] < k {
                        key[ci + j] = key[ci + j - 1]
                        c[j] = c[j - 1]
                        j -= 1
                    }
                    key[ci + j] = k
                    c[j] = UInt16(ln)
                }
            }
            ln += 1
        }
        do {
            var a = 0, b = 0, n = 0
            for i in 0..<side * side {
                let c = gp + i * 32, k = Int(c[0])
                if k == 0 { continue }
                var m = k
                if small { while m > 0 && gridKey[i * 32 + m] < 0 { m -= 1 } }
                c[0] = UInt16(k | m << 8)
                a += k
                b += m
                n += 1
            }
            if prof {
                tris["lamps"] =
                    "\(ln) lamps, \(Float(a) / Float(max(n, 1))) in each of \(n) squares, \(Float(b) / Float(max(n, 1))) not too faint"
            }
        }
        U.idx.y = UInt32(ln)
        gridAt = U.grid
        lampN = ln
        // on wet ground every lamp out of doors draws a streak towards the camera: lamps sorted by direction, 96 sectors all round
        if wet > 0.01 && S.lights > 0.01 {
            let sec = gp + 96 * 96 * 32,
                by = (0..<ln).compactMap { i -> (Float, Int)? in
                    let l = lp[i]
                    let d = simd_distance(V2(l.pos.x, l.pos.z), V2(eye.x, eye.z))
                    return l.col.w > 2.5 || l.ext.y > 0.98 || l.ext.z < 0 || d > 170 ? nil : (d, i)
                }.sorted { $0.0 < $1.0 }
            for (_, i) in by {
                let l = lp[i], a = (atan2(l.pos.z - eye.z, l.pos.x - eye.x) / (2 * .pi) + 1) * 96, b = Int(a.rounded(.down))
                for k in (b - 3)...(b + 3) {
                    let c = sec + (k % 96) * 16
                    if c[0] < 15 {
                        c[0] += 1
                        c[Int(c[0])] = UInt16(i)
                    }
                }
            }
        }
        // what is where
        let pl = Renderer.planes(U.vpNJ)
        var outside = pl, street = true
        if let s = shop {
            let hole = opening(s, eye)
            if !hole.p.isEmpty {
                outside.p += hole.p
                let c = rel(v3(s.world(V2(0, -0.28)), s.room.y + s.ceiling / 2 - 0.05))
                let t = v3(s.room.t, 0) * (s.room.half + 0.08)
                for p in pl.p {
                    let width: Float = abs(simd_dot(p, V4(t, 0)))
                    let height: Float = abs(p.y) * (s.ceiling / 2 + 0.05)
                    if simd_dot(p, V4(c, 1)) < -width - height { street = false }
                }
            }
        }
        if !street || Renderer.everything { outside = pl }
        // Moving objects in the room can lie behind the eye's plane through the window.
        func visible(_ c: V3, _ r: Float) -> Bool {
            guard let s = shop else { return pl.hit(c, r) }
            let p = c - world.shift, a = s.local(V2(p.x, p.z))
            if abs(a.x) < s.room.half + r && a.y > -s.room.d - r && a.y < r + 0.25 {
                return pl.hit(c, r)
            }
            return street && outside.hit(c, r)
        }
        let mainDraws = collect(
            eye, { outside.hit($0, $1) }, 2600, main: true, casc: -1, shop: shop, street: street,
            box: { outside.hit($0, $1) })
        var shadowDraws: [(Int, [Draw])] = []
        let holes = Renderer.on(27) ? mainDraws.filter { $0.far != nil || !$0.geo.cut.isEmpty }.sorted { $0.near < $1.near } : mainDraws
        let hide = Renderer.on(33)
        func aim(_ k: Int, _ i: Int, _ at: V3) -> SunLine {
            let l = lines[k]
            l.aim(
                all, (sx, sy, L), at, Renderer.cascR[i], reach: pieces.isEmpty ? (hide ? SunLine.reach : 1e6) : Renderer.behind[i],
                wall: hide, open: shop?.host ?? -1)
            return l
        }
        let deep = Renderer.on(30) && S.shadows
        if deep { lines[7].aim(all, (sx, sy, L), eye, SunLine.ground, reach: SunLine.ground, wall: true, open: shop?.host ?? -1) }
        lines[7].shade(shadeB[ring], deep)
        for i in Set(todo + again.filter { $0 < 3 }) { _ = aim(i, i, cascC[i]) }
        for i in todo { shadowDraws.append((i, collect(eye, { [l = lines[i]] in l.casts($0, $1) }, 1200, main: false, casc: i))) }
        var aheadDraws: [(Int, [Draw])] = []
        for i in ahead {
            let l = aim(i + 3, i, early[i]!.c)
            aheadDraws.append((i, collect(eye, { l.casts($0, $1) }, 1200, main: false, casc: i)))
        }
        var cb = GPU.need(q.makeCommandBuffer())
        cb.label = "frame"
        // Use the compressed proxy at street distance. Resolve self hits individually for close views.
        let panels =
            bent
            && dyn.contains {
                $0.dented && (Renderer.truth || dentProbe == .filteredRays || simd_distance_squared($0.c, eye) < 64) && pl.hit($0.c, $0.r)
            }
        carCount?.filtered = panels
        if bent {
            var encoder: MTLComputeCommandEncoder?
            let instances = dynB[ring].contents().assumingMemoryBound(to: DInst.self)
            let strikes = dentB[ring].contents().assumingMemoryBound(to: V4.self)
            // Reserve the visible bodies first. Coarser shadow meshes can use any space left.
            for pass in 0...3 {
                for i in dyn.indices where dyn[i].dented {
                    let d = dyn[i]
                    guard let damage = d.node.damage, let source = d.dentSource else { continue }
                    let id = instances[d.idx].ids.w
                    let role = (id >> 1) & 3
                    if pass == 0 {
                        if !pl.hit(d.c, d.r) { continue }
                        if panels { instances[d.idx].ids.w |= 1 << 19 }
                    } else {
                        let i = pass - 1
                        if !d.shadow { continue }
                        let now = (todo.contains(i) || again.contains(i)) && lines[i].casts(d.c, d.r)
                        let next = stays && d.node.rest >= 30 && ahead.contains(i) && lines[i + 3].casts(d.c, d.r)
                        if !now && !next { continue }
                        if !todo.contains(i) && d.node.kept & (1 << i) != 0 && !next { continue }
                    }
                    let row = Int((id >> 3) & 65535)
                    // On a change the direct path also reconstructs the previous shape for motion vectors.
                    if strikes[row].y >= 0 || dentProbe == .direct { continue }
                    let mesh = pass == 0 ? source : d.at(pass - 1)
                    let offset = dentCache.find(mesh, damage, frame, role: role) { start, blocks in
                        carCount?.fills += 1
                        if encoder == nil {
                            encoder = compute(cb, "bend panels")
                            encoder!.setComputePipelineState(mats.compute("bakeDent"))
                        }
                        let e = encoder!
                        e.setBuffer(mesh.vb, offset: mesh.vo, index: 0)
                        e.setBuffer(dentB[ring], offset: row * 16, index: 1)
                        e.setBuffer(dentCache.buffer, offset: start, index: 2)
                        // Metal copies up to 4 KiB of constants per dispatch. No shared writes to an in-flight cache.
                        blocks.withUnsafeBytes { data in
                            for first in stride(from: 0, to: blocks.count, by: 512) {
                                let count = min(512, blocks.count - first)
                                var base = SIMD2(UInt32(first), role)
                                e.setBytes(data.baseAddress! + first * 8, length: count * 8, index: 3)
                                e.setBytes(&base, length: 8, index: 4)
                                e.dispatchThreads(
                                    MTLSize(width: count * 32, height: 1, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
                            }
                        }
                    }
                    dyn[i].baked[pass] = Int32(offset)
                }
            }
            encoder?.endEncoding()
        }
        let cb0 = cb
        /// in a timed picture a step that cannot carry its own clock gets a command buffer of its own
        func timedPart(_ x: MTLCommandBuffer) -> Bool {
            guard GPU.arrived(GPU.submit(x), by: .now() + 30, late: { [self, pass] in retire(pass) }) else {
                GPU.lose(pass.age)
                return false
            }
            if x.error != nil || Drill.lost(x) {
                finished(pass, nil)
                return false
            }
            pass.began = cb0.gpuStartTime
            return true
        }
        func alone(_ n: String, _ f: (MTLCommandBuffer) -> Void) -> Bool {
            if !prof || !wait {
                f(cb)
                return true
            }
            guard timedPart(cb) else { return false }
            let x = GPU.need(q.makeCommandBuffer())
            f(x)
            guard timedPart(x) else { return false }
            parts.append((n, x))
            cb = GPU.need(q.makeCommandBuffer())
            return true
        }
        // rain, sparks, smoke
        let pb = partB[ring].contents().bindMemory(to: V4.self, capacity: 4096 * 3)
        let ps = (sc.splinters.isEmpty ? sc.parts : sc.parts + sc.splinters).sorted {
            simd_distance_squared($0.p, cam.pos) > simd_distance_squared($1.p, cam.pos)
        }
        var pn = 0
        for p in ps.prefix(4000) {
            let k = p.age / p.life
            pb[pn * 3] = V4(rel(p.p), p.size * (1 + p.grow * k))
            let fade: Float = p.type == 0 ? min(1, k * 6) * (1 - k) : (p.type == 3 ? 1 - k * k : 1)
            pb[pn * 3 + 1] = V4(p.col, p.alpha * fade)
            pb[pn * 3 + 2] = V4(p.type == 2 ? p.v * 0.06 : V3(p.seed, p.drag, 0), Float(p.type) + min(k, 0.999))
            pn += 1
        }
        S.encode(cb, { compute(cb, $0) }, time: time, force: reset || S.stale, frame: Int(frame))
        let sh = S.sh
        U.dome = S.drift
        if prof {
            func c(_ n: String, _ v: (V3, Float) -> Bool, _ s: Int) {
                let l = dyn.filter { v($0.c, $0.r) && (s < 0 || $0.shadow) }, sum: Int = l.reduce(0) { $0 + $1.at(s).tris }
                var by: [Int: (Int, Bool)] = [:]
                for d in l { by[d.at(s).tris, default: (0, d.skin)].0 += 1 }
                let top: [(Int, (Int, Bool))] = by.map { ($0.key, $0.value) }.sorted {
                    (a: (Int, (Int, Bool)), b: (Int, (Int, Bool))) -> Bool in a.0 * a.1.0 > b.0 * b.1.0
                }
                var o = "\(l.count) draws, \(sum / 1000)k: "
                for t in top.prefix(12) { o += (t.1.1 ? "body " : "thing ") + "\(t.0) x\(t.1.0), " }
                tris["moving " + n] = o
            }
            c("main", { pl.hit($0, $1) }, -1)
            for i in Set(todo + again) where i < 3 { c("shadow \(i)", { [l = lines[i]] in l.casts($0, $1) }, i) }
        }
        if prof {
            fineness(mainDraws, eye)
            census("main", mainDraws, eye)
            for (i, d) in shadowDraws { census("shadow \(i)", d, eye) }
            for (i, d) in aheadDraws { census("shadow \(i) ahead", d, eye) }
        }
        // tracing scene
        pieceBlas.removeAll(keepingCapacity: true)
        let few: Float = pieces.isEmpty ? 0 : 0.012  // small things further off are nowhere to be seen in a reflection
        if traceOn {
            for (wi, w) in all.enumerated() {
                let e = eye - w.shift
                if let q = w.bound, simd_distance(q.0, e) - q.1 > LightPiece.reach { continue }
                var T = matrix_identity_float4x4
                T.columns.3 = V4(w.shift, 1)
                for list in [w.chunks, w.lit] {
                    for g in list {
                        if let b = g.blas, simd_distance(g.center, e) - g.radius < LightPiece.reach {
                            tInst.append((b, T, g, V4(1, 1, 1, 0), 0, 0, 0))
                            if wi > 0 { pieceBlas.append(b) }
                        }
                    }
                }
                for (cc, cr, list) in w.cells where simd_distance(cc, e) - cr < 130 {
                    for p in list {
                        if let g = w.models[p.model].trace, let b = g.blas, case let s = simd_distance(p.p, e), s < 130,
                            few <= 0 || s < 25 || p.r > s * few
                        {
                            let i = p.inst
                            tInst.append(
                                (b, T * simd_transpose(simd_float4x4(columns: (i.r0, i.r1, i.r2, V4(0, 0, 0, 1)))), g, i.tint, 0, 0, 0))
                        }
                    }
                }
            }
        }
        let blasList = pieceBlas.isEmpty ? self.blasList : self.blasList + pieceBlas
        if tInst.isEmpty,
            let g = world.chunks.first(where: { $0.blas != nil }) ?? world.models.lazy.compactMap(\.trace).first(where: { $0.blas != nil })
        {
            tInst.append((g.blas!, matrix_identity_float4x4, g, V4(1, 1, 1, 0), 0, 0, 0))
        }
        buildTLAS(cb)
        let used: [MTLResource] = mats.tex, arenas: [MTLResource] = pieces.isEmpty ? GPU.arenas : GPU.arenas + Pages.shared.buffers
        func bindRender(_ e: MTLRenderCommandEncoder) {
            withUnsafeBytes(of: &U) {
                e.setVertexBytes($0.baseAddress!, length: $0.count, index: 2)
                e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2)
            }
            e.setVertexBuffer(matB, offset: 0, index: 3)
            e.setVertexBuffer(dentB[ring], offset: 0, index: 13)
            e.setFragmentBuffer(dentB[ring], offset: 0, index: 13)
            e.setFragmentBuffer(matB, offset: 0, index: 3)
            e.setFragmentBuffer(texB, offset: 0, index: 6)
            e.setVertexBuffer(boneB[ring], offset: 0, index: 5)
            e.setFragmentBuffer(GPerson.buffer, offset: 0, index: 9)
            e.setVertexBuffer(GPerson.buffer, offset: 0, index: 9)
            e.setVertexTexture(Folds.heights, index: 0) /* clothes that fold as a joint bends */
            e.useResources(used, usage: .read, stages: .fragment)
            e.setFrontFacing(.counterClockwise)
        }
        /// `part`: 0 solid, 1 solid and fading in or out, 2 with holes, nil all in turn. Solid things first and without fading, so that the chip can leave out what they hide
        let slim = Renderer.on(8)
        /// the groups of a fine mesh that can be seen, as runs of indices: not those that wholly look away or lie beside the picture
        let apart = Renderer.on(20)
        func runs(_ g: Geo, _ m: simd_float4x4, _ damage: Damage?, _ origin: V3 = .zero, _ draw: (Range<Int>) -> Void) {
            if simd_determinant(m) <= 0 {
                draw(g.opaque)
                return
            }
            let q = m.inverse * V4(eye, 1), E = V3(q.x, q.y, q.z), t = m.transpose
            var side = [V4]()
            for p in pl.p {
                let k = t * p
                side.append(k / simd_length(V3(k.x, k.y, k.z)))
            }
            var run = 0..<0
            for c in g.groups {
                let bent =
                    damage.map { d in
                        d.space.kind == .scooter
                            || d.dents.contains {
                                ($0.inward.z < -0.70 && $0.at.z > d.space.tyre.z && $0.depth > 0.030 * $0.inward.z * $0.inward.z
                                    && c.c.z + origin.z + c.rad > d.space.tyre.z - 0.96 && c.c.y - c.rad < 1.24)
                                    || simd_distance_squared($0.at, c.c + origin) < ($0.radius + c.rad) * ($0.radius + c.rad)
                            }
                    } ?? false
                if !bent && c.away(E) { continue }
                let p = V4(c.c, 1), w = -c.rad * 1.02 - (bent ? 0.31 : 0.01)
                if simd_dot(side[0], p) < w || simd_dot(side[1], p) < w || simd_dot(side[2], p) < w || simd_dot(side[3], p) < w { continue }
                if c.r.lowerBound == run.upperBound {
                    run = run.lowerBound..<c.r.upperBound
                } else {
                    if !run.isEmpty { draw(run) }
                    run = c.r
                }
            }
            if !run.isEmpty { draw(run) }
        }
        // where on the picture people near enough for the lamp shadows stand: from and to, -1...1
        var goods = 0, hair = 0, lampFaces = SIMD4<Float>(9, 9, -9, -9)
        func drawStatic(_ e: MTLRenderCommandEncoder, _ ds: [Draw], _ pre: String, _ part: Int? = nil) {
            for pass in 0..<2 where part == nil || (part == 2) == (pass == 1) {
                let cut = pass == 1
                e.setCullMode(cut ? .none : .back)
                var cur = -1
                e.setVertexBuffer(instB[ring], offset: 0, index: 1)
                for d in cut && pre == "g" ? holes : ds {
                    let g = d.geo
                    let r: Range<Int>
                    if part == 0 && d.fade || part == 1 && !d.fade { continue }
                    if let f = d.far {
                        if (d.packed < 0 && f == g.cut) != cut { continue }
                        r = f
                    } else {
                        r = cut ? g.cut : g.opaque
                    }
                    if r.isEmpty { continue }
                    let k = (cut && g.leafy ? 1 : 0) + (d.fade ? 2 : 0)
                    if k != cur {
                        cur = k
                        e.setRenderPipelineState(
                            gb[
                                k & 1 == 1
                                    ? (pre == "g" ? "gLeaf\(d.fade)" : "sLeaf")
                                    : (pre == "g"
                                        ? (slim ? "t" : "") + "gStatic\(cut)\(d.fade)" : (slim && !cut ? "t" : "") + "sStatic\(cut)")]!)
                    }
                    e.setVertexBuffer(g.vb, offset: g.vo, index: 0)
                    if apart && pre == "g" && !cut && d.far == nil && !g.groups.isEmpty && d.n <= 6
                        && (shop != nil || g.opaque.count >= Geo.groupFrom * 3)
                    {
                        let ip = instB[ring].contents().bindMemory(to: SInst.self, capacity: 1)
                        for k in d.first..<d.first + d.n {
                            let i = ip[k]
                            runs(g, simd_transpose(simd_float4x4(columns: (i.r0, i.r1, i.r2, V4(0, 0, 0, 1)))), nil) {
                                e.drawIndexedPrimitives(
                                    type: .triangle, indexCount: $0.count, indexType: g.kind, indexBuffer: g.ib,
                                    indexBufferOffset: g.io + $0.lowerBound * g.step, instanceCount: 1, baseVertex: 0, baseInstance: k)
                            }
                        }
                        continue
                    }
                    e.drawIndexedPrimitives(
                        type: .triangle, indexCount: r.count, indexType: g.kind, indexBuffer: d.packed < 0 ? g.ib : gardenIndices[ring]!,
                        indexBufferOffset: d.packed < 0 ? g.io + r.lowerBound * g.step : d.packed,
                        instanceCount: d.n, baseVertex: 0, baseInstance: d.first)
                }
            }
            if pre == "g" && part != 2 {
                var cur = ""
                e.setCullMode(.back)
                func pipe(_ fade: Bool) {
                    let k = (slim ? "t" : "") + "gStand\(fade)"
                    if k != cur {
                        cur = k
                        e.setRenderPipelineState(gb[k]!)
                    }
                }
                for d in ds where d.far == nil && !d.geo.stock.isEmpty && (part == nil || (part == 1) == d.fade) {
                    for q in 0..<d.n {
                        // goods in the shops; far: 0 close by, 1 further away, between them one version is woven into the other
                        let at = instB[ring].contents().advanced(by: (d.first + q) * 64).loadUnaligned(as: SInst.self),
                            to = V3(eye.x - at.r0.w, 0, eye.z - at.r2.w), side = abs(to.x * at.r0.x + to.z * at.r2.x) - d.geo.stock[0].half,
                            out = to.x * at.r0.z + to.z * at.r2.z, far = clampf((hypot(max(side, 0), out) - 2.5) / 1.0, 0, 1)
                        let stockView = shop != nil && out < 0 && side < 0 ? StockView(at, eye, pl, d.geo.counters) : nil
                        for show in [UInt8(0), 1, 2] {
                            let part: Float = show == 0 ? 1 : (show == 1 ? 1 - far : far)
                            if part <= 0 { continue }
                            let weave = part < 1 && !d.fade
                            pipe(d.fade || weave)
                            if weave {
                                var s = at
                                s.tint.w =
                                    s.tint.w.truncatingRemainder(dividingBy: 2) + 2 * ((show == 1 ? 2 - far : 1 - far) * 64).rounded(.down)
                                e.setVertexBytes(&s, length: 64, index: 1)
                            } else {
                                e.setVertexBuffer(instB[ring], offset: (d.first + q) * 64, index: 1)
                            }
                            for c in d.geo.stock where c.show == show {
                                let n = c.seen(out, side)
                                if n == 0 { continue }
                                func draw(_ first: Int, _ end: Int) {
                                    if prof { goods += c.geo.opaque.count / 3 * (end - first) }
                                    survey?.goods += end - first
                                    e.setVertexBuffer(c.geo.vb, offset: c.geo.vo, index: 0)
                                    e.setVertexBuffer(c.notes.0, offset: c.notes.1, index: 6)
                                    e.setVertexBuffer(c.light.0, offset: c.light.1, index: 7)
                                    e.drawIndexedPrimitives(
                                        type: .triangle, indexCount: c.geo.opaque.count, indexType: c.geo.kind, indexBuffer: c.geo.ib,
                                        indexBufferOffset: c.geo.io, instanceCount: end - first, baseVertex: 0, baseInstance: first)
                                }
                                guard let view = stockView else {
                                    draw(0, n)
                                    continue
                                }
                                let notes = (c.notes.0.contents() + c.notes.1).assumingMemoryBound(to: GStand.self)
                                var first = 0
                                for j in 0..<n where !view.sees(notes[j], c.geo) {
                                    if j > first { draw(first, j) }
                                    survey?.skipped += 1
                                    first = j + 1
                                }
                                if first < n { draw(first, n) }
                            }
                        }
                    }
                }
            }
        }
        func drawDyn(
            _ e: MTLRenderCommandEncoder, _ vis: (V3, Float) -> Bool, _ pre: String, _ casc: Int = -1, _ part: Int? = nil,
            _ only: (DynDraw) -> Bool = { !$0.node.shadowOnly }
        ) {
            for pass in 0..<(pre == "g" ? 3 : 2) {
                let skin = pass == 1, fade = pass == 2
                if part == 0 && fade || part == 1 && !fade { continue }
                for cut in [false, true] where part == nil || (part == 2) == cut {
                    e.setCullMode(cut ? .none : .back)
                    let n =
                        pre == "g"
                        ? (slim && !skin ? "t" : "") + "g\(skin ? "Skin" : "Dyn")\(cut)\(fade)"
                        : (slim && !cut ? "t" : "") + "s\(skin ? "Skin" : "Dyn")\(cut)"
                    var active = -1
                    for d in dyn where d.skin == skin && (pre == "g" ? d.part == fade : d.shadow) {
                        let g = d.at(casc), r = cut ? g.cut : g.opaque
                        if r.isEmpty || !vis(d.c, d.r) || !only(d) { continue }
                        if skin && pre == "g" && U.env.x > 0.05 && simd_distance_squared(d.c, eye) < (8 + d.r) * (8 + d.r) {
                            lampFaces = Renderer.around(d.c, d.r + 0.15, U.vpNJ, lampFaces)
                        }
                        let mode = !d.dented ? 0 : d.baked[min(casc + 1, 3)] >= 0 ? 2 : 1
                        if active != mode {
                            active = mode
                            let key = mode == 0 ? n : n.replacingOccurrences(of: "Dyn", with: mode == 2 ? "Baked" : "Dent")
                            e.setRenderPipelineState(gb[key]!)
                        }
                        if mode == 2 { e.setVertexBuffer(dentCache.buffer, offset: Int(d.baked[min(casc + 1, 3)]), index: 14) }
                        e.setVertexBuffer(g.vb, offset: g.vo, index: 0)
                        e.setVertexBuffer(dynB[ring], offset: d.idx * 128, index: 1)
                        if skin, let s = g.skin { e.setVertexBuffer(s.0, offset: s.1, index: 4) }
                        if apart && pre == "g" && !cut && !skin && !g.groups.isEmpty {
                            let i = dynB[ring].contents().bindMemory(to: DInst.self, capacity: 4096)[d.idx]
                            let damage = d.dented ? d.node.damage : nil
                            let origin = i.ids.w & 6 == 2 ? damage?.car?.swing?.cut.hinge ?? .zero : .zero
                            runs(
                                g, simd_transpose(simd_float4x4(columns: (i.r0, i.r1, i.r2, V4(0, 0, 0, 1)))),
                                damage, origin
                            ) {
                                carCount?.add(d.node, $0.count, false, mode == 1)
                                e.drawIndexedPrimitives(
                                    type: .triangle, indexCount: $0.count, indexType: g.kind, indexBuffer: g.ib,
                                    indexBufferOffset: g.io + $0.lowerBound * g.step)
                            }
                            continue
                        }
                        carCount?.add(d.node, r.count, casc >= 0, mode == 1)
                        e.drawIndexedPrimitives(
                            type: .triangle, indexCount: r.count, indexType: g.kind, indexBuffer: g.ib,
                            indexBufferOffset: g.io + r.lowerBound * g.step)
                    }
                }
            }
            if part == nil || part == 2 {
                // first the skin over the hair, then the strips; a shadow needs only the skin
                for mane in [true, false] {
                    var set = false
                    for d in dyn where d.hair != nil && (pre == "g" ? d.near < 90 : d.shadow && d.near < 24) {
                        let h = d.hair!
                        if mane == h.manes.isEmpty && (mane || pre == "s") || !vis(d.c, d.r) || !only(d) { continue }
                        if !set {
                            set = true
                            e.setCullMode(mane && pre == "g" ? .back : .none)
                            e.setRenderPipelineState(gb[pre + (mane ? "Mane" : "Hair")]!)
                        }
                        e.setVertexBuffer(dynB[ring], offset: d.idx * 128, index: 1)
                        if mane {
                            h.cover(e, d.near, shell: d.shell, shade: pre == "s", sway: d.sway)
                            if prof { hair += h.mane(d.near)!.count / 3 }
                        } else if pre == "g" {
                            h.draw(e, d.near, shell: d.shell, sway: d.sway)
                            if prof { hair += h.tris(d.near) }
                        } else {
                            h.draw(e, max(d.near, 5), 0.6, 1.25, shell: d.shell)
                        }
                    }
                }
            }
        }
        // shadows
        let copied = Renderer.on(25)
        func shadowPass(
            _ i: Int, _ to: MTLTexture, _ slice: Int, _ n: String, clear: Bool, view: simd_float4x4? = nil,
            _ f: (MTLRenderCommandEncoder) -> Void
        ) {
            let p = MTLRenderPassDescriptor()
            p.depthAttachment.texture = to
            p.depthAttachment.slice = slice
            p.depthAttachment.loadAction = clear ? .clear : (copied ? .load : .dontCare)
            p.depthAttachment.clearDepth = 1
            p.depthAttachment.storeAction = .store
            timed(p, n)
            let e = GPU.need(cb.makeRenderCommandEncoder(descriptor: p))
            e.label = n
            bindRender(e)
            e.setDepthStencilState(ds["s"])
            e.setDepthClipMode(.clamp)
            if !clear && !copied {
                e.setCullMode(.none)
                e.setRenderPipelineState(gb["sAgain"]!)
                e.setFragmentTexture(stillMap, index: 0)
                var k = UInt32(i - 1)
                e.setFragmentBytes(&k, length: 4, index: 0)
                e.setDepthStencilState(ds["all"])
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                e.setDepthStencilState(ds["s"])
            }
            e.setDepthBias(1, slopeScale: 1.6, clamp: 0.004)
            var m = view ?? cascVP[i]
            e.setVertexBytes(&m, length: 64, index: 8)
            f(e)
            e.endEncoding()
        }
        func moving(_ i: Int, _ e: MTLRenderCommandEncoder, _ l: SunLine? = nil, _ only: (DynDraw) -> Bool = { _ in true }) {
            let l = l ?? lines[i]
            drawDyn(e, { l.casts($0, $1) }, "s", i, nil, only)
        }
        /// what stands still at the moment goes into the store of map `i` and is remembered there
        func resting(_ i: Int, _ e: MTLRenderCommandEncoder, _ l: SunLine? = nil) {
            moving(i, e, l) { d in
                if d.node.rest < 30 { return false }
                if d.node.kept & (1 << i) == 0 {
                    d.node.kept |= 1 << i
                    kept[i].append(d.node)
                }
                return true
            }
        }
        for (i, ds2) in shadowDraws {
            let apart = keep && (i == 1 || i == 2 || i == 3 && beside)
            if i == 1 || i == 2 { forget(i) }
            shadowPass(i, apart ? stillMap : shadowMap, apart ? i - 1 : i, "shadow \(i)", clear: true) {
                drawStatic($0, ds2, "s")
                if apart && stays && i < 3 { resting(i, $0) } else if !apart && i < 3 { moving(i, $0) }
            }
            if apart { again.append(i) }
        }
        if copied && !again.isEmpty {
            let b = GPU.need(cb.makeBlitCommandEncoder())
            b.label = "shadow stores"
            for i in again {
                b.copy(
                    from: stillMap, sourceSlice: i - 1, sourceLevel: 0, to: shadowMap, destinationSlice: i, destinationLevel: 0,
                    sliceCount: 1, levelCount: 1)
            }
            b.endEncoding()
        }
        for i in again where i < 3 {
            shadowPass(i, shadowMap, i, "shadow \(i) again", clear: false) { moving(i, $0) { $0.node.kept & (1 << i) == 0 } }
        }
        /// all panes and glows in the same order, once to ask for rays and once to be drawn
        func glass(_ e: MTLRenderCommandEncoder, _ p: [MTLRenderPipelineState]) {
            e.setRenderPipelineState(p[0])
            e.setVertexBuffer(instB[ring], offset: 0, index: 1)
            for d in mainDraws where d.far == nil && !d.geo.blend.isEmpty {
                e.setVertexBuffer(d.geo.vb, offset: d.geo.vo, index: 0)
                e.drawIndexedPrimitives(
                    type: .triangle, indexCount: d.geo.blend.count, indexType: d.geo.kind, indexBuffer: d.geo.ib,
                    indexBufferOffset: d.geo.io + d.geo.blend.lowerBound * d.geo.step, instanceCount: d.n, baseVertex: 0,
                    baseInstance: d.first)
            }
            var active = 1
            e.setRenderPipelineState(p[1])
            for d in panes {
                let mode = !d.dented ? 1 : d.baked.x >= 0 ? 3 : 2
                if active != mode {
                    active = mode
                    e.setRenderPipelineState(p[mode])
                }
                carCount?.add(d.node, d.geo.blend.count, false, mode == 2)
                if mode == 3 { e.setVertexBuffer(dentCache.buffer, offset: Int(d.baked.x), index: 14) }
                e.setVertexBuffer(d.geo.vb, offset: d.geo.vo, index: 0)
                e.setVertexBuffer(dynB[ring], offset: d.idx * 128, index: 1)
                e.drawIndexedPrimitives(
                    type: .triangle, indexCount: d.geo.blend.count, indexType: d.geo.kind, indexBuffer: d.geo.ib,
                    indexBufferOffset: d.geo.io + d.geo.blend.lowerBound * d.geo.step)
            }
        }
        let panes = dyn.filter { !$0.bare && !$0.geo.blend.isEmpty && !$0.node.shadowOnly && visible($0.c, $0.r) }.sorted {
            simd_distance_squared($0.c, eye) > simd_distance_squared($1.c, eye)
        }
        // surfaces
        do {
            let p = MTLRenderPassDescriptor()
            for (i, n) in ["alb", "nrm", "mot", "emi", "misc"].enumerated() {
                p.colorAttachments[i].texture = t[n]
                p.colorAttachments[i].loadAction = .dontCare
                p.colorAttachments[i].storeAction = .store
            }
            p.depthAttachment.texture = t["dep"]
            p.depthAttachment.loadAction = .clear
            p.depthAttachment.clearDepth = 0
            p.depthAttachment.storeAction = .store
            p.colorAttachments[5].texture = t["panes"]
            p.colorAttachments[5].loadAction = .clear
            p.colorAttachments[5].storeAction = .dontCare
            do {
                let c = paneB[ring].contents().bindMemory(to: SIMD4<UInt32>.self, capacity: 5)
                c[0] = SIMD4(0, 0, 0, 0)
                c[1] = SIMD4(0, 0, 1, 1)
                c[2] = c[1]
                c[3] = c[1]
                c[4] = c[1]
            }
            timed(p, "surfaces")
            let e = GPU.need(cb.makeRenderCommandEncoder(descriptor: p))
            e.label = "surfaces"
            bindRender(e)
            e.setFragmentBuffer(sh, offset: 0, index: 7)
            e.setDepthStencilState(ds["g"])
            if Renderer.on(10) {
                drawStatic(e, mainDraws, "g", 0)
                drawDyn(e, visible, "g", -1, 0)
                drawStatic(e, mainDraws, "g", 1)
                drawDyn(e, visible, "g", -1, 1)
                drawDyn(e, visible, "g", -1, 2)
                drawStatic(e, mainDraws, "g", 2)
            } else {
                drawDyn(e, visible, "g")
                drawStatic(e, mainDraws, "g")
            }
            if soles > 0 && Renderer.on(40) {
                e.setRenderPipelineState(gb["print"]!)
                e.setDepthStencilState(ds["f"])
                e.setCullMode(.none)
                e.setVertexBuffer(soleB[ring], offset: 0, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: soles)
            }
            e.setDepthStencilState(ds["sky"])
            e.setRenderPipelineState(gb["sky"]!)
            e.setCullMode(.none)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.setFragmentBuffer(paneB[ring], offset: 0, index: 10)
            e.setFragmentBuffer(ask, offset: 0, index: 11)
            e.setFragmentBuffer(asked, offset: 0, index: 12)
            e.setDepthStencilState(ds["f"])
            glass(e, askP)
            e.endEncoding()
        }
        if prof { tris["goods and hair"] = "\(goods) shop triangles, \(hair) hair triangles including shadows" }
        // stores for the coming pictures: their corners are placed while the light of this one is worked out, which hardly holds it up
        for (i, ds2) in aheadDraws {
            if i < 3 { forget(i) }
            shadowPass(i, stillMap, i - 1, "shadow \(i) ahead", clear: true, view: early[i]!.vp) {
                drawStatic($0, ds2, "s")
                if stays && i < 3 { resting(i, $0, lines[i + 3]) }
            }
        }
        // light
        let a = Int(frame & 1), b = 1 - a, w2 = W / 2, h2 = H / 2
        func comp(
            _ n: String, _ w: Int, _ h: Int, _ tx: [MTLTexture], _ f: ((MTLComputeCommandEncoder) -> Void)? = nil,
            _ e0: MTLComputeCommandEncoder, many: MTLBuffer? = nil, at: Int = 4
        ) {
            let e = prof ? compute(cb, n) : e0
            if prof {
                e.useResources(used, usage: .read)
                e.useResources(arenas, usage: .read)
                if !blasList.isEmpty { e.useResources(blasList, usage: .read) }
            }
            defer { if prof { e.endEncoding() } }
            e.setComputePipelineState(mats.compute(n))
            e.setTextures(tx, range: 0..<tx.count)
            withUnsafeBytes(of: &U) { e.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            f?(e)
            if let m = many {
                e.dispatchThreadgroups(
                    indirectBuffer: m, indirectBufferOffset: at, threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
                return
            }
            let side = n.hasPrefix("group") ? 16 : 8
            e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: side, height: side, depth: 1))
        }
        func T(_ n: String) -> MTLTexture { t[n]! }
        // passes that do not wait for each other run side by side; `bar` waits for all before it
        do {
            let side = Renderer.on(19) && !prof, e = side ? compute(cb, "light", side: true) : GPU.need(cb.makeComputeCommandEncoder())
            func bar() { if side { e.memoryBarrier(scope: [.textures, .buffers]) } }
            e.label = "light"
            if prof {
                e.endEncoding()
            } else {
                e.useResources(used, usage: .read)
                e.useResources(arenas, usage: .read)
                if !blasList.isEmpty { e.useResources(blasList, usage: .read) }
            }
            if resized {
                for n in ["hz", "hn", "gh", "rh", "lh", "vol"] {
                    if let o = before["\(n)\(b)"] {
                        let x = T("\(n)\(b)")
                        comp("carryKernel", x.width, x.height, [o, x], nil, e)
                    }
                }
                bar()
            }
            let lamps = S.lights > 0.02, quick = Renderer.on(3)
            let turns = quick && Renderer.on(28) && !Renderer.truth
            if turns {
                comp(
                    panels ? "panelGuide" : "rayGuide", w2, h2,
                    [
                        T("dep"), T("nrm"), T("misc"), T("hz\(a)"), T("hn\(a)"), T("gd"), T("mot"), T("hz\(b)"), T("gh\(b)"), T("rh\(b)"),
                        T("gi"), T("ls"), T("rc")
                    ],
                    {
                        $0.setBuffer(self.paneB[self.ring], offset: 0, index: 8)
                        $0.setBuffer(self.rays, offset: 0, index: 9)
                        $0.setBuffer(self.rays, offset: w2 * h2 * 4, index: 10)
                    }, e)
            } else if quick {
                comp("halfGuide", w2, h2, [T("dep"), T("nrm"), T("misc"), T("hz\(a)"), T("hn\(a)"), T("gd")], nil, e)
            } else {
                comp("halfKernel", w2, h2, [T("dep"), T("nrm"), T("misc"), T("hz\(a)"), T("hn\(a)")], nil, e)
            }
            comp("paneCount", 1, 1, [], { $0.setBuffer(self.paneB[self.ring], offset: 0, index: 8) }, e)
            comp(
                "volKernel", W / 4, H / 4, [T("dep"), shadowMap, T("vol\(b)"), T("vol\(a)"), T("mot")],
                {
                    $0.setBuffer(self.lightB[self.ring], offset: 0, index: 1)
                    $0.setBuffer(self.gridB[self.ring], offset: 0, index: 2)
                    $0.setBuffer(sh, offset: 0, index: 3)
                }, e)
            bar()
            func scn(_ e: MTLComputeCommandEncoder) {
                e.setBuffer(matB, offset: 0, index: 1)
                e.setBuffer(texB, offset: 0, index: 2)
                e.setBuffer(sh, offset: 0, index: 3)
                e.setBuffer(lightB[ring], offset: 0, index: 4)
                e.setBuffer(gridB[ring], offset: 0, index: 5)
                e.setBuffer(recB[ring], offset: 0, index: 6)
                e.setAccelerationStructure(tlas[ring], bufferIndex: 7)
            }
            func listed(_ e: MTLComputeCommandEncoder) {
                scn(e)
                e.setBuffer(paneB[ring], offset: 0, index: 8)
                e.setBuffer(rays, offset: 0, index: 9)
                e.setBuffer(rays, offset: w2 * h2 * 4, index: 10)
            }
            let near = Town.wanted && quick && !Renderer.truth && S.night < 0.7
            // At street distance the screen-space filter already sees the bent silhouette.
            if near && panels && dyn.contains(where: { $0.dented && simd_distance_squared($0.c, eye) < 64 && pl.hit($0.c, $0.r) }) {
                comp(
                    "nookPanel", w2, h2, [T("gd"), T("nl"), T("hn\(a)"), T("misc"), T("nrm")],
                    { $0.setBuffer(self.dentB[self.ring], offset: 0, index: 13) }, e)
            } else if near {
                comp("nookKernel", w2, h2, [T("gd"), T("nl")], nil, e)
            }
            var bounce: [MTLTexture] = [T("hz\(a)"), T("hn\(a)"), T("gi"), shadowMap, S.A, S.B, T("ls")]
            if panels { bounce += [T("misc"), T("nrm")] }
            if turns {
                comp("giList", 1, 1, bounce, listed, e, many: paneB[ring], at: 20)
                if panels { comp("giPanelList", 1, 1, bounce, listed, e, many: paneB[ring], at: 52) }
            } else {
                comp(panels ? "giPanel" : "giKernel", w2, h2, bounce, scn, e)
            }
            comp(
                panels ? "panePanel" : "paneKernel", 1, 1, [T("hz\(a)"), T("hz\(a)"), T("hz\(a)"), shadowMap, S.A, S.B],
                {
                    scn($0)
                    $0.setBuffer(self.paneB[self.ring], offset: 0, index: 8)
                    $0.setBuffer(self.ask, offset: 0, index: 9)
                }, e, many: paneB[ring])
            let reflections: [MTLTexture] = [
                T("hz\(a)"), T("hn\(a)"), T("rc"), shadowMap, S.A, S.B, T("dep"), T("nrm"), T("misc"), T("mirror")
            ]
            if turns {
                comp("mirrorList", 1, 1, reflections, listed, e, many: paneB[ring], at: 36)
                if panels { comp("mirrorPanelList", 1, 1, reflections, listed, e, many: paneB[ring], at: 68) }
            } else {
                comp(panels ? "mirrorPanel" : "reflKernel", w2, h2, reflections, scn, e)
            }
            bar()
            comp(
                quick ? "groupRefl" : "reflTemporal", w2, h2,
                [T("rc"), T("rh\(b)"), T("hz\(a)"), T("hn\(a)"), T("hz\(b)"), T("hn\(b)"), T("mot"), T("rh\(a)")]
                    + (quick ? [T("gd")] : []), nil, e)
            comp(
                turns ? "giTemporal2" : "giTemporal", w2, h2,
                [
                    T("gi"), T("gh\(b)"), T("hz\(a)"), T(turns ? "gd" : "hn\(a)"), T("hz\(b)"), T("hn\(b)"), T("mot"),
                    T(Renderer.truth ? "gh\(a)" : "ga"), T("ls"), T("lh\(b)"), T("lh\(a)")
                ], nil, e)
            bar()
            if lamps && (!quick || Renderer.truth) {
                comp("lampSoft", w2, h2, [T("lh\(a)"), T("hz\(a)"), T("hn\(a)"), T("lf")], nil, e)
                bar()
            }
            if near { comp("nookSoft", w2, h2, [T("nl"), T("gd"), T("nk")], nil, e) }
            // Even the reference needs the last pass to replace history length with lamp visibility.
            var src = Renderer.truth ? "gh\(a)" : "ga"
            for (k, s) in [(0, Int32(1)), (1, 2), (2, 4), (3, 8)] where !Renderer.truth || k == 3 {
                let dst = k == 0 ? "gh\(a)" : (k % 2 == 1 ? "gb" : "ga")
                var au: (Int32, Float, Int32, Int32) = (
                    s, Renderer.truth ? 1e-7 : [2.2, 1.3, 0.9, 0.7][k], k == 3 ? (lamps ? 2 : 1) : 0, 0
                )
                if quick && !Renderer.truth {
                    comp(
                        (lamps ? ["groupA", "groupBn", "groupCn", "atrousC"] : ["groupA", "groupBd", "groupCd", "atrousD"])[k], w2, h2,
                        [T(src), T("gd"), T(dst), T("lh\(a)")], { $0.setBytes(&au, length: 16, index: 1) }, e)
                } else {
                    comp(
                        "atrous", w2, h2, [T(src), T("hz\(a)"), T("hn\(a)"), T(dst), T("lf")], { $0.setBytes(&au, length: 16, index: 1) }, e
                    )
                }
                bar()
                src = dst
            }
            var hulls = [V4(Float(sc.hulls.count / 2), 0, 0, 0)] + sc.hulls
            if org != away {
                for i in stride(from: 1, to: hulls.count, by: 2) {
                    hulls[i].x -= U.org.x
                    hulls[i].y -= U.org.z
                }
            }
            let light = quick && Renderer.on(9) ? (near ? "lightNear" : "lightQuick") : "lightKernel"
            // close people get the shadows a lamp throws on a face from a longer program, which runs only over their part of the picture
            var faces = SIMD4<UInt32>()
            if lampFaces.x < lampFaces.z && Renderer.on(41) {
                let q = simd_clamp(lampFaces, V4(repeating: -1), V4(repeating: 1)), w = Float(W) / 2, h = Float(H) / 2
                faces = SIMD4(
                    UInt32(max(0, (q.x + 1) * w - 2)), UInt32(max(0, (1 - q.w) * h - 2)), UInt32(min(Float(W), (q.z + 1) * w + 3)),
                    UInt32(min(Float(H), (1 - q.y) * h + 3)))
            }
            let pictures: [MTLTexture] = [
                T("dep"), T("alb"), T("nrm"), T("emi"), T("misc"), T(src), T("rh\(a)"), T("hz\(a)"), T("hn\(a)"), shadowMap, S.A, S.B,
                S.env,
                T("vol\(a)"), T("hdr"), T("depC"), T("gd"), T("mirror"), TownSky.tex ?? S.A, near ? T("nk") : S.A
            ]
            let buffers: (MTLComputeCommandEncoder) -> Void = {
                $0.setBuffer(sh, offset: 0, index: 1)
                $0.setBuffer(self.lightB[self.ring], offset: 0, index: 2)
                $0.setBuffer(self.gridB[self.ring], offset: 0, index: 3)
                $0.setBytes(hulls, length: hulls.count * 16, index: 4)
                $0.setBuffer(self.shadeB[self.ring], offset: 0, index: 5)
                $0.setBytes(&faces, length: 16, index: 6)
            }
            comp(light, W, H, pictures, buffers, e)
            if faces.x < faces.z && faces.y < faces.w {
                comp(light + "Faces", Int(faces.z - faces.x), Int(faces.w - faces.y), pictures, buffers, e)
            }
            if !prof { e.endEncoding() }
        }
        // paper that stands in the street
        withUnsafeBytes(of: &U) {
            paper.lay(cb, mats, t["hdr"]!, t["mot"]!, t["dep"]!, (t["depC"]!, t["misc"]!), (OW, OH), $0, S.balance * dawn * dawn)
        }
        // glass and glows
        do {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = t["hdr"]
            p.colorAttachments[0].loadAction = .load
            p.colorAttachments[0].storeAction = .store
            p.depthAttachment.texture = t["dep"]
            p.depthAttachment.loadAction = .load
            p.depthAttachment.storeAction = .store
            p.colorAttachments[1].texture = t["panes"]
            p.colorAttachments[1].loadAction = .clear
            p.colorAttachments[1].storeAction = .dontCare
            timed(p, "glass")
            let e = GPU.need(cb.makeRenderCommandEncoder(descriptor: p))
            e.label = "glass"
            bindRender(e)
            e.setFragmentBuffer(sh, offset: 0, index: 7)
            e.setFragmentBuffer(ask, offset: 0, index: 11)
            e.setFragmentBuffer(asked, offset: 0, index: 12)
            e.setFragmentTexture(shadowMap, index: 3)
            e.setFragmentTexture(S.A, index: 4)
            e.setFragmentTexture(S.B, index: 5)
            e.setFragmentTexture(t["depC"], index: 6)
            e.setDepthStencilState(ds["f"])
            e.setCullMode(.none)
            glass(e, over.panes)
            if pn > 0 {
                e.setRenderPipelineState(over.part)
                e.setVertexBuffer(partB[ring], offset: 0, index: 0)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: pn)
            }
            if rain > 0.02 {
                e.setRenderPipelineState(over.rain)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(rain * 9000))
            }
            e.endEncoding()
        }
        // upscale
        if careful > 0 && lose.isEmpty && scaler != nil {
            careful -= 1
            let first = GPU.submit(cb)
            // The cold first picture can take more than six seconds. On timeout only its eventual completion may free its ring.
            guard GPU.arrived(first, by: .now() + (frame == 0 ? 10 : min(patience, silence)), late: { [self, pass] in retire(pass) }) else {
                GPU.lose(pass.age)
                return
            }
            pass.began = cb0.gpuStartTime
            let ms = (CACurrentMediaTime() - pass.handed) * 1000
            if frame == 0 || ms > 1000 {
                Startup.log(String(format: "graphics: picture %d ready for the upscaler after %.0f ms", frame, ms))
            }
            if cb.error != nil {
                finished(pass, cb)
                return
            }
            cb = GPU.need(q.makeCommandBuffer())
            cb.label = "frame"
        }
        if !lose.isEmpty {
        } else if let s = scaler {
            s.colorTexture = t["hdr"]
            s.depthTexture = t["dep"]
            s.motionTexture = t["mot"]
            s.outputTexture = t["up"]
            s.inputContentWidth = W
            s.inputContentHeight = H
            s.motionVectorScaleX = motionSign * Float(W)
            s.motionVectorScaleY = motionSign * Float(H)
            s.jitterOffsetX = jitterSign.x * jx
            s.jitterOffsetY = jitterSign.y * jy
            s.isDepthReversed = true
            s.reset = reset || young || resized
            young = false
            s.preExposure = 1
            guard
                alone(
                    "upscale",
                    {
                        $0.encodeSignalEvent(ready, value: pass.n)
                        s.encode(commandBuffer: $0)
                        Drill.stall(s, $0)
                    })
            else { return }
        } else {
            let e = compute(cb, "plain")
            e.setComputePipelineState(mats.compute("plainUp"))
            e.setTexture(t["hdr"]!, index: 0)
            e.setTexture(t["up"]!, index: 1)
            withUnsafeBytes(of: &U) { e.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            e.dispatchThreads(MTLSize(width: OW, height: OH, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            e.endEncoding()
        }
        // camera response
        do {
            var e = compute(cb, "bloom")
            for i in bloom.indices {
                var u = V4(i == 0 ? 1 : 0, 0, i == 0 ? 2 : 1, 0)
                e.setComputePipelineState(mats.compute("bloomDown"))
                e.setTexture(i == 0 ? t["up"]! : bloom[i - 1], index: 0)
                e.setTexture(bloom[i], index: 1)
                e.setBytes(&u, length: 16, index: 0)
                e.dispatchThreads(
                    MTLSize(width: bloom[i].width, height: bloom[i].height, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            }
            if prof {
                e.endEncoding()
                e = compute(cb, "bloomUp")
            }
            for i in stride(from: bloom.count - 2, through: 0, by: -1) {
                var u = V4(0, 0.62, 0, 0)
                e.setComputePipelineState(mats.compute("bloomUp"))
                e.setTexture(i == bloom.count - 2 ? bloom[i + 1] : bloomU[i + 1], index: 0)
                e.setTexture(bloom[i], index: 1)
                e.setTexture(bloomU[i], index: 2)
                e.setBytes(&u, length: 16, index: 0)
                e.dispatchThreads(
                    MTLSize(width: bloom[i].width, height: bloom[i].height, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            }
            measure(e, wide: Renderer.on(6), into: pass.meter, offset: pass.ring * 256)
            e.endEncoding()
        }
        withUnsafeBytes(of: &U) { paper.rest(cb, mats, t["mot"]!, (t["depC"]!, t["misc"]!), $0) }
        let cardShown = paper.card(cb, mats, t["up"]!, target, S.balance * dawn * dawn)
        for i in 0..<(cardShown ? 0 : bare == nil ? 1 : 2) {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = i == 0 ? target : bare
            p.colorAttachments[0].loadAction = .dontCare
            p.colorAttachments[0].storeAction = .store
            timed(p, "film")
            let e = GPU.need(cb.makeRenderCommandEncoder(descriptor: p))
            e.label = "film"
            e.setRenderPipelineState(finalP)
            for (i, x) in [t["up"]!, bloomU[0], t["mot"]!, t["depC"]!].enumerated() { e.setFragmentTexture(x, index: i) }
            e.setFragmentTexture(paper.signature, index: 4)
            var u = [
                V4(
                    i == 0 && blurOn && !reset && !resized ? clampf(0.0075 / max(dt, 0.004), 0, 0.6) * clampf((45 - turned) / 15, 0, 1) : 0,
                    0.22, 0.010, 0.0014), V4(0.028, 1.06, 0, time), V4(S.balance * dawn * dawn, 0)
            ]
            e.setFragmentBytes(&u, length: 48, index: 0)
            withUnsafeBytes(of: &U) { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        if let h = hud {
            if skr == nil { skr = SKRenderer(device: dev) }
            if skr!.scene !== h { skr!.scene = h }
            skr!.update(atTime: CACurrentMediaTime())
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = target
            p.colorAttachments[0].loadAction = .load
            p.colorAttachments[0].storeAction = .store
            guard
                alone(
                    "display",
                    { skr!.render(withViewport: CGRect(x: 0, y: 0, width: OW, height: OH), commandBuffer: $0, renderPassDescriptor: p) })
            else { return }
        }
        if let d = drawable { cb.present(d) }
        pass.exposure = paper.hold || pass.age > 0 && pass.n <= 20 && fresh > 20 ? 0 : exposure
        let p = pass
        if !lose.isEmpty {
            spoil(lose)
            finished(p, nil)
        } else {
            Tracer.shared.gap.pictureLeaves()
            cb.addCompletedHandler { [self] c in
                Tracer.shared.gap.pictureReturns()
                finished(p, c)
            }
            if wait {
                guard GPU.submit(cb).wait(timeout: .now() + 30) == .success else { GPU.stop("picture readback timed out") }
                door.lock()
                accept()
                door.unlock()
                lastMS = (cb.gpuEndTime - cb0.gpuStartTime) * 1000
                for (n, x) in parts { passMS[n, default: []].append((x.gpuEndTime - x.gpuStartTime) * 1000) }
                parts = []
                readTimes()
                do {
                    let c = paneB[ring].contents().bindMemory(to: SIMD4<UInt32>.self, capacity: 5)
                    paneRays = (Int(c[0].x), Int(c[1].x + c[3].x), Int(c[2].x + c[4].x))
                }
            } else {
                cb.commit()
            }
        }
        prevVP = U.vpNJ
        prevCam = eye
        frame += 1
        reset = false
        if resized {
            resized = false
            before = [:]
        }
        drawn = mainDraws.count
    }
    // MARK: pictures on their way, and lost ones
    /// a picture on its way: under which queue, which one since the last fresh start, in which ring of buffers, whose place it holds. exposure: 0 if its brightness is not to be measured
    private struct Pass {
        var age = 0, n: UInt64 = 0, ring = 0, sem: DispatchSemaphore, meter: MTLBuffer, exposure: Float = 0, handed = CACurrentMediaTime(),
            began = 0.0
    }
    /// careful: so many pictures are handed in to the upscaler only when everything below it is finished. Its own queue waits for ours from the moment it is encoded; a wait of more than 5 s (the first picture after loading, while memory is fetched back) is cut off by macOS, and after the second time that queue is dead for good
    private var starting = true, careful = 4, young = true, drewAt = 0.0, unmade: [Geo] = [], taken = [false, false, false]
    private let door = NSLock()
    private var flights = GPU.Flights()
    private func accept() {
        if let p = flights.pending {
            if let l = p.light { light = l }
            gpuMS = p.ms
            if p.slow { careful = max(3, careful) }
            flights.pending = nil
        }
    }
    /// The chip writes the number of a picture into `ready` when only the upscaler is left to do; `done` is the last picture that came back. So a silent upscaler is told apart from a busy chip, and after half a second it counts as dead. Normally it needs a few thousandths of a second (28 at most, with three games at the chip); a false alarm costs one fresh start
    private var ready = GPU.need(GPU.dev.makeSharedEvent()), turn: UInt64 = 0, done: UInt64 = 0
    let silence = 0.5
    /// patience: seconds after which a picture counts as lost that does not come back for any other reason; losses: when that happened lately, a silent upscaler counts twice
    var patience = 2.5, losses: [Double] = []
    /// plain: 0 while the upscaler of the system is in use, otherwise the time of its next trial; until then the game enlarges the pictures itself. rest: seconds between two trials, twice as long each time. proven: an upscaler that has passed the trial
    private var plain = 0.0, trial = 0, proven: MTLFXTemporalScaler?
    var rest = 10.0
    private let trials = DispatchSemaphore(value: 2)
    /// brightness, exposure and light of the sky at the start of the last four pictures: the one or two behind a lost picture may have seen garbage, so a fresh start goes back to before that
    private var measured: [(light: Float, exposure: Float, sky: [V4])] = []
    /// waits for a free place, and starts everything anew if a picture was lost
    private func place() -> Pass? {
        if starting {
            GPU.settle()
            starting = false
        }
        // before a careful picture the last one must be back
        let need = careful > 0 && scaler != nil ? 2 : 1, t0 = CACurrentMediaTime()
        var got = 0, seen = 0.0, mute = false
        while got < need {
            if sem.wait(timeout: .now() + 0.03) == .success {
                got += 1
                seen = 0
                continue
            }
            if GPU.lost { break }
            let now = CACurrentMediaTime()
            door.lock()
            let d = done
            door.unlock()
            if scaler == nil || ready.signaledValue <= d { seen = 0 } else if seen == 0 { seen = now }
            mute = seen > 0 && now - seen > silence
            if mute || now - t0 > patience { break }
        }
        if got < need && !GPU.lost {
            Startup.log(mute ? "graphics: the upscaler does not answer" : "graphics: no picture for \(patience) s")
            if !mute { patience = min(patience * 2, 10) }
            GPU.lose(GPU.age)
        }
        if got == 2 {
            sem.signal()
            got = 1
        }
        if GPU.lost {
            for _ in 0..<got { sem.signal() }
            guard renew(mute) else { return nil }
        }
        let now = CACurrentMediaTime()
        if now - drewAt > 0.5 { careful = max(careful, 1) }
        drewAt = now
        if let l = losses.last, now - l > 20 {
            losses = []
            patience = 2.5
            ceiling = .greatestFiniteMagnitude
            if plain == 0 { rest = 10 }
        }
        if plain > 0 {
            door.lock()
            let s = proven
            proven = nil
            door.unlock()
            if let s = s, s.inputWidth == W, s.inputHeight == H, s.outputWidth == OW, s.outputHeight == OH {
                scaler = s
                plain = 0
                young = true
                careful = 4
            } else if s != nil {
                tryScaler()
            } else if now >= plain {
                plain = now + rest
                rest = min(rest * 2, 300)
                tryScaler()
            }
        }
        if !unmade.isEmpty && frame % 240 == 0 {
            let l = unmade
            unmade = []
            traceable(l)
        }
        ring = Int(frame) % Renderer.rings
        while true {
            door.lock()
            accept()
            let free = !taken[ring]
            taken[ring] = true
            door.unlock()
            if free { break }
            ring = (ring + 1) % Renderer.rings
            usleep(200)
        }
        measured = measured.suffix(3) + [(light, exposure, sky.ambient)]
        turn += 1
        return Pass(age: GPU.age, n: turn, ring: ring, sem: sem, meter: meter)
    }
    /// After a loss: new places, a new upscaler and a new writer for texts, each with a queue of its own, and nothing is used again that the lost pictures were to draw. Pictures that are still out keep everything they write to and the game takes new ones (0.5 to 0.7 GB for the few seconds until macOS is through with them): seconds later they may run after all, and would draw another moment into the present picture. `mute`: it was the upscaler that did not answer
    private func renew(_ mute: Bool) -> Bool {
        door.lock()
        let held = taken
        guard flights.abandon(GPU.age, held.filter { $0 }.count) else {
            door.unlock()
            return false
        }
        GPU.recover()
        taken = [false, false, false]
        done = 0
        trial += 1
        proven = nil
        door.unlock()
        GPU.queue = GPU.need(dev.makeCommandQueue())
        Tracer.shared.gap.startAnew()
        let t0 = CACurrentMediaTime()
        losses = losses.filter { t0 - $0 < 20 } + (mute ? [t0, t0] : [t0])
        let often = losses.count > 3
        turn = 0
        ready = GPU.need(dev.makeSharedEvent())
        func again(_ a: inout [MTLBuffer]) {
            for i in a.indices where held[i] {
                let b = GPU.need(dev.makeBuffer(length: a[i].length, options: .storageModeShared))
                b.label = a[i].label
                a[i] = b
            }
        }
        again(&instB)
        again(&dynB)
        again(&dentB)
        dentCache = DentCache()
        again(&boneB)
        again(&lightB)
        again(&gridB)
        again(&partB)
        again(&recB)
        again(&tlasB)
        again(&paneB)
        again(&shadeB)
        let out = held.contains(true)
        hand.lock()
        generation += 1
        coming = nil
        hand.unlock()
        before = [:]
        resized = false
        parts = []
        for i in still.indices {
            still[i].ok = false
            early[i] = nil
        }
        if !Drill.old {
            let gone = scaler
            scaler = nil
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.2) { withExtendedLifetime(gone) {} }
            if gone != nil || often { plain = t0 + rest }
            if out {
                shadowMap = Renderer.shadowMaps(4, shadowMap.width)
                stillMap = Renderer.shadowMaps(3, shadowMap.width)
                sky.maps()
                meter = GPU.need(dev.makeBuffer(length: Renderer.rings * 256, options: .storageModeShared))
                meter.contents().storeBytes(of: 0.3, as: Float.self)
                W = 0
                resize(OW, OH, scale)
            }
            if often { if gone != nil { rest = min(rest * 2, 300) } } else if gone != nil { tryScaler() }
        }
        if let e = measured.first {
            light = e.light
            exposure = e.exposure
            sky.ambient = e.sky
        }
        measured = []
        sem = DispatchSemaphore(value: 1)
        tlas = []
        tlasScratch = nil
        ctr = nil
        names = []
        skr = nil
        reset = true
        sky.stale = true
        if fresh < 12 { fresh = 0 }
        GPU.settle()
        Startup.log(
            String(
                format: "graphics: started anew in %.0f ms (%d. time)%@", (CACurrentMediaTime() - t0) * 1000, GPU.fixes,
                often ? ", without the upscaler of the system for a while" : ""))
        return true
    }
    /// called for every picture when the chip is through with it; without `c` it never got there
    private func finished(_ p: Pass, _ c: MTLCommandBuffer?) {
        guard let c = c, !Drill.lost(c) else {
            print("gpu error \(c?.error.map { "\($0)" } ?? "(rehearsed)")")
            Startup.session?.record("Lost graphics work")
            GPU.lose(p.age)
            retire(p)
            return
        }
        let l = p.exposure > 0 ? p.meter.contents().load(fromByteOffset: p.ring * 256, as: Float.self) / p.exposure : 0
        retire(p, l, (c.gpuEndTime - (p.began > 0 ? p.began : c.gpuStartTime)) * 1000)
    }
    private func retire(_ p: Pass, _ l: Float = 0, _ ms: Double? = nil) {
        door.lock()
        if flights.finish(p.age, GPU.age, l, ms, CACurrentMediaTime() - p.handed > 0.5) {
            taken[p.ring] = false
            done = max(done, p.n)
            if ms != nil { Drill.arrived() }
        }
        // the buffers of a picture that was given up are its own by now
        door.unlock()
        p.sem.signal()
    }
    /// waits until no picture is on its way through the graphics chip any more, half a second at most. False: one still is
    @discardableResult func drain() -> Bool {
        let s = sem
        var n = 0
        for _ in 0..<2 where s.wait(timeout: .now() + 0.25) == .success { n += 1 }
        for _ in 0..<n { s.signal() }
        return n == 2
    }
    /// renders off screen and writes a picture; several frames let the temporal filters settle
    func save(_ sc: Scene, time: Float, hud: SKScene?, to path: String, frames: Int, dt: Float = 1 / 60) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: OW, height: OH, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let x = GPU.need(dev.makeTexture(descriptor: d))
        if frames > 10 { for _ in 0..<14 { autoreleasepool { render(sc, time: time, dt: 0.4, hud: nil, target: x) } } }
        // again if one of them got lost
        for _ in 0..<4 {
            let n = GPU.fixes
            for i in 0..<frames {
                autoreleasepool { render(sc, time: time + Float(i) * dt, dt: dt, hud: hud, target: x, wait: i == frames - 1) }
            }
            if !GPU.lost && GPU.fixes == n { break }
        }
        let testing = CommandLine.arguments.contains("--test")
        guard !GPU.lost else {
            if testing { SelfTest.check(false, "lost picture \(path)") }
            return
        }
        var px = [UInt8](repeating: 0, count: OW * OH * 4)
        x.getBytes(&px, bytesPerRow: OW * 4, from: MTLRegionMake2D(0, 0, OW, OH), mipmapLevel: 0)
        let c = CGContext(
            data: &px, width: OW, height: OH, bitsPerComponent: 8, bytesPerRow: OW * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let jpeg = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        let written = (try? jpeg?.write(to: URL(fileURLWithPath: path))) != nil
        if testing { SelfTest.check(written && jpeg?.isEmpty == false, "write \(URL(fileURLWithPath: path).lastPathComponent)") }
    }
    static func env(_ k: String, _ d: V2) -> V2 {
        guard let q = ProcessInfo.processInfo.environment[k]?.split(separator: ",").compactMap({ Float($0) }), !q.isEmpty else { return d }
        return V2(q[0], q.count > 1 ? q[1] : 0)
    }
    var waitMS = 0.0
    var lateNote: String { waitMS > 3 ? String(format: "waiting for the chip %.1f", waitMS) : "" }
    /// light: how bright the last finished picture was before the exposure; fresh: pictures since the camera jumped
    private var prevFwd = V3(0, 0, -1), lastTime: Float = 0, light: Float = 1, fresh = 0, settled = false, hadShadows = false,
        shadowsNew = true
    var drawn = 0

    private func buildTLAS(_ cb: MTLCommandBuffer) {
        if tInst.count > 8000 { limit("tracing instances") }
        if prof {
            tris["last indices"] = "moving \(dyn.count - 1), bone \(boneUsed - 1), static \(instUsed - 1), tracing \(tInst.count - 1)"
        }
        let n = min(tInst.count, 8000),
            ip = tlasB[ring].contents().bindMemory(to: MTLAccelerationStructureUserIDInstanceDescriptor.self, capacity: 8192),
            rp = recB[ring].contents()
        var ix: [ObjectIdentifier: UInt32] = [:], list: [MTLAccelerationStructure] = []
        for i in 0..<n {
            let (b, m, g, c, ov, sweep, owner) = tInst[i]
            let id = ObjectIdentifier(b)
            let k: UInt32
            if let e = ix[id] {
                k = e
            } else {
                k = UInt32(list.count)
                ix[id] = k
                list.append(b)
            }
            var d = MTLAccelerationStructureUserIDInstanceDescriptor()
            d.accelerationStructureIndex = k
            d.mask = 0xff
            d.options = []
            d.userID = UInt32(i)
            d.intersectionFunctionTableOffset = 0
            d.transformationMatrix = MTLPackedFloat4x3(
                columns: (
                    MTLPackedFloat3Make(m.columns.0.x, m.columns.0.y, m.columns.0.z),
                    MTLPackedFloat3Make(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                    MTLPackedFloat3Make(m.columns.2.x, m.columns.2.y, m.columns.2.z),
                    MTLPackedFloat3Make(m.columns.3.x, m.columns.3.y, m.columns.3.z)
                ))
            ip[i] = d
            let r = rp + i * 48
            r.storeBytes(of: g.vb.gpuAddress + UInt64(g.vo), as: UInt64.self)
            r.storeBytes(of: g.ib.gpuAddress + UInt64(g.io), toByteOffset: 8, as: UInt64.self)
            r.storeBytes(of: c, toByteOffset: 16, as: V4.self)
            r.storeBytes(of: SIMD4<UInt32>(ov, g.short ? 1 : 0, sweep, owner), toByteOffset: 32, as: SIMD4<UInt32>.self)
        }
        let d = MTLInstanceAccelerationStructureDescriptor()
        d.instancedAccelerationStructures = list
        d.instanceCount = n
        d.instanceDescriptorBuffer = tlasB[ring]
        d.instanceDescriptorType = .userID
        d.usage = .preferFastBuild
        if tlas.isEmpty {
            let m = MTLInstanceAccelerationStructureDescriptor()
            m.instancedAccelerationStructures = list
            m.instanceCount = 8192
            m.instanceDescriptorBuffer = tlasB[ring]
            m.instanceDescriptorType = .userID
            m.usage = .preferFastBuild
            let s = dev.accelerationStructureSizes(descriptor: m)
            for _ in 0..<Renderer.rings { tlas.append(GPU.need(dev.makeAccelerationStructure(size: s.accelerationStructureSize))) }
            tlasScratch = GPU.need(dev.makeBuffer(length: s.buildScratchBufferSize + 1024, options: .storageModePrivate))
        }
        let ap = MTLAccelerationStructurePassDescriptor()
        if let (c, i) = slot("tracing scene") {
            let a = ap.sampleBufferAttachments[0]!
            a.sampleBuffer = c
            a.startOfEncoderSampleIndex = i
            a.endOfEncoderSampleIndex = i + 1
        }
        let e = cb.makeAccelerationStructureCommandEncoder(descriptor: ap)
        e.label = "tracing scene"
        if !list.isEmpty { e.useResources(list, usage: .read) }
        e.build(accelerationStructure: tlas[ring], descriptor: d, scratchBuffer: tlasScratch!, scratchBufferOffset: 0)
        e.endEncoding()
    }
}

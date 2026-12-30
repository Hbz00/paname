import Metal
import MetalFX
import AppKit

/// How long the system's upscaler takes by itself, with which kinds of textures, and whether the graphics chip is free for other work meanwhile (part of it runs on the neural engine).
enum ScalerTest {
    static let dev = GPU.dev
    static func tex(_ w: Int, _ h: Int, _ f: MTLPixelFormat, _ u: MTLTextureUsage) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
        d.usage = u
        d.storageMode = .private
        return GPU.need(dev.makeTexture(descriptor: d))
    }
    private static func finish(_ cb: MTLCommandBuffer, _ other: MTLCommandBuffer? = nil) {
        let end = DispatchTime.now() + 30, a = GPU.submit(cb), b = other.map(GPU.submit)
        guard a.wait(timeout: end) == .success, b?.wait(timeout: end) != .timedOut, cb.error == nil, other?.error == nil else {
            GPU.stop("scaler test failed")
        }
    }
    static func run(_ a: String) {
        let lib = Renderer.library(), W = 1856, H = 1064, OW = 2784, OH = 1604, q = GPU.need(dev.makeCommandQueue()),
            q2 = GPU.need(dev.makeCommandQueue()), load = try! dev.makeComputePipelineState(function: lib.makeFunction(name: "loadKernel")!)
        let sd = MTLCounterSampleBufferDescriptor()
        sd.counterSet = dev.counterSets!.first { $0.name == MTLCommonCounterSet.timestamp.rawValue }!
        sd.storageMode = .shared
        sd.sampleCount = 160
        let ctr = GPU.need(try? dev.makeCounterSampleBuffer(descriptor: sd)),
            junk = GPU.need(dev.makeBuffer(length: 1 << 20, options: .storageModePrivate)),
            junk2 = GPU.need(dev.makeBuffer(length: 1 << 20, options: .storageModePrivate))
        func work(_ cb: MTLCommandBuffer, _ slot: Int, _ n: Int, _ reads: MTLTexture?, _ b: MTLBuffer) {
            let p = MTLComputePassDescriptor(), s = p.sampleBufferAttachments[0]!
            s.sampleBuffer = ctr
            s.startOfEncoderSampleIndex = slot * 2
            s.endOfEncoderSampleIndex = slot * 2 + 1
            let e = GPU.need(cb.makeComputeCommandEncoder(descriptor: p))
            e.setComputePipelineState(load)
            e.setTexture(reads, index: 0)
            e.setBuffer(b, offset: 0, index: 0)
            var k = UInt32(n)
            e.setBytes(&k, length: 4, index: 1)
            e.dispatchThreads(
                MTLSize(width: n == 0 ? 1 : 512, height: n == 0 ? 1 : 512, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            e.endEncoding()
        }
        func med(_ v: [Double], _ q: Double = 0.25) -> Double {
            let s = v.sorted()
            return s.isEmpty ? 0 : s[Int(Double(s.count) * q)]
        }
        struct Way {
            var n: String, c = MTLPixelFormat.rgba16Float, d = MTLPixelFormat.depth32Float, o = MTLPixelFormat.rgba16Float, sync = false,
                reactive = false, range = false, ow = 2784, oh = 1604
        }
        let ways = [
            Way(n: "as now", c: Renderer.colours, o: Renderer.colours), Way(n: "half floats"), Way(n: "ready at once", sync: true),
            Way(n: "small colours in", c: .rg11b10Float), Way(n: "small colours out", o: .rg11b10Float),
            Way(n: "small both", c: .rg11b10Float, o: .rg11b10Float), Way(n: "depth as numbers", d: .r32Float),
            Way(n: "sizes may change", range: true), Way(n: "2560x1440", ow: 2560, oh: 1440)
        ]
        for w in ways where a.isEmpty || a.split(separator: ",").contains(where: { w.n.contains($0) }) {
            let d = MTLFXTemporalScalerDescriptor()
            d.inputWidth = W
            d.inputHeight = H
            d.outputWidth = w.ow
            d.outputHeight = w.oh
            d.colorTextureFormat = w.c
            d.depthTextureFormat = w.d
            d.motionTextureFormat = .rg16Float
            d.outputTextureFormat = w.o
            d.isAutoExposureEnabled = false
            d.requiresSynchronousInitialization = w.sync
            if w.range {
                d.isInputContentPropertiesEnabled = true
                d.inputContentMinScale = 1.4
                d.inputContentMaxScale = 2
            }
            let t0 = CACurrentMediaTime()
            guard let s = d.makeTemporalScaler(device: dev) else {
                print("\(w.n): not possible")
                continue
            }
            let made = (CACurrentMediaTime() - t0) * 1000
            let c = tex(W, H, w.c, [.renderTarget, .shaderRead, .shaderWrite]),
                z = tex(W, H, w.d, w.d == .r32Float ? [.shaderRead, .shaderWrite] : [.renderTarget, .shaderRead]),
                m = tex(W, H, .rg16Float, [.renderTarget, .shaderRead]),
                o = tex(w.ow, w.oh, w.o, [.renderTarget, .shaderRead, .shaderWrite])
            s.colorTexture = c
            s.depthTexture = z
            s.motionTexture = m
            s.outputTexture = o
            s.inputContentWidth = W
            s.inputContentHeight = H
            s.motionVectorScaleX = Float(W)
            s.motionVectorScaleY = Float(H)
            s.isDepthReversed = true
            s.preExposure = 1
            // the graphics chip stays warm: a load before every picture, as the light pass is
            func round(_ beside: Int, _ side: Bool, _ k: Int) -> (all: Double, before: Double, scaler: Double, side: Double) {
                autoreleasepool {
                    let cb = GPU.need(q.makeCommandBuffer())
                    work(cb, 0, 60, c, junk)
                    work(cb, 1, 0, c, junk)
                    var other: MTLCommandBuffer?
                    if beside > 0 && side {
                        let e = GPU.need(dev.makeEvent())
                        cb.encodeSignalEvent(e, value: 1)
                        other = GPU.need(q2.makeCommandBuffer())
                        other!.encodeWaitForEvent(e, value: 1)
                        work(other!, 3, beside, nil, junk2)
                    } else if beside > 0 {
                        work(cb, 3, beside, nil, junk2)
                    }
                    s.reset = k == 0
                    s.jitterOffsetX = Float(k % 3) * 0.2
                    s.encode(commandBuffer: cb)
                    work(cb, 2, 0, o, junk)
                    finish(cb, other)
                    let t = try! ctr.resolveCounterRange(0..<8)!.withUnsafeBytes {
                        Array($0.bindMemory(to: MTLCounterResultTimestamp.self)).map { Double($0.timestamp) / 1e6 }
                    }
                    return ((cb.gpuEndTime - cb.gpuStartTime) * 1000, t[1] - t[0], t[4] - t[3], beside > 0 ? t[7] - t[6] : 0)
                }
            }
            for k in 0..<30 { _ = round(0, false, k) }
            usleep(800_000)
            for k in 1..<20 { _ = round(0, false, k) }
            var line = w.n + String(format: " (made in %.0f ms):", made)
            for (n, load, side) in [
                ("alone", 0, false), ("with work before it in the same buffer", 60, false),
                ("with work beside it from another queue", 60, true), ("with twice as much beside it", 120, true)
            ] {
                var v: [(all: Double, before: Double, scaler: Double, side: Double)] = []
                for k in 1..<50 { v.append(round(load, side, k)) }
                SelfTest.check(!v.isEmpty && v.allSatisfy { $0.all.isFinite && $0.all >= 0 }, "timed \(w.n)")
                line += String(
                    format: "\n   %@: whole %.2f, load before %.2f, from its end to the enlarged picture %.2f, the other work %.2f", n,
                    med(v.map(\.all)), med(v.map(\.before)), med(v.map(\.scaler)), med(v.map(\.side)))
            }
            if Measure.env("LIST") != nil { spy(q, s, c, o, work) }
            // one buffer, or cut before and after the scaler
            for (n, way) in [
                ("one buffer", 0), ("cut before", 1), ("cut before and after", 2), ("cut after", 3), ("cut before, chip waited for", 4)
            ] {
                var all: [Double] = [], own: [Double] = [], gap: [Double] = []
                for k in 1..<60 {
                    autoreleasepool {
                        var cb = GPU.need(q.makeCommandBuffer())
                        let first = cb
                        var cuts: [(MTLCommandBuffer, DispatchGroup)] = []
                        func cut() {
                            cuts.append((cb, GPU.submit(cb)))
                            cb = GPU.need(q.makeCommandBuffer())
                        }
                        work(cb, 0, 60, c, junk)
                        work(cb, 1, 0, c, junk)
                        if way == 4 {
                            finish(cb)
                            cb = GPU.need(q.makeCommandBuffer())
                        } else if way == 1 || way == 2 {
                            cut()
                        }
                        s.reset = false
                        s.jitterOffsetX = Float(k % 3) * 0.2
                        s.encode(commandBuffer: cb)
                        let mid = cb
                        if way == 2 || way == 3 { cut() }
                        work(cb, 2, 0, o, junk)
                        finish(cb)
                        for (c, g) in cuts {
                            guard g.wait(timeout: .now() + 30) == .success, c.error == nil else { GPU.stop("scaler test failed") }
                        }
                        let t = try! ctr.resolveCounterRange(0..<8)!.withUnsafeBytes {
                            Array($0.bindMemory(to: MTLCounterResultTimestamp.self)).map { Double($0.timestamp) / 1e6 }
                        }
                        all.append((cb.gpuEndTime - first.gpuStartTime) * 1000)
                        own.append((mid.gpuEndTime - mid.gpuStartTime) * 1000)
                        gap.append(t[4] - t[3])
                    }
                }
                SelfTest.check(!all.isEmpty && all.allSatisfy { $0.isFinite && $0 >= 0 }, "timed \(w.n)")
                line += String(
                    format: "\n   %@: whole %.2f, the buffer with the scaler %.2f, from the load's end to the enlarged picture %.2f", n,
                    med(all), med(own), med(gap))
            }
            // a ruler of many short pieces of work from another queue: where they pass quickly, the chip had nothing else to do
            for (n, count) in [("ruler of 40", 40), ("ruler of 20", 20)] {
                var starts: [[Double]] = [], whole: [Double] = [], ends: [Double] = []
                for k in 1..<40 {
                    autoreleasepool {
                        let cb = GPU.need(q.makeCommandBuffer())
                        work(cb, 0, 60, c, junk)
                        work(cb, 1, 0, c, junk)
                        let e = GPU.need(dev.makeEvent())
                        cb.encodeSignalEvent(e, value: 1)
                        let r = GPU.need(q2.makeCommandBuffer())
                        r.encodeWaitForEvent(e, value: 1)
                        for i in 0..<count { work(r, 4 + i, 7, nil, junk2) }
                        s.reset = false
                        s.jitterOffsetX = Float(k % 3) * 0.2
                        s.encode(commandBuffer: cb)
                        work(cb, 2, 0, o, junk)
                        finish(cb, r)
                        let t = try! ctr.resolveCounterRange(0..<(8 + count * 2))!.withUnsafeBytes {
                            Array($0.bindMemory(to: MTLCounterResultTimestamp.self)).map { Double($0.timestamp) / 1e6 }
                        }
                        starts.append((0..<count).map { t[8 + $0 * 2 + 1] - t[3] })
                        whole.append(max(cb.gpuEndTime, r.gpuEndTime) * 1000 - cb.gpuStartTime * 1000)
                        ends.append(t[4] - t[3])
                    }
                }
                line +=
                    "\n   \(n): " + String(format: "whole %.2f, enlarged picture after %.2f, pieces done at ", med(whole), med(ends))
                    + (0..<count).map { i in String(format: "%.2f", med(starts.map { $0[i] }, 0.5)) }.joined(separator: " ")
            }
            print(line)
            fflush(stdout)
        }
    }

    static var seen: [String] = [], taken = 0, inside = false, clock: MTLCounterSampleBuffer?
    /// which steps the scaler puts into a command buffer, and how long each takes: every encoder it asks for is written down on the way
    static func spy(
        _ q: MTLCommandQueue, _ s: MTLFXTemporalScaler, _ c: MTLTexture, _ o: MTLTexture,
        _ work: (MTLCommandBuffer, Int, Int, MTLTexture?, MTLBuffer) -> Void
    ) {
        let probe = GPU.need(q.makeCommandBuffer()), cls: AnyClass = object_getClass(probe)!
        print("buffer class \(cls)")
        var n: UInt32 = 0
        var k: AnyClass? = cls
        var names = Set<String>()
        while let x = k, "\(x)" != "NSObject" {
            if let l = class_copyMethodList(x, &n) {
                for i in 0..<Int(n) {
                    let m = NSStringFromSelector(method_getName(l[i]))
                    if m.contains("ncoder") || m.contains("Event") || m.contains("commit") { names.insert(m) }
                }
            }
            k = class_getSuperclass(x)
        }
        _ = names
        let sd = MTLCounterSampleBufferDescriptor()
        sd.counterSet = dev.counterSets!.first { $0.name == MTLCommonCounterSet.timestamp.rawValue }!
        sd.storageMode = .shared
        sd.sampleCount = 256
        clock = GPU.need(try? dev.makeCounterSampleBuffer(descriptor: sd))
        typealias F1 = @convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?
        typealias F0 = @convention(c) (AnyObject, Selector) -> AnyObject?
        typealias FE = @convention(c) (AnyObject, Selector, AnyObject, UInt64) -> Void
        func hook1(_ name: String) {
            let sel = NSSelectorFromString(name)
            guard let m = class_getInstanceMethod(cls, sel) else { return }
            let old = unsafeBitCast(method_getImplementation(m), to: F1.self)
            let b: @convention(block) (AnyObject, AnyObject?) -> AnyObject? = { me, d in
                if taken >= 120 || inside { return old(me, sel, d) }
                inside = true
                defer { inside = false }
                if let p = d as? MTLComputePassDescriptor {
                    let a = p.sampleBufferAttachments[0]!
                    a.sampleBuffer = clock
                    a.startOfEncoderSampleIndex = taken * 2
                    a.endOfEncoderSampleIndex = taken * 2 + 1
                    seen.append("\(taken) compute")
                    taken += 1
                } else if let p = d as? MTLBlitPassDescriptor {
                    let a = p.sampleBufferAttachments[0]!
                    a.sampleBuffer = clock
                    a.startOfEncoderSampleIndex = taken * 2
                    a.endOfEncoderSampleIndex = taken * 2 + 1
                    seen.append("\(taken) blit")
                    taken += 1
                } else {
                    seen.append(name)
                }
                return old(me, sel, d)
            }
            let i = imp_implementationWithBlock(b)
            if !class_addMethod(cls, sel, i, method_getTypeEncoding(m)) { method_setImplementation(class_getInstanceMethod(cls, sel)!, i) }
        }
        func hook0(_ name: String) {
            let sel = NSSelectorFromString(name)
            guard let m = class_getInstanceMethod(cls, sel) else { return }
            let old = unsafeBitCast(method_getImplementation(m), to: F0.self)
            let b: @convention(block) (AnyObject) -> AnyObject? = { me in
                seen.append(name)
                return old(me, sel)
            }
            let i = imp_implementationWithBlock(b)
            if !class_addMethod(cls, sel, i, method_getTypeEncoding(m)) { method_setImplementation(class_getInstanceMethod(cls, sel)!, i) }
        }
        func hookE(_ name: String) {
            let sel = NSSelectorFromString(name)
            guard let m = class_getInstanceMethod(cls, sel) else { return }
            let old = unsafeBitCast(method_getImplementation(m), to: FE.self)
            let b: @convention(block) (AnyObject, AnyObject, UInt64) -> Void = { me, e, v in
                seen.append("\(name) \(type(of: e)) \(v)")
                old(me, sel, e, v)
            }
            let i = imp_implementationWithBlock(b)
            if !class_addMethod(cls, sel, i, method_getTypeEncoding(m)) { method_setImplementation(class_getInstanceMethod(cls, sel)!, i) }
        }
        for x in ["computeCommandEncoderWithDescriptor:", "blitCommandEncoderWithDescriptor:", "renderCommandEncoderWithDescriptor:"] {
            hook1(x)
        }
        for x in ["computeCommandEncoder", "blitCommandEncoder"] { hook0(x) }
        for x in ["encodeSignalEvent:value:", "encodeWaitForEvent:value:"] { hookE(x) }
        let junk = GPU.need(dev.makeBuffer(length: 1 << 20, options: .storageModePrivate))
        setvbuf(stdout, nil, _IONBF, 0)
        print(
            "usage wanted: colour \(s.colorTextureUsage.rawValue) depth \(s.depthTextureUsage.rawValue) motion \(s.motionTextureUsage.rawValue) out \(s.outputTextureUsage.rawValue); \(type(of: s))"
        )
        for round in 0..<12 {
            seen = []
            taken = 0
            let cb = GPU.need(q.makeCommandBuffer())
            work(cb, 0, 60, c, junk)
            s.reset = false
            s.encode(commandBuffer: cb)
            work(cb, 2, 0, o, junk)
            finish(cb)
            if round == 11 {
                print("steps: " + seen.joined(separator: " | "))
                if taken > 0 {
                    let t = try! clock!.resolveCounterRange(0..<(taken * 2))!.withUnsafeBytes {
                        Array($0.bindMemory(to: MTLCounterResultTimestamp.self)).map { Double($0.timestamp) / 1e6 }
                    }
                    print(
                        (0..<taken).map { String(format: "%d: %.2f-%.2f", $0, t[$0 * 2] - t[0], t[$0 * 2 + 1] - t[0]) }.joined(
                            separator: ", "))
                }
            }
        }
    }
}

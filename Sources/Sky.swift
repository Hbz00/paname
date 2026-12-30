import Metal
import simd
import Foundation

/// Time of day and weather: scattering sky with volumetric clouds, sun and moon, ambient light, haze.
final class SkyMaps {
    var hour: Float = 17.6, night: Float = 0, lights: Float = 0, blend: Float = 0
    var lightDir = V3(0, 1, 0), lightCol = V3(0, 0, 0), cover: Float = 0.4, moon = simd_normalize(V3(0.45, 0.70, -0.55)),
        sunDir = V3(0, 1, 0), fog: Float = 0.0004, haze: Float = 0.002
    var stale = true, baseCover: Float = 0.26
    private(set) var A: MTLTexture!, B: MTLTexture!, C: MTLTexture!, env: MTLTexture!, sh: MTLBuffer!
    private var noise: MTLTexture!, envV: [MTLTexture] = [], m: Materials!, step = 0, lastHour: Float = -9, mie: Float = 4e-6,
        lastCover: Float = 0
    static let size = 1024, slices = 128
    static let sunI = V3(1, 0.97, 0.92) * 22
    /// wind in the cloud layer, metres a second, and how far the clouds in the pictures A and B have moved since they were drawn, as a share of their height
    static let wind = V2(7.5, 2.6)
    private var born: (Float, Float, Float) = (0, 0, 0), now: Float = 0
    var drift: V4 {
        let w = SkyMaps.wind / 1900, a = now - born.0, b = now - born.1
        return V4(w.x * a, w.y * a, w.x * b, w.y * b)
    }
    var falloff: Float = 0.006, veil: Float = 0.5, shadows = true

    func setup(_ mat: Materials) {
        m = mat
        let d = GPU.dev
        maps()
        let q = MTLTextureDescriptor()
        q.textureType = .type3D
        q.pixelFormat = .rgba8Unorm
        q.width = 96
        q.height = 96
        q.depth = 96
        q.usage = [.shaderRead, .shaderWrite]
        q.storageMode = .private
        noise = GPU.need(d.makeTexture(descriptor: q))
        GPU.once { [self] cb in
            let e = GPU.need(cb.makeComputeCommandEncoder())
            e.setComputePipelineState(m.compute("noise3Kernel"))
            e.setTexture(noise, index: 0)
            e.dispatchThreads(MTLSize(width: 96, height: 96, depth: 96), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))
            e.endEncoding()
        }
    }
    /// everything the pictures draw the sky into, empty: the next one has to draw it whole
    func maps() {
        let d = GPU.dev
        stale = true
        envV = []
        func t(_ s: Int, _ mips: Int) -> MTLTexture {
            let q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: s, height: s, mipmapped: mips > 1)
            q.mipmapLevelCount = mips
            q.usage = [.shaderRead, .shaderWrite]
            q.storageMode = .private
            return GPU.need(d.makeTexture(descriptor: q))
        }
        A = t(SkyMaps.size, 7)
        B = t(SkyMaps.size, 7)
        C = t(SkyMaps.size, 7)
        env = t(128, 6)
        for l in 0..<6 {
            envV.append(GPU.need(env.makeTextureView(pixelFormat: .rgba16Float, textureType: .type2D, levels: l..<(l + 1), slices: 0..<1)))
        }
        sh = GPU.need(d.makeBuffer(length: 9 * 16, options: .storageModeShared))
        memset(sh.contents(), 0, 144)
    }
    /// the light of the whole sky as nine numbers, kept to go back to after a loss; what is not a number becomes darkness
    var ambient: [V4] {
        get {
            let p = sh.contents().bindMemory(to: V4.self, capacity: 9)
            return (0..<9).map { p[$0] }
        }
        set {
            let p = sh.contents().bindMemory(to: V4.self, capacity: 9), ok = newValue.allSatisfy { ($0.x + $0.y + $0.z).isFinite }
            for i in 0..<9 { p[i] = ok ? newValue[i] : .zero }
        }
    }
    /// how much of a light from `l` reaches the ground through the air
    private func through(_ l: V3, _ bm: Float) -> V3 {
        let RE: Float = 6360e3, RA: Float = 6440e3, p = V3(0, RE + 60, 0), b = simd_dot(p, l), h = b * b - (p.y * p.y - RA * RA),
            t1 = -b + max(h, 0).squareRoot()
        var r: Float = 0, mi: Float = 0, o: Float = 0
        let n = 24, dt = t1 / Float(n)
        for i in 0..<n {
            let q = p + l * dt * (Float(i) + 0.5), y = max(simd_length(q) - RE, 0)
            r += exp(-y / 8000)
            mi += exp(-y / 1200)
            o += max(0, 1 - abs(y - 25000) / 15000)
        }
        let od = (V3(5.8e-6, 13.5e-6, 33.1e-6) * r + V3(repeating: bm * 1.1 * mi) + V3(0.65e-6, 1.88e-6, 0.085e-6) * o) * dt
        return V3(exp(-od.x), exp(-od.y), exp(-od.z))
    }
    /// called once at the start of every frame
    func weather(wet: Float, rain: Float) {
        // the sun of a day in May over Paris: up in the north-east at 5.8, highest in the south at 13.2, down in the north-west at 20.6
        let h = hour, H = (h - 13.2) * .pi / 12, lat: Float = 48.85 * .pi / 180, dec: Float = 17.4 * .pi / 180
        sunDir = simd_normalize(
            V3(-cos(dec) * sin(H), sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(H), cos(dec) * cos(H) * sin(lat) - sin(dec) * cos(lat)))
        let el = sunDir.y, wetAir = max(rain, wet * 0.5)
        night = smooth(0.02, -0.15, el)
        lights = smooth(0.10, 0.0, el)
        lights = max(lights, smooth(0.5, 1, rain) * 0.45)
        cover = clampf(mix(baseCover + sin(h * 1.7) * 0.07 + sin(h * 0.61 + 2) * 0.05, 0.95, max(rain, wet * 0.6)), 0, 1)
        veil = clampf(0.55 + 0.45 * sin(h * 1.13 + 0.7), 0, 1) * (1 - wetAir)
        mie = mix(8.5e-6, 2.6e-5, wetAir) + 3e-6 * smooth(0.35, 0.05, el)
        let T = through(sunDir, mie), low = smooth(-0.03, 0.03, el), cloudy = 1 - smooth(0.62, 0.84, cover)
        lightDir = sunDir
        lightCol = SkyMaps.sunI * T * low * 0.80 * cloudy
        shadows = lightCol.x > 0.004
        fog = mix(mix(0.00022, 0.00034, night), 0.0008, wetAir) + 0.00015 * smooth(0.40, 0.05, el) * (1 - night)
        falloff = mix(0.010, 0.004, wetAir)
        haze = mix(mix(0.00035, 0.0010, night), 0.0018, wetAir) + 0.0004 * smooth(0.36, 0.08, el) * (1 - night)
        if lastHour > -5 && (abs(hour - lastHour) > 0.25 && abs(hour - lastHour) < 23.7 || abs(cover - lastCover) > 0.2) { stale = true }
        lastHour = hour
        lastCover = cover
        if !stale {
            step += 1
            if step >= SkyMaps.slices {
                step = 0
                swap(&A, &B)
                swap(&B, &C)
                born = (born.1, born.2, now)
            }
        }
        blend = Float(step) / Float(SkyMaps.slices)
    }
    private struct SkyU { var sun = V4.zero, sunI = V4.zero, moon = V4.zero, cfg = V4.zero, cfg2 = V4.zero, tile = SIMD4<UInt32>.zero }
    private struct EnvU { var ground: V4, cfg: V4 }
    private var still = SkyU()
    /// the camera's white balance: it takes back part of the colour that most of the light has
    var balance: V3 {
        let Y = V3(0.2126, 0.7152, 0.0722), p = sh.contents().bindMemory(to: V4.self, capacity: 9), a: V4 = p[0] * 0.886 + p[1] * 1.02
        var am = simd_max(V3(a.x, a.y, a.z), V3(0, 0, 0)) * 1.4
        am += lightCol * (max(lightDir.y, 0.1) * 0.6)
        am += V3(0.30, 0.21, 0.126) * lights
        am += V3(repeating: 1e-4)
        let l = simd_dot(am, Y), k = 0.42 - 0.16 * night
        let g = V3(pow(l / am.x, k), pow(l / am.y, k), pow(l / am.z, k))
        return g / simd_dot(g, Y)
    }
    /// frames left during which the ambient light is rebuilt whole, after the sky changed at once: the ground bounce is read back from the frame before
    var fresh = 0
    func encode(_ cb: MTLCommandBuffer, _ pass: (String) -> MTLComputeCommandEncoder, time: Float, force: Bool, frame: Int) {
        now = time
        let S = SkyMaps.size
        var ground = V3(0, 0, 0)
        if step == 0 || force || stale {
            still = SkyU(
                sun: V4(sunDir.x, max(sunDir.y, -0.3), sunDir.z, 0), sunI: V4(SkyMaps.sunI, 0), moon: V4(moon, 0),
                cfg: V4(mie, cover, night, time * SkyMaps.wind.x), cfg2: V4(time * SkyMaps.wind.y, hour, veil, lights),
                tile: SIMD4(0, 0, UInt32(S), 0))
        }  // one picture is drawn over many frames, all of it at one moment
        func draw(_ e: MTLComputeCommandEncoder, _ t: MTLTexture, _ i: Int, _ n: Int) {
            still.tile.x = UInt32(i)
            still.tile.y = UInt32(n)
            e.setComputePipelineState(m.compute("skyKernel"))
            e.setTexture(t, index: 0)
            e.setTexture(noise, index: 1)
            e.setBytes(&still, length: MemoryLayout<SkyU>.stride, index: 0)
            e.dispatchThreads(MTLSize(width: S, height: S / n, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        }
        let full = force || stale
        if full { fresh = 5 } else if fresh > 0 { fresh -= 1 }
        let amb = fresh > 0
        do {
            let e = pass("sky")
            if full {
                draw(e, A, 0, 1)
                step = 0
                blend = 0
                stale = false
                born = (time, time, time)
            } else {
                draw(e, C, step, SkyMaps.slices)
            }
            e.endEncoding()
        }
        if full || step == SkyMaps.slices - 1 {
            let b = GPU.need(cb.makeBlitCommandEncoder())
            if full {
                b.copy(from: A, to: B)
                b.copy(from: A, to: C)
                b.generateMipmaps(for: A)
                b.generateMipmaps(for: B)
            } else {
                b.generateMipmaps(for: C)
            }
            b.endEncoding()
        }
        let p = sh.contents().bindMemory(to: V4.self, capacity: 9)
        let am = V3(p[0].x, p[0].y, p[0].z) * 0.886 + V3(p[1].x, p[1].y, p[1].z) * 1.02
        ground =
            (lightCol * max(lightDir.y, 0) * 0.55 + simd_max(am, V3(0, 0, 0)) * 0.7) * V3(0.20, 0.185, 0.165) / .pi + lights
            * V3(0.030, 0.021, 0.013)
        let e = pass("ambient")
        var u = EnvU(ground: V4(ground, 0), cfg: V4(0, blend, 0, 0))
        e.setComputePipelineState(m.compute("envKernel"))
        e.setTexture(A, index: 0)
        e.setTexture(B, index: 1)
        for l in 0..<6 where amb || frame % 12 == l * 2 {
            let s = 128 >> l
            u.cfg = V4(Float(l) / 5, blend, Float(s), 0)
            e.setTexture(envV[l], index: 2)
            e.setBytes(&u, length: 32, index: 0)
            e.dispatchThreads(MTLSize(width: s, height: s, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        }
        if amb || frame % 6 == 1 {
            e.setComputePipelineState(m.compute("shKernel"))
            e.setBytes(&u, length: 32, index: 0)
            e.setBuffer(sh, offset: 0, index: 1)
            e.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        }
        e.endEncoding()
    }
}

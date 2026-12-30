import Metal
import Foundation
import QuartzCore
import AppKit

/// Rehearsals of lost graphics work, in software only: work is not handed in, its results are garbage, or a queue does not answer for a moment. Nothing here makes the chip hang.
enum Drill {
    /// next: what the next picture leaves behind as garbage before it is dropped; todo: how many pieces of one-time work get lost; old: the way out of before, a new queue but the same upscaler; plague: so many upscalers from now on never answer
    static var next = "", todo: [String: Int] = [:], old = false, plague = 0
    /// the rehearsals have begun. Until then, so in all ordinary play, no list is kept and no lock taken here for any picture, and lost is what Metal calls lost
    static var on = false
    static func picture() -> String {
        defer { next = "" }
        return next
    }
    static func eats(_ k: String) -> Bool {
        guard let n = todo[k], n > 0 else { return false }
        todo[k] = n - 1
        return true
    }
    private static var dead: [AnyObject] = [], gates: [MTLSharedEvent] = [], cut = Set<ObjectIdentifier>(), came: [Double] = []
    private static let key = NSLock()
    private static func locked<T>(_ f: () -> T) -> T {
        key.lock()
        defer { key.unlock() }
        return f()
    }
    /// from now on the queue of this upscaler does not answer, as if macOS ignored it
    static func kill(_ s: AnyObject) { locked { dead.append(s) } }
    /// Work for a dead upscaler waits. After 4 s, or at `open`, it ends and counts as cut off, as macOS does it after about 5 s; the chip itself goes on with everything else
    static func stall(_ s: AnyObject, _ cb: MTLCommandBuffer) {
        if !on { return }
        locked {
            if plague > 0 && !dead.contains(where: { $0 === s }) {
                plague -= 1
                dead.append(s)
            }
            if !dead.contains(where: { $0 === s }) { return }
            let e = GPU.need(GPU.dev.makeSharedEvent())
            cb.encodeWaitForEvent(e, value: 1)
            cut.insert(ObjectIdentifier(cb))
            gates.append(e)
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) { e.signaledValue = 1 }
        }
    }
    static func open() {
        locked {
            for e in gates { e.signaledValue = 1 }
            gates = []
            dead = []
            plague = 0
        }
    }
    /// did this piece of work get lost, in earnest or in the rehearsal?
    static func lost(_ c: MTLCommandBuffer) -> Bool {
        let r = on && locked { cut.remove(ObjectIdentifier(c)) != nil }
        return r || c.error != nil
    }
    /// a finished picture has come back; when that was, since the last question
    static func arrived() { if on { locked { if came.count < 9999 { came.append(CACurrentMediaTime()) } } } }
    static func arrivals() -> [Double] {
        locked {
            defer { came = [] }
            return came
        }
    }
    /// Holds a queue up for so many seconds with empty pieces of work, 1.5 s each. More than 5 s brings on the real fault: macOS cuts the upscaler off. Only for `recover hold` and `recover first`, alone on the Mac
    static func hold(_ q: MTLCommandQueue, _ secs: Double) {
        let e = GPU.need(GPU.dev.makeSharedEvent())
        var k = 0.0, v: UInt64 = 0
        while k < secs {
            k += min(1.5, secs - k) + 1e-6
            v += 1
            let n = v, b = GPU.need(q.makeCommandBuffer())
            b.encodeWaitForEvent(e, value: n)
            b.commit()
            DispatchQueue.global().asyncAfter(deadline: .now() + k) { e.signaledValue = n }
        }
    }
    /// memory of the game in MB
    static var memory: Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        return Double(i.phys_footprint) / 1048576
    }
}

extension Renderer {
    /// what the lost picture was to draw is garbage: not a number everywhere, and shadow maps on which everything lies in the shade
    func spoil(_ what: String) {
        let past = ["hz0", "hz1", "hn0", "hn1", "gh0", "gh1", "rh0", "rh1", "vol0", "vol1", "lh0", "lh1"].map { t[$0]! },
            sk: [MTLTexture] = [sky.A, sky.B, sky.C, sky.env]
        var l: [MTLTexture] = []
        switch what {
        case "sky": l = sk
        case "shadows": l = [shadowMap, stillMap]
        case "gathered light": l = past
        case "picture": l = t.values.filter { $0.storageMode != .memoryless } + bloom + bloomU + sk + [shadowMap, stillMap]
        default: break
        }
        if what == "brightness" || what == "picture" {
            memset(meter.contents(), 255, meter.length)
            memset(sky.sh.contents(), 255, 144)
        }
        if l.isEmpty { return }
        let cb = GPU.need(GPU.queue.makeCommandBuffer()), e = GPU.need(cb.makeBlitCommandEncoder()),
            full = l.map { $0.width * $0.height * 8 }.max()! + 65536,
            bad = GPU.need(dev.makeBuffer(length: full, options: .storageModeShared)),
            dark = GPU.need(dev.makeBuffer(length: full, options: .storageModeShared))
        memset(bad.contents(), 255, full)
        memset(dark.contents(), 0, full)
        for x in l {
            let z = x.pixelFormat == .depth32Float, bp = [MTLPixelFormat.r16Float: 2, .rgba16Float: 8, .rgba16Unorm: 8][x.pixelFormat] ?? 4
            for s in 0..<x.arrayLength {
                for m in 0..<x.mipmapLevelCount {
                    let w = max(x.width >> m, 1), h = max(x.height >> m, 1)
                    e.copy(
                        from: z ? dark : bad, sourceOffset: 0, sourceBytesPerRow: w * bp, sourceBytesPerImage: w * bp * h,
                        sourceSize: MTLSize(width: w, height: h, depth: 1), to: x, destinationSlice: s, destinationLevel: m,
                        destinationOrigin: MTLOrigin())
                }
            }
        }
        e.endEncoding()
        guard GPU.submit(cb).wait(timeout: .now() + 30) == .success else { GPU.stop("spoiling picture timed out") }
        if let f = cb.error { print("garbage not laid: \(f)") }
    }
}

/// One view, drawn again and again and compared with what it should look like. Squares of 16 points are compared: noise and grain cancel out in them, anything wrong does not
final class Rehearsal {
    typealias Off = (steps: Float, share: Float)
    let r: Renderer, W: Int, H: Int, nx: Int, ny: Int, x: MTLTexture, aside: MTLTexture, tm: Float, photos: Bool
    var px: [UInt8], ref: [Float] = [], most: Off = (0, 0), bright: Float = 1
    init(photos p: Bool = false) {
        Drill.on = true
        r = SelfTest.r
        let w = r.OW, h = r.OH
        W = w
        H = h
        nx = w / 16
        ny = h / 16
        tm = SelfTest.g.time
        photos = p
        px = [UInt8](repeating: 0, count: w * h * 4)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        x = GPU.need(r.dev.makeTexture(descriptor: d))
        aside = GPU.need(r.dev.makeTexture(descriptor: d))
    }
    /// `away`: into another picture than the one that is looked at, as every picture has its own in the window; for those that are given up
    func draw(_ n: Int = 1, dt: Float = 1 / 60, wait: Bool = true, away: Bool = false) {
        for i in 0..<n {
            autoreleasepool {
                r.render(
                    SelfTest.g.scene, time: tm, dt: dt, hud: SelfTest.noHud ? nil : SelfTest.g.hud, target: away ? aside : x,
                    wait: wait && i == n - 1)
            }
        }
    }
    /// mean of the three colours in every square
    func look() -> [Float] {
        x.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
        var o = [Float](repeating: 0, count: nx * ny * 3)
        px.withUnsafeBufferPointer { p in
            for y in 0..<(ny * 16) {
                for x in 0..<(nx * 16) {
                    let k = (y * W + x) * 4, b = (y / 16 * nx + x / 16) * 3
                    o[b] += Float(p[k])
                    o[b + 1] += Float(p[k + 1])
                    o[b + 2] += Float(p[k + 2])
                }
            }
        }
        return o.map { $0 / 256 }
    }
    /// mean difference in steps of 1/255, and the share of squares that are off by more than 12 steps
    func off(_ a: [Float], _ b: [Float]) -> Off {
        var s: Float = 0, n = 0
        for i in stride(from: 0, to: a.count, by: 3) {
            let e = max(abs(a[i] - b[i]), abs(a[i + 1] - b[i + 1]), abs(a[i + 2] - b[i + 2]))
            s += e
            if e > 12 { n += 1 }
        }
        return (s / Float(a.count / 3), Float(n) / Float(a.count / 3) * 100)
    }
    func photo(_ n: String) {
        let c = CGContext(
            data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        SelfTest.writeJPEG(
            c.makeImage()!, 0.9, SelfTest.out + "/" + n.filter { $0 != ":" }.replacingOccurrences(of: " ", with: "_") + ".jpg")
    }
    /// lets the light settle, keeps this picture as the right one and measures how much it moves by itself
    func learn() {
        r.losses = []
        r.reset = true
        r.sky.stale = true
        draw(14, dt: 0.4)
        draw(90)
        ref = look()
        if photos { photo("right") }
        draw(40)
        let c = off(look(), ref)
        most = (max(c.steps * 1.5, 1.2), c.share + 0.6)
        bright = ref.reduce(0, +)
        SelfTest.log(String(format: "untouched: off by %.2f steps, %.2f%% of the squares", c.steps, c.share))
    }
    /// The picture must be right again within a second, and none on the way there may flash or go dark
    func heals(_ name: String, since: Double = CACurrentMediaTime(), late: Double = 0, softer: Float = 1) {
        var n = 0, good = 0, at = 0, when = 0.0, one: Off = (0, 0), last = one, top: Float = 0, low: Float = 9
        while n < 100 && good < 6 && CACurrentMediaTime() - since < 12 + late {
            draw()
            n += 1
            let l = look(), m = l.reduce(0, +) / bright
            top = max(top, m)
            low = min(low, m)
            last = off(l, ref)
            if n == 1 {
                one = last
                if photos { photo("first " + name) }
            }
            if last.steps <= most.steps * softer && last.share <= most.share * softer {
                if good == 0 {
                    at = n
                    when = CACurrentMediaTime() - since
                }
                good += 1
            } else {
                good = 0
            }
        }
        let calm = top < 1.12 && low > 0.88
        SelfTest.check(
            good >= 6 && at <= 60 && when < 1.5 + late && calm,
            "\(name): "
                + (good >= 6 ? String(format: "right again after %d pictures, %.2f s", at, when) : "still wrong after \(n) pictures")
                + (calm ? "" : ", FLASH")
                + String(
                    format: " (first one off by %.1f steps, %.0f%% of the squares; last one %.2f, %.2f%%; brightness %.2f to %.2f)",
                    one.steps, one.share, last.steps, last.share, low, top))
    }
    /// what a lost picture was to draw is garbage, and the two pictures behind it have used it when the loss is noticed
    func lose(_ what: String, _ name: String) {
        r.losses = []
        let t = CACurrentMediaTime()
        r.spoil(what)
        draw(2)
        GPU.lose(GPU.age)
        heals(name, since: t)
    }
    /// Plays for so many seconds without waiting for the pictures: when did none come for longer than 0.3 s?
    func watch(_ secs: Double, _ go: () -> Void) -> (text: String, longest: Double, sum: Double) {
        draw(5)
        _ = Drill.arrivals()
        let t = CACurrentMediaTime()
        go()
        while CACurrentMediaTime() - t < secs {
            draw(1, wait: false)
            usleep(8000)
        }
        var last = t, l: [String] = [], top = 0.0, sum = 0.0
        for z in Drill.arrivals() + [CACurrentMediaTime()] {
            if z - last > 0.3 {
                l.append(String(format: "%.1f-%.1f", last - t, z - t))
                sum += z - last
            }
            top = max(top, z - last)
            last = z
        }
        return (l.isEmpty ? "never" : l.joined(separator: ", "), top, sum)
    }
}

extension SelfTest {
    static func stage(_ hour: Float, _ secs: Float, _ size: Int) {
        g.sky.hour = hour
        put(g.walkSpot(V2(-60, 125)), 1.5)
        sim(secs)
        g.hud.size = CGSize(width: 1280, height: 800)
        g.sky.weather(wet: g.wet, rain: g.rain)
        g.atmosphere(0)
        r.resize(size, size * 5 / 8, sharp)
    }
    /// The short form of `recover`, run after `walk`: whoever changes the drawing code or merges into it learns at once that a lost picture does not heal any more
    static func mend() {
        let start = CACurrentMediaTime()
        defer { log(String(format: "healing checked in %.1f s", CACurrentMediaTime() - start)) }
        let kept = Drill.arrivals().count
        check(kept == 0, "ordinary play keeps no list of its finished pictures: \(kept) in it")
        g.fixedRain = 0
        stage(17.6, 0.2, 960)
        let v = Rehearsal()
        v.learn()
        v.lose("picture", "a picture is lost and everything it was to draw is garbage")
        v.lose("shadows", "the same with the shadows alone")
        r.losses = []
        let a = v.watch(1.6) {
            Drill.plague = 1
            if let s = r.scaler { Drill.kill(s) }
        }
        check(a.longest > 0.3 && a.longest < 1.2, String(format: "two upscalers in a row never answer: no picture for %.2f s", a.longest))
        v.heals("the game enlarges the picture itself", softer: 2.5)
        Drill.open()
        r.losses = []
    }
    static func returns() {
        let first = DispatchGroup(), freed = DispatchSemaphore(value: 0)
        first.enter()
        let missed = !GPU.arrived(first, by: .now()) { freed.signal() } && freed.wait(timeout: .now()) == .timedOut
        first.leave()
        check(
            missed && freed.wait(timeout: .now() + 1) == .success && GPU.arrived(first, by: .now()) {},
            "the first half, given up, keeps its place until it comes back")
        var f = GPU.Flights()
        check(f.abandon(0, 2) && f.abandon(1, 1) && !f.abandon(2, 1), "at most two old sets of targets")
        check(
            f.finish(2, 2, 1, 12, false) && !f.finish(0, 2, 99, 800, true) && f.pending?.light == 1 && f.pending?.ms == 12
                && f.pending?.slow == false, "a late picture cannot change the light or the timing")
        check(
            !f.abandon(2, 1) && !f.finish(0, 2, 0, nil, false) && f.abandon(2, 1) && f.pending == nil,
            "only the last return frees a set, and a fresh start forgets pending measurements")
    }
    /// Every kind of graphics work is lost once: the picture must be right again within a second, however often it happens, and the memory must not grow. `full`: with pictures and pauses; `long`: many more in a row; `night`: with the lamps lit, in rain, at every step of the sky's rhythm; `dead`: upscaler after upscaler never answers; `late`: pictures that were given up are drawn after all, sixteen times.
    /// `old`: with the way out of before, which must fail. `blind`: the same garbage without the healing, to see what the test can see (the tracing scene is not among it: it is built anew for every picture). `first`, `hold`: the real fault, before the first picture and in the middle; never with others at the chip
    static func recover(_ how: String) {
        returns()
        Drill.old = how == "old"
        if how == "first" { Drill.hold(GPU.queue, 6.5) }
        let dark = how == "night", start = CACurrentMediaTime()
        begin()
        if dark {
            g.fixedRain = 1
            g.missions.lines = []
            noHud = true
        }
        stage(dark ? 22.5 : 17.6, dark ? 1.6 : 0.5, big)
        if !how.isEmpty { shot("a_before") }
        if how == "first" {
            check(GPU.fixes == 0, "the first picture was held up for 6.5 s and nothing was cut off (\(GPU.fixes) fresh starts)")
        }
        g.hud.update(0.0001)
        let v = Rehearsal(photos: !how.isEmpty)
        v.learn()
        defer { log(String(format: "test took %.1f s", CACurrentMediaTime() - start)) }
        if how == "hold" {
            let f0 = GPU.fixes, t0 = CACurrentMediaTime()
            Drill.hold(GPU.queue, 6.5)
            v.draw(2, wait: false)
            v.heals("the real fault: upscaler cut off by macOS", since: t0, late: r.patience)
            while CACurrentMediaTime() - t0 < 14 {
                v.draw()
                usleep(5000)
            }
            log("fresh starts: \(GPU.fixes - f0)")
            r.losses = []
            v.heals("the same, 14 s later")
            shot("b_after")
            return
        }
        /// pictures of another place, given up there, reach the chip much later
        func late(_ rounds: Int) {
            let c = g.scene.cam, home = (c.pos, c.look),
                far = (v3(V2(-800, -505), City.ground(V2(-800, -505)) + 1.7), v3(V2(-700, -480), City.ground(V2(-800, -505)) + 2)),
                old = (v.ref, v.most, v.bright)
            func go(_ p: (V3, V3)) {
                c.pos = p.0
                c.look = p.1
                g.scene.cut = true
            }
            go(far)
            v.learn()
            var calm: Rehearsal.Off = (0, 0), top = calm, l = "", more = 0.0
            // by turns: their upscaler was dead, so only their end is missing; or their queue was held up for 2 s (too short for macOS to cut anything off), so all of their work runs in the middle of new pictures
            for k in 0..<rounds {
                let held = k % 2 == 1
                go(home)
                v.draw(30)
                r.losses = []
                let t = CACurrentMediaTime(), m0 = Drill.memory
                if held {
                    r.patience = 0.4
                    Drill.hold(GPU.queue, 2)
                } else if let s = r.scaler {
                    Drill.kill(s)
                }
                v.draw(2, wait: false, away: true)
                go(far)
                v.draw(held ? 40 : 60)
                r.patience = 2.5
                more = max(more, Drill.memory - m0)
                let c = v.off(v.look(), v.ref), late = CACurrentMediaTime() - t > 2
                if c.steps > calm.steps { calm = c }
                Drill.open()
                var n = 0, m: Float = 0
                while n < 8 || held && CACurrentMediaTime() - t < 2.6 {
                    v.draw()
                    n += 1
                    let o = v.off(v.look(), v.ref)
                    m = max(m, o.steps)
                    if o.steps > top.steps {
                        top = o
                        v.photo("late")
                    }
                }
                l += String(format: held ? (late ? " (missed)" : " held %.1f") : " %.1f", m)
            }
            check(
                top.steps < calm.steps + 1 && top.share < calm.share + 1,
                String(
                    format:
                        "pictures given up at another place arrive late and leave no trace: before %.2f steps, at most %.2f, %.2f%% of the squares, up to %.0f MB more while they are out",
                    calm.steps, top.steps, top.share, more) + l)
            go(home)
            v.draw(90)
            (v.ref, v.most, v.bright) = old
        }
        if how == "late" {
            late(16)
            if r.scaler != nil {
                usleep(550_000)
                Drill.hold(GPU.queue, 2)
                let t = CACurrentMediaTime()
                v.draw(wait: false, away: true)
                check(GPU.lost && CACurrentMediaTime() - t < 1, "the first half of a careful picture is given up")
                v.heals("lost before the upscaler", since: t)
            }
            return
        }
        let kinds = ["sky", "shadows", "gathered light", "brightness", "picture"]
        if dark {
            for k in 0..<6 {
                r.losses = []
                while Int(r.frame) % 6 != k { v.draw() }
                v.lose("sky", "night, sky lost at step \(k)")
            }
            for k in kinds.dropFirst() { v.lose(k, "night, lost and noticed two pictures later: " + k) }
            return
        }
        if how == "dead" {
            func dead(_ n: Int, _ secs: Double) {
                r.losses = []
                r.rest = 2
                let a = v.watch(secs) {
                    Drill.plague = n
                    if let s = r.scaler {
                        Drill.kill(s)
                        Drill.plague = n - 1
                    }
                }
                check(
                    a.longest < 1 && a.sum < secs * 0.05 + 1,
                    String(format: "%d upscalers in a row that never answer, %.0f s watched: no picture during ", n, secs) + a.text
                        + String(format: " (%.1f s in all)", a.sum))
                Drill.open()
                r.losses = []
                r.patience = 2.5
                let t = CACurrentMediaTime()
                while r.scaler == nil && CACurrentMediaTime() - t < 45 {
                    v.draw(1, wait: false)
                    usleep(8000)
                }
                check(r.scaler != nil, String(format: "after %.1f s an upscaler that answers is found", CACurrentMediaTime() - t))
                v.draw(30)
            }
            dead(1, 4)
            dead(2, 6)
            dead(3, 9)
            dead(60, 20)
            v.heals("after all that")
            return
        }
        if how == "blind" {
            for k in kinds {
                v.draw(20)
                r.spoil(k)
                v.draw()
                let a = v.off(v.look(), v.ref)
                v.photo("unhealed " + k)
                v.draw(29)
                let b = v.off(v.look(), v.ref)
                v.draw(60)
                let c = v.off(v.look(), v.ref), stays = c.steps > v.most.steps || c.share > v.most.share
                log(
                    String(format: "not healed, %@: %.1f steps off, after 30 pictures %.1f, after 90 %.1f: ", k, a.steps, b.steps, c.steps)
                        + (stays ? "stays" : "goes away by itself"))
                if k == "sky" || k == "picture" { check(stays, "the test sees damage: " + k) }
                r.losses = []
                GPU.lose(GPU.age)
                v.draw(400)
            }
            return
        }
        // a picture that never gets to the chip; then garbage that the two pictures behind the lost one have already used when the loss is reported
        if !Drill.old {
            r.losses = []
            Drill.next = "picture"
            let t = CACurrentMediaTime()
            v.draw()
            v.heals("lost: picture", since: t)
            for k in kinds { v.lose(k, "lost and noticed two pictures later: " + k) }
            v.draw(270)
            v.heals("two rounds of the clouds later")
        }
        // the upscaler does not answer any more: only a new one helps
        r.losses = []
        if let s = r.scaler {
            let t = CACurrentMediaTime()
            Drill.kill(s)
            v.draw(2, wait: false)
            v.heals("lost: queue of the upscaler", since: t)
            if Drill.old { return }
            let a = GPU.age
            Drill.open()
            usleep(100_000)
            r.losses = []
            v.heals("late answers from before")
            check(GPU.age == a, "they do not count as a new loss")
        }
        // The queue inside the upscaler really stands still, not only our wait for it: our old queue is held up for 3 s, which is too short for macOS to cut anything off, and the first fresh start keeps the upscaler that waits for it
        if !how.isEmpty {
            r.losses = []
            r.patience = 1
            let f = GPU.fixes
            let a = v.watch(3.5) {
                Drill.old = true
                Drill.hold(GPU.queue, 3)
                while GPU.fixes == f { v.draw(1, wait: false) }
                Drill.old = false
            }
            r.patience = 2.5
            check(
                GPU.fixes == f + 2 && a.longest < 2.2,
                String(
                    format:
                        "the queue inside the upscaler stands still: no picture for %.2f s, 1 s of it until the queue before is given up, %d fresh starts",
                    a.longest, GPU.fixes - f))
            while r.scaler == nil { v.draw() }
            r.losses = []
            v.heals("after that")
        }
        if !how.isEmpty { late(4) }
        // twelve upscalers die one after the other
        if !how.isEmpty {
            for _ in 0..<12 {
                r.losses = []
                if let s = r.scaler { Drill.kill(s) }
                r.patience = 0.3
                v.draw(2, wait: false)
                v.draw(9)
                Drill.open()
            }
            r.losses = []
            r.patience = 2.5
            v.heals("12 upscalers dead one after the other")
        }
        // one after the other
        v.draw(30)
        usleep(400_000)
        let m0 = Drill.memory
        r.rest = 0.7
        r.losses = []
        let row = how == "long" ? 120 : 12, t1 = CACurrentMediaTime()
        for i in 0..<row {
            if i < row - 9 { r.losses = [] }
            Drill.next = "picture"
            v.draw()
        }
        log(String(format: "%d lost in a row in %.2f s", row, CACurrentMediaTime() - t1))
        v.draw()
        check(r.scaler == nil, "after so many the game enlarges the picture itself")
        v.heals("\(row) lost in a row", softer: 1.8)
        if !how.isEmpty { shot("c_plain") }
        while r.scaler == nil && CACurrentMediaTime() - t1 < 60 {
            usleep(50_000)
            v.draw()
        }
        v.heals("the upscaler of the system is back")
        v.draw(30)
        usleep(400_000)
        let m1 = Drill.memory
        // under 100: measured after 12, 120 and 360 in a row it was 28, 74 and 49, so it does not grow with their number
        check(m1 - m0 < 100, String(format: "memory before %.0f MB, after %.0f MB", m0, m1))
        r.losses = []
        // work done once at the start
        func bytes(_ t: UInt32) -> Data { r.mats.image(t).dataProvider!.data! as Data }
        let one = bytes(r.mats.noise(256))
        Drill.todo["once"] = 2
        let two = bytes(r.mats.noise(256))
        check(one == two && Set(two).count > 50 && Drill.todo["once"] == 0, "lost twice: a surface painted at the start is painted again")
        let q = Geo(standIn: g.city.world.chunks[0]), z = Geo(standIn: g.city.world.chunks[0])
        Drill.todo["structure"] = 2
        Drill.todo["packing"] = 1
        r.traceable([q])
        check(q.blas != nil && Drill.todo["packing"] == 0, "lost during construction and packing: a tracing structure is made again")
        Drill.todo["structure"] = 5
        r.traceable([z])
        check(z.blas == nil && Drill.todo["structure"] == 0, "one that cannot be made is left out")
        if !how.isEmpty {
            for _ in 0..<240 where z.blas == nil { v.draw() }
            check(z.blas != nil, "and made later")
        }
        v.heals("after all that")
        if !how.isEmpty { shot("b_after") }
    }
}

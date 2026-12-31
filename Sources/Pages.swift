import Metal
import Foundation

/// Memory on the graphics chip that can be given back: fixed pages cut into parts, beside the store of the small map that only grows. A part goes back when its lease is let go;
/// whoever holds leases keeps them until no picture on its way uses them any more. A page without parts is returned to the system.
final class Pages {
    static let shared = Pages()
    /// From `large` on, a part gets a page of its own, which goes back to the system together with it. On a long drive parts that share pages leave holes in them:
    /// 120 MB when only those over 3 MB had their own, 15 MB like this
    static let size = 4 << 20, large = 256 << 10
    private final class Page {
        let buf: MTLBuffer
        var holes: [(at: Int, n: Int)]
        init(_ b: MTLBuffer) {
            buf = b
            holes = [(0, b.length)]
        }
        var empty: Bool { holes.count == 1 && holes[0].n == buf.length }
        /// bytes that nobody uses
        var free: Int { holes.reduce(0) { $0 + $1.n } }
    }
    private var pages: [Page] = []
    private let lock = NSLock()
    private(set) var used = 0, peak = 0
    /// all pages that hold something, for telling the chip what it may read
    var buffers: [MTLBuffer] {
        lock.lock()
        defer { lock.unlock() }
        return pages.map(\.buf)
    }
    var held: Int {
        lock.lock()
        defer { lock.unlock() }
        return pages.reduce(0) { $0 + $1.buf.length }
    }

    func store(_ p: UnsafeRawBufferPointer) -> Lease {
        let l = take(max(p.count, 4))
        if let b = p.baseAddress { memcpy(l.buf.contents() + l.at, b, p.count) }
        return l
    }
    func take(_ n: Int) -> Lease {
        lock.lock()
        defer { lock.unlock() }
        let n = (n + 255) & ~255
        used += n
        peak = max(peak, used)
        // The fullest page that has room, and in it the tightest hole. So the emptier pages run dry in time and can be given back,
        // instead of each one staying for a few leftovers.
        var best: (Int, Int, Int)? = nil, least = Int.max
        if n < Pages.large {
            for (i, q) in pages.enumerated() {
                let free = q.free
                if free < n || free >= least { continue }
                guard let j = q.holes.indices.filter({ q.holes[$0].n >= n }).min(by: { q.holes[$0].n < q.holes[$1].n }) else { continue }
                best = (i, j, q.holes[j].n)
                least = free
            }
        }
        if best == nil {
            let b = GPU.need(GPU.dev.makeBuffer(length: n < Pages.large ? Pages.size : n, options: .storageModeShared))
            b.label = "town"
            pages.append(Page(b))
            best = (pages.count - 1, 0, b.length)
        }
        let q = pages[best!.0], h = q.holes[best!.1]
        if h.n == n { q.holes.remove(at: best!.1) } else { q.holes[best!.1] = (h.at + n, h.n - n) }
        return Lease(q.buf, h.at, n)
    }
    fileprivate func give(_ l: Lease) {
        lock.lock()
        defer { lock.unlock() }
        guard let i = pages.firstIndex(where: { $0.buf === l.buf }) else { return }
        let q = pages[i]
        used -= l.n
        var k = 0
        while k < q.holes.count && q.holes[k].at < l.at { k += 1 }
        q.holes.insert((l.at, l.n), at: k)
        if k + 1 < q.holes.count && q.holes[k].at + q.holes[k].n == q.holes[k + 1].at {
            q.holes[k].n += q.holes[k + 1].n
            q.holes.remove(at: k + 1)
        }
        if k > 0 && q.holes[k - 1].at + q.holes[k - 1].n == q.holes[k].at {
            q.holes[k - 1].n += q.holes[k].n
            q.holes.remove(at: k)
        }
        if q.empty && (q.buf.length != Pages.size || pages.filter({ $0.empty }).count > 2) { pages.remove(at: i) }
    }  // two empty pages stay at hand
}
final class Lease {
    let buf: MTLBuffer, at: Int, n: Int
    fileprivate init(_ b: MTLBuffer, _ a: Int, _ c: Int) {
        buf = b
        at = a
        n = c
    }
    deinit { Pages.shared.give(self) }
}

/// A build beside a picture makes that picture longer, now and then by half. So builds wait in line for the gap after a picture: the first starts when one has come back,
/// each other when the build before it is done. Without a picture on its way, as after a jump, nothing waits
final class Gap {
    private let lock = NSLock()
    private var line: [() -> Void] = [], pictures = 0, going = 0
    /// starts the next job if the chip has nothing else to do, or if this is the gap
    private func start(gap: Bool = false, _ change: () -> Void) {
        lock.lock()
        change()
        let job = going == 0 && (gap || pictures == 0) && !line.isEmpty ? line.removeFirst() : nil
        if job != nil { going += 1 }
        lock.unlock()
        job?()
    }
    func hand(_ job: @escaping () -> Void) { start { line.append(job) } }
    func jobDone() { start { going = max(going - 1, 0) } }
    func pictureLeaves() { start { pictures += 1 } }
    func pictureReturns() { start(gap: true) { pictures = max(pictures - 1, 0) } }
    /// the chip was started anew: what was on its way may never come back, and nothing must wait for it
    func startAnew() { start { (pictures, going) = (0, 0) } }
}

/// Builds what ray tracing needs for pieces of the town on a queue of its own, then packs it tightly. Nobody waits for it.
final class Tracer {
    static let shared = Tracer()
    private let queue = GPU.need(GPU.dev.makeCommandQueue())
    private let lock = NSLock()
    private var sum = 0, under = 0
    var bytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return sum
    }
    /// how many builds are on the chip right now
    var busy: Int {
        lock.lock()
        defer { lock.unlock() }
        return under
    }
    let gap = Gap()
    private func hand(_ cb: MTLCommandBuffer) {
        cb.addCompletedHandler { [gap] _ in gap.jobDone() }
        gap.hand { cb.commit() }
    }
    private func turn(_ n: Int) {
        lock.lock()
        under += n
        lock.unlock()
    }
    func count(_ n: Int) {
        lock.lock()
        sum += n
        lock.unlock()
    }
    /// `done` is called on some other thread, with one structure for every mesh, or nothing if the chip refused
    func build(_ list: [Geo], done: @escaping ([MTLAccelerationStructure]?) -> Void) {
        let dev = GPU.dev
        var made: [MTLAccelerationStructure] = []
        guard let cb = queue.makeCommandBuffer(), let e = cb.makeAccelerationStructureCommandEncoder(),
            let sizes = dev.makeBuffer(length: max(4 * list.count, 4), options: .storageModeShared)
        else { return done(nil) }
        for (i, g) in list.enumerated() {
            let d = MTLAccelerationStructureTriangleGeometryDescriptor()
            d.vertexBuffer = g.vb
            d.vertexBufferOffset = g.vo
            d.vertexStride = 32
            d.vertexFormat = .float3
            d.indexBuffer = g.ib
            d.indexBufferOffset = g.io
            d.indexType = g.kind
            d.triangleCount = (g.opaque.count + g.extra.count) / 3
            d.opaque = true
            let p = MTLPrimitiveAccelerationStructureDescriptor()
            p.geometryDescriptors = [d]
            let s = dev.accelerationStructureSizes(descriptor: p)
            guard let a = dev.makeAccelerationStructure(size: s.accelerationStructureSize),
                let sc = dev.makeBuffer(length: max(s.buildScratchBufferSize, 256), options: .storageModePrivate)
            else {
                e.endEncoding()
                return done(nil)
            }
            e.build(accelerationStructure: a, descriptor: p, scratchBuffer: sc, scratchBufferOffset: 0)
            e.writeCompactedSize(accelerationStructure: a, buffer: sizes, offset: i * 4)
            made.append(a)
        }
        turn(1)
        e.endEncoding()
        cb.addCompletedHandler { [queue, self] c in
            defer { turn(-1) }
            if c.error != nil { return done(nil) }
            let n = sizes.contents().bindMemory(to: UInt32.self, capacity: made.count)
            guard let c2 = queue.makeCommandBuffer(), let e2 = c2.makeAccelerationStructureCommandEncoder() else { return done(made) }
            var small: [MTLAccelerationStructure] = []
            for (i, a) in made.enumerated() {
                guard let b = dev.makeAccelerationStructure(size: Int(n[i])) else {
                    e2.endEncoding()
                    return done(made)
                }
                e2.copyAndCompact(sourceAccelerationStructure: a, destinationAccelerationStructure: b)
                small.append(b)
            }
            e2.endEncoding()
            turn(1)
            c2.addCompletedHandler { [self] q in
                turn(-1)
                done(q.error == nil ? small : made)
            }
            hand(c2)
        }
        hand(cb)
    }
}

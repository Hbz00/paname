import Foundation
import Metal
import simd

/// A repeated object (lamp, tree, window bay...) with cheaper versions for the distance. `soft`: the last part of each distance over which one version melts into the next, `shade`: the finest version used for shadows
struct Model {
    // cast: steps by which its shadow is simpler than its picture
    var lods: [Geo], dist: [Float], shadow: Float = 120, trace: Geo? = nil, soft: Float = 0, shade = 0, cast = 0
    var radius: Float { lods[0].radius + simd_length(lods[0].center) }
}
struct Placed { var model: Int, inst: SInst, p: V3, r: Float }
struct Run { var model: Int, first: Int, count: Int }
/// One building: a drawn facade for the distance, real windows, balconies and mouldings close up.
struct Bld {
    /// From here a point of the picture covers about half a metre. Triangles less than `sliver` high cover less than a quarter of a point, hardly ever hit its middle and are left out.
    static let away: Float = 400, sliver: Float = 0.1
    // lean: `far` without what is too thin to be seen from Bld.away metres; own: where the runs count from, when not in the store of its world; open: one sees out between the piers of a covered walk
    var center: V3, radius: Float, chunk: Int, far: Range<Int>, runs: [Run], a: V2, b: V2, top: Float, hi: Float,
        own: UnsafePointer<SInst>? = nil, painted: Range<Int>? = nil, open = false, lean: Range<Int>? = nil
}

final class World {
    var shops: [ShopFloor] = []
    /// lit: what only light and mirrors know, never drawn itself
    var models: [Model] = [], chunks: [Geo] = [], lit: [Geo] = [], details: [Geo] = [], blds: [Bld] = [], bldCells: [[Int]] = [],
        bldBounds: [(V3, Float)] = []
    var insts: UnsafeMutableBufferPointer<SInst> = .allocate(capacity: 1), cells: [(V3, Float, [Placed])] = []
    /// a piece of a larger town counts from its own corner. origin: that corner; shift: the corner seen from the drawing origin; first: the instance that moves its fixed geometry there; bound: everything in it
    var origin = V3(0, 0, 0), shift = V3(0, 0, 0), first = 0, bound: (V3, Float)? = nil
    static let near: Float = 150, fade: Float = 14  // where drawn facades take over from modelled ones
    static var names: [String] = []  // for tests: file and line where each model was made
    private static let gate = NSLock()
    deinit { insts.deallocate() }
    func add(_ m: Model, _ f: String = #fileID, _ l: Int = #line) -> Int {
        World.gate.lock()
        defer { World.gate.unlock() }
        World.names.append("\(f.split(separator: "/").last!.dropLast(6)):\(l)")
        models.append(m)
        return models.count - 1
    }
    func finish(_ all: [SInst], _ placed: [Placed]) {
        insts.deallocate()
        insts = .allocate(capacity: max(all.count, 1))
        _ = insts.initialize(from: all)
        var g: [Int: [Placed]] = [:]
        for p in placed { g[City.key(V2(p.p.x, p.p.z), 60), default: []].append(p) }
        cells = g.values.map { a in
            var lo = a[0].p, hi = a[0].p
            for q in a {
                lo = simd_min(lo, q.p - q.r)
                hi = simd_max(hi, q.p + q.r)
            }
            var a = a
            a.trim()
            return ((lo + hi) * 0.5, simd_distance(lo, hi) * 0.5, a)
        }
        var h: [Int: [Int]] = [:]
        for (i, b) in blds.enumerated() { h[City.key(V2(b.center.x, b.center.z), 90), default: []].append(i) }
        for v in h.values {
            var lo = blds[v[0]].center, hi = lo
            for i in v {
                lo = simd_min(lo, blds[i].center - blds[i].radius)
                hi = simd_max(hi, blds[i].center + blds[i].radius)
            }
            bldCells.append(v)
            bldBounds.append(((lo + hi) * 0.5, simd_distance(lo, hi) * 0.5))
        }
    }
}

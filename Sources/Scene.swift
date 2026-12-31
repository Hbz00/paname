import Metal
import simd
import Foundation

/// Every surface in the game. Raw values index the material table on the GPU.
enum M: Int, CaseIterable {
    case asphalt, pave, sidewalk, facadeH, facadeF, shop, slate, zinc, plain, iron, grass, sand
    case leaf, mark, rail, lamp, glassWin, gold, poster
    case ashlar, plaster, window, shopWin, wood, boards, bark, quay, curb, tile, water, soil, cloth, sign, flat, chrome
    case paint, rubber, tyre, glass, head, tail, lens, decal, skin, hair, knit, denim, leather, marker, beam, glowCard, signal, facadeM,
        canvas, seat, alloy, vitrail, dressed, slat, trim, plate
    case foliage, blade, limb, rind  // pictures of leafy shoots, single leaves, bark of plane trees and of limes
    case road, foot, slabs, sett, kerb, stencil, stain, print, vinyl  // streets and pavements, see Ground.swift
    // shop and house window glass, brickwork, things to eat, printed paper in shops, dull cloth and card without weave, bread and pastry
    case pane, brick, food, wares, felt, crust, gallery, prints
    case bars  // garden fences from afar: how much of a pixel the bars fill
    case clipped, gravel, palmate, chestnutBark
    case paleBrick  // cream coloured brick: red brick painted pale would turn its mortar green
    static let count = Town.wanted ? (TownGarden.available ? M.allCases.count : M.clipped.rawValue) : M.bars.rawValue
    /// What only the small map has: its own pavements and quays, and the goods of shops one can walk into. Paris leaves their pictures out.
    /// Whoever brings one of them to Paris takes it off this list; `town memory` tells if it was forgotten
    static let elsewhere: Set<M> = [.pave, .sidewalk, .quay, .wares, .prints, .crust, .food]
    /// what measured walls are made of
    static let masonry = Set([M.plain, .ashlar, .plaster, .brick, .paleBrick].map(\.rawValue))
    static let cutouts: Set<M> = [.leaf, .rail, .stain, .stencil, .foliage, .blade, .bars, .clipped, .palmate],
        blends: Set<M> = [.glass, .marker, .beam, .glowCard, .pane]
}

struct Vtx {
    var px: Float, py: Float, pz: Float
    var nx: Float, ny: Float, nz: Float
    var u: Float, v: Float
    var r: Float, g: Float, b: Float, a: Float  // a = baked occlusion
    var wind: Float = 0, tint: Float = 0
    var dirt: Float = 0, lamp: Float = 0  // soot and streaks on a wall; lamplight arriving at something indoors (0 = outdoors)
}
struct PV { var px: Float, py: Float, pz: Float, n: UInt32, u: Float, v: Float, c: UInt32, aux: UInt32 }
struct SInst {
    var r0: V4, r1: V4, r2: V4, tint: V4
    static func at(_ p: V3, yaw: Float = 0, scale: V3 = V3(1, 1, 1), tint: V3 = V3(1, 1, 1), seed: Float = 0) -> SInst {
        let c = cos(yaw), s = sin(yaw)
        return SInst(
            r0: V4(c * scale.x, 0, s * scale.z, p.x), r1: V4(0, scale.y, 0, p.y), r2: V4(-s * scale.x, 0, c * scale.z, p.z),
            tint: V4(tint, seed))
    }
    /// columns are the images of x, y, z
    static func axes(_ x: V3, _ y: V3, _ z: V3, _ p: V3, tint: V3, seed: Float) -> SInst {
        SInst(r0: V4(x.x, y.x, z.x, p.x), r1: V4(x.y, y.y, z.y, p.y), r2: V4(x.z, y.z, z.z, p.z), tint: V4(tint, seed))
    }
    var pos: V3 { V3(r0.w, r1.w, r2.w) }
}
struct DInst {
    var r0 = V4.zero, r1 = V4.zero, r2 = V4.zero, p0 = V4.zero, p1 = V4.zero, p2 = V4.zero, tint = V4.zero, ids = SIMD4<UInt32>.zero
}
struct GLight {
    var pos: V4, col: V4, dir: V4 = .zero, ext: V4 = .zero
    static func point(_ p: V3, _ r: Float, _ c: V3) -> GLight { GLight(pos: V4(p, r), col: V4(c, 0)) }
    static func spot(_ p: V3, _ r: Float, _ c: V3, _ d: V3, inner: Float, outer: Float) -> GLight {
        GLight(pos: V4(p, r), col: V4(c, 1), dir: V4(d, cos(outer)), ext: V4(cos(inner), 0, 0, 0))
    }
    /// light from a window: only what lies before it, no streak on wet ground
    static func pane(_ p: V3, _ r: Float, _ c: V3, _ d: V3) -> GLight {
        GLight(pos: V4(p, r), col: V4(c, 3), dir: V4(d, 0), ext: V4(0, 1, 0, 0))
    }
    /// a pair of vehicle lamps `apart` metres left and right of `p`: dipped headlamps, or tail lamps when `back`
    static func pair(_ p: V3, _ r: Float, _ c: V3, _ d: V3, apart: Float, back: Bool) -> GLight {
        GLight(pos: V4(p, r), col: V4(c, back ? 0 : 1), dir: V4(d, 0), ext: V4(1, 0, apart, 0))
    }
}
struct GMaterial {
    var alb: UInt32 = 0, nrm: UInt32 = 0, emi: UInt32 = 0, flags: UInt32 = 0, scale: Float = 1, rough: Float = 0.5, metal: Float = 0,
        nstr: Float = 1, coat: Float = 0, sss: Float = 0, relief: Float = 0, emis: Float = 0
}

/// Device, queue and one growing store for all vertices and indices, so ray tracing can reach any triangle by address.
enum GPU {
    static let dev = need(MTLCreateSystemDefaultDevice())
    static var queue = need(dev.makeCommandQueue())
    static var arenas: [MTLBuffer] = [], stored = 0
    private static var used: [Int] = []
    private static let lock = NSLock()
    static var space: (Int, Int) {
        lock.lock()
        defer { lock.unlock() }
        return (stored, arenas.count)
    }
    static func store(_ p: UnsafeRawPointer, _ n: Int) -> (MTLBuffer, Int) {
        let (b, o) = room(n)
        memcpy(b.contents() + o, p, n)
        return (b, o)
    }
    /// a free place in the store, to be written by the caller
    static func room(_ n: Int) -> (MTLBuffer, Int) {
        lock.lock()
        defer { lock.unlock() }
        let need = (n + 255) & ~255
        // the first store with room, so that no store keeps an empty end
        var k = arenas.indices.first { used[$0] + need <= arenas[$0].length } ?? -1
        if k < 0 {
            k = arenas.count
            arenas.append(GPU.need(dev.makeBuffer(length: max(16 << 20, need), options: .storageModeShared)))
            arenas[k].label = "geometry"
            used.append(0)
        }
        let b = arenas[k], o = used[k]
        used[k] += need
        stored += need
        return (b, o)
    }
    /// store of its own, given back as soon as nothing shows it any more. Rays cannot reach it
    static func alone(_ n: Int) -> (MTLBuffer, Int) { (need(dev.makeBuffer(length: n, options: .storageModeShared)), 0) }
}

/// Many copies of one small model that share its faces: a note for each (`GStand`) and two bytes of light for every corner of every copy.
struct Stock {
    // deep: how far behind the glass each piece begins, in rising order
    var geo: Geo, notes: (MTLBuffer, Int), light: (MTLBuffer, Int), n: Int, show: UInt8 = 0, half: Float = 0, deep: [Float] = []
    /// how many pieces, counted from the glass, can be seen by an eye `out` in front of the shop and `side` past the end of its front: the line through the near end of the window reaches the far wall no deeper than this
    func seen(_ out: Float, _ side: Float) -> Int {
        // show: 1 only close by, 2 only from further away; half: half the width of the shop
        if side < 0.05 { return n }
        let d = out <= 0 ? 0 : 2 * half * out / side
        var a = 0, b = n
        while a < b {
            let m = (a + b) / 2
            if deep[m] <= d { a = m + 1 } else { b = m }
        }
        return a
    }
}

final class Geo {
    private static var count = 0
    private static let lock = NSLock()
    static func nextID() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
    let gid: Int
    private(set) var version: Int, vb: MTLBuffer, vo: Int, ib: MTLBuffer, io: Int, vn: Int
    var counters: [V4] = []
    var rasterOnly = 0
    var opaque = 0..<0, cut = 0..<0, blend = 0..<0, extra = 0..<0  // index ranges; extra = far building faces
    // half: half the sizes of its box; upTo: how far away a detail is still drawn; casts: how many of the four shadow maps, nearest first, it is drawn into
    var center = V3(0, 0, 0), half = V3(0, 0, 0), radius: Float = 0, hi: Float = 0, flatR: Float = 0, casts = 4, upTo: Float = 240
    // stock: goods standing in it; simple: drawn instead from far away; leafy: a tree, its leaves are drawn the short way
    var skin: (MTLBuffer, Int)? = nil, blas: MTLAccelerationStructure? = nil, trace: Geo? = nil, simple: Geo? = nil, leafy = false,
        stock: [Stock] = []
    /// parts of `opaque` by square of the ground: range, centre, radius
    private(set) var cells: [(Range<Int>, V3, Float)] = []
    /// the triangles of one square that look about the same way: which, their mean direction, sine and cosine of how far they stray from it, and how far out along it the first of them lies. sin 2: they look every way
    struct Side {
        var r: Range<Int>, axis: V3, sin: Float, cos: Float, low: Float, lo = V3(repeating: 0), hi = V3(repeating: 0)
        /// does every triangle of it, no further than `most` from this eye, show its back?
        func away(_ eye: V3, _ most: Float) -> Bool { sin < 2 && (low - simd_dot(axis, eye)) * cos > sin * most + 0.01 }
    }
    /// for every square its sides
    private(set) var sides: [[Side]] = []
    /// puts the solid triangles in order of squares `s` metres wide, so that hidden ones can be left out. Only before the tracing structure is built
    func grid(_ s: Float) {
        if opaque.isEmpty || !cells.isEmpty || blas != nil { return }
        let p = ib.contents() + io + opaque.lowerBound * step
        if short { grid(s, p.assumingMemoryBound(to: UInt16.self)) } else { grid(s, p.assumingMemoryBound(to: UInt32.self)) }
    }
    private func grid<T: FixedWidthInteger>(_ s: Float, _ p: UnsafeMutablePointer<T>) {
        let n = opaque.count / 3, v = vb.contents() + vo
        func at(_ i: Int) -> V3 {
            let q = (v + Int(p[i]) * 32).assumingMemoryBound(to: Float.self)
            return V3(q[0], q[1], q[2])
        }
        var ids: [Int: Int32] = [:], keys: [(Int, Int32)] = [], of = [Int32](repeating: 0, count: n), size: [Int] = [], box: [(V3, V3)] = []
        for t in 0..<n {
            let a = at(t * 3), b = at(t * 3 + 1), c = at(t * 3 + 2), m = (a + b + c) / 3, k = City.key(V2(m.x, m.z), s), i: Int32
            if let e = ids[k] {
                i = e
            } else {
                i = Int32(size.count)
                ids[k] = i
                keys.append((k, i))
                size.append(0)
                box.append((a, a))
            }
            of[t] = i
            size[Int(i)] += 3
            box[Int(i)] = (simd_min(box[Int(i)].0, simd_min(a, simd_min(b, c))), simd_max(box[Int(i)].1, simd_max(a, simd_max(b, c))))
        }
        keys.sort { $0.0 < $1.0 }
        var start = [Int](repeating: 0, count: size.count), o = 0
        for (_, i) in keys {
            let k = Int(i)
            start[k] = o
            cells.append(
                (
                    opaque.lowerBound + o..<opaque.lowerBound + o + size[k], (box[k].0 + box[k].1) * 0.5,
                    simd_distance(box[k].0, box[k].1) * 0.5
                ))
            o += size[k]
        }
        let old = Array(UnsafeBufferPointer(start: p, count: n * 3))
        for t in 0..<n {
            let k = Int(of[t]), d = start[k]
            p[d] = old[t * 3]
            p[d + 1] = old[t * 3 + 1]
            p[d + 2] = old[t * 3 + 2]
            start[k] = d + 3
        }
        for c in cells { sides.append(turned(c.0, p - opaque.lowerBound)) }
    }
    /// sorts the triangles of a square by the way they look: upward, 16 directions round the compass, and whatever is left. Straight walls are kept apart from the mouldings on them, or these would spoil the walls' common direction
    private static func moving(_ aux: UInt32) -> Bool {
        let wind = aux >> 9 & 127
        if wind != 126 { return wind != 0 }
        let m = Int(aux & 255)
        return !M.masonry.contains(m)
    }
    private func turned<T: FixedWidthInteger>(_ r: Range<Int>, _ p: UnsafeMutablePointer<T>) -> [Side] {
        let n = r.count / 3, v = (vb.contents() + vo).assumingMemoryBound(to: PV.self),
            old = Array(UnsafeBufferPointer(start: p + r.lowerBound, count: r.count))
        var dir = [V3](repeating: .zero, count: n), size = [Float](repeating: 0, count: n), bin = [Int](repeating: 34, count: n),
            sum = [V3](repeating: .zero, count: 35)
        func at(_ i: Int) -> V3 {
            let q = v[Int(old[i])]
            return V3(q.px, q.py, q.pz)
        }
        for t in 0..<n {
            if Self.moving(v[Int(old[t * 3])].aux) { continue }
            let a = at(t * 3), x = simd_cross(at(t * 3 + 1) - a, at(t * 3 + 2) - a), l = simd_length(x)
            if l < 1e-10 { continue }
            let d = x / l
            dir[t] = d
            size[t] = l
            if d.y > 0.92 {
                bin[t] = 0
            } else if abs(d.y) < 0.38 {
                let k = Int(((atan2(d.z, d.x) / (2 * .pi) + 1) * 16).rounded()) % 16
                bin[t] = 1 + k * 2
            } else {
                continue
            }
            sum[bin[t]] += x
        }
        // the main direction of each: its middle, then the middle of what lies within some 14 degrees of that
        var axis = sum.map { simd_length($0) > 0 ? simd_normalize($0) : V3.zero }
        for near in [Float(0.94), 0.985, 0.998] {
            var s = [V3](repeating: .zero, count: 35)
            for t in 0..<n where bin[t] < 34 && simd_dot(dir[t], axis[bin[t]]) > near { s[bin[t]] += dir[t] * size[t] }
            for k in 0..<34 where simd_length(s[k]) > 0 { axis[k] = simd_normalize(s[k]) }
        }
        var count = [Int](repeating: 0, count: 35)
        for t in 0..<n {
            let b = bin[t]
            if b > 0 && b < 34 && simd_dot(dir[t], axis[b]) < 0.9994 { bin[t] = b + 1 }
            count[bin[t]] += 1
        }
        for t in 0..<n where bin[t] < 34 && count[bin[t]] < 16 { bin[t] = 34 }  // a handful is not worth a run of its own
        var start = [Int](repeating: 0, count: 36)
        for b in bin { start[b + 1] += 1 }
        for i in 1..<36 { start[i] += start[i - 1] }
        let from = start
        var mean = [V3](repeating: .zero, count: 35), low = [Float](repeating: 1e9, count: 35), least = [Float](repeating: 1, count: 35),
            box = [(V3, V3)](repeating: (V3(repeating: 1e9), V3(repeating: -1e9)), count: 35)
        for t in 0..<n { mean[bin[t]] += dir[t] }
        for k in 0..<34 { mean[k] = simd_length(mean[k]) > 0 ? simd_normalize(mean[k]) : .zero }
        for t in 0..<n {
            let b = bin[t], o = r.lowerBound + start[b] * 3
            start[b] += 1
            for j in 0..<3 {
                p[o + j] = old[t * 3 + j]
                let q = at(t * 3 + j)
                box[b] = (simd_min(box[b].0, q), simd_max(box[b].1, q))
                if b < 34 { low[b] = min(low[b], simd_dot(q, mean[b])) }
            }
            if b < 34 { least[b] = min(least[b], simd_dot(dir[t], mean[b])) }
        }
        var out: [Side] = (0..<35).compactMap { k in
            let a = from[k], b = from[k + 1]
            if a == b { return nil }
            let q = r.lowerBound + a * 3..<r.lowerBound + b * 3
            if k == 34 || least[k] < 0.2 { return Side(r: q, axis: .zero, sin: 2, cos: 0, low: 0, lo: box[k].0, hi: box[k].1) }
            return Side(
                r: q, axis: mean[k], sin: max(1 - least[k] * least[k], 0).squareRoot() + 0.002, cos: least[k], low: low[k], lo: box[k].0,
                hi: box[k].1)
        }
        out.trim()
        return out
    }
    var tris: Int { (opaque.count + cut.count + blend.count) / 3 }
    private(set) var short = false  // its corners are few enough to be numbered with two bytes instead of four
    var step: Int { short ? 2 : 4 }
    var kind: MTLIndexType { short ? .uint16 : .uint32 }
    /// which corners make up its triangles, read back from what is drawn, whether they are numbered with two bytes or four
    func order(_ r: Range<Int>) -> [UInt32] {
        let p = Indices(p: ib.contents() + io, short: short)
        return r.map { p[$0] }
    }

    /// simpler lists of its triangles, each with the distance from which it is drawn, near to far (see Simpler)
    var far: [(Float, Geo)] = []
    /// the same corners, but other solid triangles
    init(of g: Geo, _ t: [UInt32]) {
        gid = Geo.nextID()
        version = gid
        (vb, vo, vn, short) = (g.vb, g.vo, g.vn, g.short)
        let c = g.order(g.cut), b = g.order(g.blend), n = t.count + c.count + b.count
        (ib, io) = GPU.room(max(n * (g.short ? 2 : 4), 4))
        let p = Indices(p: ib.contents() + io, short: short)
        var o = 0
        for l in [t, c, b] {
            for x in l {
                p[o] = x
                o += 1
            }
        }
        opaque = 0..<t.count
        extra = t.count..<t.count
        cut = t.count..<(t.count + c.count)
        blend = (t.count + c.count)..<n
        (center, half, radius, hi, flatR) = (g.center, g.half, g.radius, g.hi, g.flatR)
        (casts, upTo, skin, trace, leafy, stock) = (g.casts, g.upTo, g.skin, g.trace, g.leafy, g.stock)
    }
    /// the upright box round one copy of it, in a town that lies `o` from the drawing origin, wider by `more` on every side
    func bounds(_ i: SInst, _ o: V3, _ more: Float) -> (V3, V3) {
        let c = V4(center, 1), w = V3(simd_dot(i.r0, c), simd_dot(i.r1, c), simd_dot(i.r2, c)) + o, h = V4(half, 0),
            e = V3(simd_dot(simd_abs(i.r0), h), simd_dot(simd_abs(i.r1), h), simd_dot(simd_abs(i.r2), h)) + more
        return (w - e, w + e)
    }
    /// what of it is drawn at a distance
    func seen(_ d: Float) -> Geo {
        if far.isEmpty || d < far[0].0 || d < 12 && !Renderer.on(40) { return self }
        var g = self
        for (a, l) in far where d >= a { g = l }
        return g
    }
    var fresh: Float = 1  // below 1: a finer version that has just arrived is still taking over from the next one
    /// stands in for a finer version that is still being made, by showing `g`; `become` swaps in the real one between two pictures
    init(standIn g: Geo) {
        gid = Geo.nextID()
        version = gid
        (vb, vo, ib, io, vn) = (g.vb, g.vo, g.ib, g.io, g.vn)
        become(g)
    }
    func become(_ g: Geo) {
        version = g.version
        (vb, vo, ib, io, vn) = (g.vb, g.vo, g.ib, g.io, g.vn)
        (opaque, cut, blend, extra) = (g.opaque, g.cut, g.blend, g.extra)
        (center, half, radius, hi, flatR) = (g.center, g.half, g.radius, g.hi, g.flatR)
        (casts, simple, short, groups, cells) = (g.casts, g.simple, g.short, g.groups, g.cells)
        sides = g.sides
    }
    /// a few hundred neighbouring triangles of a very fine mesh that look about the same way: range, middle, radius, mean direction, and the sine of how far the others stray from it (2 = every way)
    struct Group {
        var r: Range<Int>, c: V3, rad: Float, axis: V3, cut: Float
        /// does every triangle of it show its back to this eye?
        func away(_ eye: V3) -> Bool {
            let v = c - eye
            return simd_dot(v, axis) >= cut * simd_length(v) + rad
        }
    }
    var groups: [Group] = []
    /// puts the solid triangles of a fine mesh in order of such groups, so that those that look away or lie outside of the picture can be left out. Only before the tracing structure is built
    func group(from: Int = Geo.groupFrom) {
        if blas != nil || skin != nil || !groups.isEmpty || !cells.isEmpty || opaque.count < from * 3 { return }
        let v = (vb.contents() + vo).assumingMemoryBound(to: PV.self), p = ib.contents() + io, n = opaque.count / 3
        groups =
            short ? Geo.grouped(v, p.assumingMemoryBound(to: UInt16.self), n) : Geo.grouped(v, p.assumingMemoryBound(to: UInt32.self), n)
    }
    static let groupFrom = 12000
    static func grouped<T: FixedWidthInteger>(_ v: UnsafePointer<PV>, _ o: UnsafeMutablePointer<T>, _ n: Int) -> [Group] {
        func at(_ i: Int) -> V3 {
            let q = v[Int(o[i])]
            return V3(q.px, q.py, q.pz)
        }
        var mid = [V3](repeating: .zero, count: n), dir = mid, lo = V3(repeating: 1e9), hi = -lo
        for t in 0..<n {
            if moving(v[Int(o[t * 3])].aux) && v[Int(o[t * 3])].aux & 255 != UInt32(M.paint.rawValue) { return [] }  // moves in the wind
            let a = at(t * 3), b = at(t * 3 + 1), c = at(t * 3 + 2), x = simd_cross(b - a, c - a), l = simd_length(x)
            mid[t] = (a + b + c) / 3
            dir[t] = l > 1e-12 ? x / l : .zero
            lo = simd_min(lo, mid[t])
            hi = simd_max(hi, mid[t])
        }
        let size = max(simd_reduce_max(hi - lo), 1e-6), old = Array(UnsafeBufferPointer(start: o, count: n * 3))
        var id = Array(0..<Int32(n)), side = id, out: [Group] = [], todo = [(0, n)]
        while let (a, b) = todo.popLast() {  // the first part is always worked on first, so that the groups come out in order
            var l = V3(repeating: 1e9), h = -l, dl = l, dh = h
            for i in a..<b {
                let t = Int(id[i])
                l = simd_min(l, mid[t])
                h = simd_max(h, mid[t])
                dl = simd_min(dl, dir[t])
                dh = simd_max(dh, dir[t])
            }
            if b - a > 400 {
                let p = (h - l) / size, d = (dh - dl) * 0.35, byDir = simd_reduce_max(d) > simd_reduce_max(p), e = byDir ? d : p,
                    k = e.x >= e.y && e.x >= e.z ? 0 : (e.y >= e.z ? 1 : 2)
                var cut = byDir ? (dl[k] + dh[k]) / 2 : (l[k] + h[k]) / 2
                func part() -> Int {
                    var m = a, s = 0
                    for i in a..<b {
                        let t = id[i]
                        if (byDir ? dir[Int(t)][k] : mid[Int(t)][k]) < cut {
                            id[m] = t
                            m += 1
                        } else {
                            side[s] = t
                            s += 1
                        }
                    }
                    for i in 0..<s { id[m + i] = side[i] }
                    return m
                }
                var m = part()
                if min(m - a, b - m) < (b - a) / 16 {
                    var q = (a..<b).map { byDir ? dir[Int(id[$0])][k] : mid[Int(id[$0])][k] }
                    q.sort()
                    cut = q[q.count / 2]
                    m = part()
                }
                if m > a && m < b {
                    todo.append((m, b))
                    todo.append((a, m))
                    continue
                }
            }
            var bl = V3(repeating: 1e9), bh = -bl, sum = V3.zero
            for i in a..<b {
                let t = Int(id[i])
                sum += dir[t]
                for j in 0..<3 {
                    let q = v[Int(old[t * 3 + j])], p = V3(q.px, q.py, q.pz)
                    o[i * 3 + j] = old[t * 3 + j]
                    bl = simd_min(bl, p)
                    bh = simd_max(bh, p)
                }
            }
            let axis = simd_length(sum) > 1e-4 ? simd_normalize(sum) : V3(0, 1, 0)
            var low: Float = 1
            for i in a..<b {
                let q = dir[Int(id[i])]
                if q != .zero { low = min(low, simd_dot(q, axis)) }
            }
            out.append(
                Group(
                    r: a * 3..<b * 3, c: (bl + bh) / 2, rad: simd_distance(bl, bh) / 2, axis: axis,
                    cut: low > 0.05 ? max(1 - low * low, 0).squareRoot() + 0.01 : 2))
        }
        return out
    }

    /// directions are stored folded onto an octahedron, 16 bits a side
    static func packed(_ v: V3) -> UInt32 {
        let n = v / (abs(v.x) + abs(v.y) + abs(v.z) + 1e-9)
        var e = V2(n.x, n.y)
        if n.z < 0 { e = V2((1 - abs(n.y)) * (n.x >= 0 ? 1 : -1), (1 - abs(n.x)) * (n.y >= 0 ? 1 : -1)) }
        func s(_ f: Float) -> UInt32 { UInt32(UInt16(bitPattern: Int16(clampf(f, -1, 1) * 32767))) }
        return s(e.x) | s(e.y) << 16
    }
    static func normal(_ u: UInt32) -> V3 {
        let e = V2(Float(Int16(bitPattern: UInt16(u & 65535))), Float(Int16(bitPattern: UInt16(u >> 16)))) / 32767
        var n = V3(e.x, e.y, 1 - abs(e.x) - abs(e.y))
        if n.z < 0 { n = V3((1 - abs(e.y)) * (e.x >= 0 ? 1 : -1), (1 - abs(e.x)) * (e.y >= 0 ? 1 : -1), n.z) }
        return simd_normalize(n)
    }
    private static func u(_ f: Float) -> UInt32 { UInt32(clampf(f, 0, 1) * 255 + 0.5) }
    /// occlusion and lamplight in two bytes
    static func lit(_ a: Float, _ lamp: Float) -> UInt16 {
        UInt16(u(a)) | UInt16(lamp > 0 ? max(u((lamp * 0.25).squareRoot()), 1) : 0) << 8
    }
    static func pack(_ x: Vtx, _ m: Int) -> PV {
        // Stone never sways. Reserve the wind field for a wider colour range
        // on measured masonry only. See masonryColour in 00_common.
        let wide = x.wind == -1 && M.masonry.contains(m)
        let motion = wide ? UInt32(126) : UInt32(clampf(x.wind, 0, 1) * 127)
        func c(_ f: Float) -> UInt32 { u(max(wide ? f * 0.125 : f, 0).squareRoot()) }
        return PV(
            px: x.px, py: x.py, pz: x.pz, n: packed(V3(x.nx, x.ny, x.nz)), u: x.u, v: x.v,
            c: c(x.r) | c(x.g) << 8 | c(x.b) << 16 | u(1 - x.dirt) << 24,
            aux: UInt32(m) | (x.tint > 0 ? 256 : 0) | motion << 9 | UInt32(lit(x.a, x.lamp)) << 16)
    }
    convenience init(
        _ v: [PV], _ opaqueI: [UInt32], _ cutI: [UInt32], _ blendI: [UInt32], _ extraI: [UInt32] = [], skin sk: [UInt8]? = nil,
        apart: Bool = false, lent: Bool = false
    ) {
        self.init(v.count, (opaqueI.count, extraI.count, cutI.count, blendI.count), skin: sk, apart: apart, lent: lent) { p, i in
            v.withUnsafeBufferPointer { if $0.count > 0 { p.update(from: $0.baseAddress!, count: $0.count) } }
            var o = 0
            for l in [opaqueI, extraI, cutI, blendI] {
                for x in l {
                    i[o] = x
                    o += 1
                }
            }
        }
    }
    struct Indices {
        let p: UnsafeMutableRawPointer, short: Bool
        subscript(_ i: Int) -> UInt32 {
            get { short ? UInt32(p.assumingMemoryBound(to: UInt16.self)[i]) : p.assumingMemoryBound(to: UInt32.self)[i] }
            nonmutating set {
                if short {
                    p.assumingMemoryBound(to: UInt16.self)[i] = UInt16(newValue)
                } else {
                    p.assumingMemoryBound(to: UInt32.self)[i] = newValue
                }
            }
        }
    }
    private var lease: (Lease, Lease)?
    /// the piece whose corners these are, when it only has triangles of its own
    private var owner: Geo?
    /// what it takes in the pages of the town, without corners that belong to another
    var bytes: Int { (owner == nil ? vn * 32 : 0) + (opaque.count + extra.count + cut.count + blend.count) * step }
    /// `n` corners and the four index lists (solid, far faces, cut-outs, see-through), written by `fill` straight into the store.
    /// over: the same corners lie in that lent piece already, from this one on, and are shared with it
    init(
        _ n: Int, _ c: (o: Int, e: Int, c: Int, b: Int), skin sk: [UInt8]? = nil, apart: Bool = false, lent: Bool = false,
        over: (Geo, Int)? = nil, _ fill: (UnsafeMutablePointer<PV>, Indices) -> Void
    ) {
        gid = lent ? 0 : Geo.nextID()
        version = gid
        vn = n
        short = n < 65535
        let t = c.o + c.e + c.c + c.b
        if lent {
            let b = Pages.shared.take(max(t * (short ? 2 : 4), 4))
            (ib, io) = (b.buf, b.at)
            if let (g, first) = over {
                owner = g
                lease = (b, b)
                (vb, vo) = (g.vb, g.vo + first * 32)
            } else {
                let a = Pages.shared.take(n * 32)
                lease = (a, b)
                (vb, vo) = (a.buf, a.at)
            }
        } else {
            let room = apart ? GPU.alone : GPU.room
            (vb, vo) = room(n * 32)
            (ib, io) = room(max(t * (short ? 2 : 4), 4))
        }
        let v = UnsafeMutableBufferPointer(start: (vb.contents() + vo).assumingMemoryBound(to: PV.self), count: n)
        fill(v.baseAddress!, Indices(p: ib.contents() + io, short: short))
        opaque = 0..<c.o
        extra = c.o..<(c.o + c.e)
        cut = extra.upperBound..<(extra.upperBound + c.c)
        blend = cut.upperBound..<t
        var lo = V3(1e9, 1e9, 1e9), hi = -lo
        for q in v {
            let p = V3(q.px, q.py, q.pz)
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        self.hi = hi.y
        flatR = simd_distance(V2(lo.x, lo.z), V2(hi.x, hi.z)) * 0.5
        center = (lo + hi) * 0.5
        half = (hi - lo) * 0.5
        var r: Float = 0
        for q in v { r = max(r, simd_distance_squared(center, V3(q.px, q.py, q.pz))) }
        radius = r.squareRoot()
        if let s = sk { skin = s.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) } }
    }
}

/// A movable thing: vehicle parts, people, props.
final class Node {
    private(set) weak var parent: Node?
    private(set) var children: [Node] = []
    var geometry: Geo?, isHidden = false, castsShadow = true, reflects = true
    var shadowOnly = false
    var simdPosition = V3(0, 0, 0), simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0)), simdScale = V3(1, 1, 1)
    // glow: somebody in a shop some way off takes this much of its lamplight, in the tone of `shop`
    var tint = V3(1, 1, 1), override: M? = nil, seed: Float = 0, glow: Float = 0, shop: Float = 0, shelter: Float = 0
    var room: UInt32 {
        UInt32(clampf(shelter, 0, 1) * 255) << 16 | UInt32(clampf(glow, 0, 1) * 255) << 8 | UInt32(clampf(shop, 0, 1) * 255)
    }
    // was: extra spin applied to the last picture of a fast wheel
    var world = matrix_identity_float4x4, prev = matrix_identity_float4x4, seen = -10, was: simd_quatf? = nil
    // pictures at rest, bits of the still maps, versions of the body, its drawing and its two shadows
    var rest = 0, kept = 0, form = SIMD4<Int>.zero
    // An impact can come after the moving list was made, one picture before the first change of pose.
    func unpark() {
        if rest < 0 { return }
        rest = -1
        for c in children { c.unpark() }
        close?.1.unpark()
    }
    func park(_ last: Int, _ shape: SIMD4<Int>) {
        rest = prev == world && form == shape ? last + 1 : 0
        form = shape
    }
    var bones: [Node]? = nil, bind: [V3] = [], palette: Int = 0, lastPalette: [simd_float4x4] = []  // skinned bodies
    var who: UInt32 = 0  // row in the table of people, see Persona
    var hair: HairGeo? = nil, shell = 0  // strips of hair, see Hair; pressed under the helmet of a bicycle (1) or a scooter (2)
    var sway: Sway? = nil  // how far that hair hangs behind the head
    var soles: (V4, V4, V4, V4)? = nil  // the ground under heel and tip of both shoes, and how high they are above it, see Contact
    var rig: Rig? = nil  // full skeleton with recorded movement
    var damage: Damage?
    var sweep: Float = 0  // a vehicle whose wipers run: 2 + how far they are in their round, for its glass
    var close: (Float, Node)? = nil  // drawn in place of this one from nearer than that many metres
    var lods: [(Float, Geo)] = [], rtParts: [(Int, Geo, simd_float4x4)] = []
    var rtTint: [V4] = []  // a colour for each traced piece whose own is not to be used (fourth part 1)
    var lodSource: Geo?  // parts of a cut body share its fade and measure distance from the parent
    // over which part of the way to its next version both are drawn, dot by dot; how much of it is there at all
    var soft: Float = 0, fade: Float = 1
    init(geometry g: Geo? = nil) { geometry = g }
    /// rotations are applied x, then y, then z
    var simdEulerAngles: V3 {
        get { V3(0, 0, 0) }
        set {
            simdOrientation =
                simd_quatf(angle: newValue.z, axis: V3(0, 0, 1)) * simd_quatf(angle: newValue.y, axis: V3(0, 1, 0))
                * simd_quatf(angle: newValue.x, axis: V3(1, 0, 0))
        }
    }
    func addChildNode(_ n: Node) {
        n.removeFromParentNode()
        n.parent = self
        children.append(n)
    }
    func removeFromParentNode() {
        if let p = parent {
            p.children.removeAll { $0 === self }
            parent = nil
        }
        seen = -10
    }
    var local: simd_float4x4 { local(simdOrientation) }
    func local(_ q: simd_quatf) -> simd_float4x4 {
        var m = simd_float4x4(q)
        m.columns.0 *= simdScale.x
        m.columns.1 *= simdScale.y
        m.columns.2 *= simdScale.z
        m.columns.3 = V4(simdPosition, 1)
        return m
    }
}
final class Camera {
    var pos = V3(0, 60, 0), look = V3(0, 0, 0), fieldOfView: Float = 62, focus: Float = 0, blur: Float = 0, roll: Float = 0
}  // roll: right side down, only behind a leaning bike

/// seed: how it is turned and drawn, its own for life. With its place in the list instead, all smoke would jump each time a puff is added or two change order
struct Particle {
    var p: V3, v: V3, col: V3, alpha: Float, size: Float, grow: Float, life: Float, age: Float = 0, type: Int, g: Float, drag: Float,
        seed = Particle.next()
    private static var made = 0
    static func next() -> Float {
        made = (made + 1) % 512
        return Float(made)
    }
}

final class Scene {
    let rootNode = Node(), cam = Camera()
    // hulls: the nearest vehicles as boxes, they hide lamps from wet ground. cut: the camera jumped, forget the previous picture
    var lights: [GLight] = [], parts: [Particle] = [], splinters: [Particle] = [], hulls: [V4] = [], cut = false
    /// light thrown back inside the shop the player is in, see `roomLight` in the shaders
    var room: (front: V2, out: V2, half: Float, deep: Float, y: Float, share: Float, light: V4)?
}

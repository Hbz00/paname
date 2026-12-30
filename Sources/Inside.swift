import Foundation
import simd

extension Mesh {
    /// a quad cut into small squares, so that baked lamplight can vary over it
    func sheet(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ step: Float, _ m: M, _ col: V3, uv o: V2 = .zero) {
        let L = simd_distance(a, b), H = simd_distance(b, c), nx = max(1, Int((L / step).rounded(.up))),
            ny = max(1, Int((H / step).rounded(.up))), n = simd_normalize(simd_cross(b - a, d - a))
        var id: [UInt32] = []
        id.reserveCapacity((nx + 1) * (ny + 1))
        for j in 0...ny {
            let t = Float(j) / Float(ny)
            for i in 0...nx {
                let s = Float(i) / Float(nx)
                id.append(add(mix3(mix3(a, b, s), mix3(d, c, s), t), n, o + V2(s * L, (1 - t) * H), col))
            }
        }
        for j in 0..<ny {
            for i in 0..<nx {
                let k = j * (nx + 1) + i
                tri(id[k], id[k + 1], id[k + nx + 2], m)
                tri(id[k], id[k + nx + 2], id[k + nx + 1], m)
            }
        }
    }
    /// a box whose faces are cut up; `f` picks faces: 1 front (+z), 2 top, 4 sides, 8 bottom, 16 back
    func slab(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float, _ step: Float, _ m: M, _ c: V3, _ f: Int = 7) {
        if f & 1 != 0 { sheet(V3(x0, y0, z1), V3(x1, y0, z1), V3(x1, y1, z1), V3(x0, y1, z1), step, m, c, uv: V2(x0, y0)) }
        if f & 16 != 0 { sheet(V3(x1, y0, z0), V3(x0, y0, z0), V3(x0, y1, z0), V3(x1, y1, z0), step, m, c, uv: V2(x0, y0)) }
        if f & 2 != 0 { sheet(V3(x0, y1, z1), V3(x1, y1, z1), V3(x1, y1, z0), V3(x0, y1, z0), step, m, c, uv: V2(x0, z0)) }
        if f & 8 != 0 { sheet(V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1), step, m, c, uv: V2(x0, z0)) }
        if f & 4 != 0 {
            sheet(V3(x1, y0, z1), V3(x1, y0, z0), V3(x1, y1, z0), V3(x1, y1, z1), step, m, c, uv: V2(z0, y0))
            sheet(V3(x0, y0, z0), V3(x0, y0, z1), V3(x0, y1, z1), V3(x0, y1, z0), step, m, c, uv: V2(z0, y0))
        }
    }
    /// a copy of a small model, turned, stretched and dyed
    func stamp(_ g: Mesh, _ p: V3, _ q: simd_quatf, _ s: V3, _ dye: V3) {
        let base = UInt32(v.count), one = s.x == s.y && s.y == s.z
        v.reserveCapacity(v.count + g.v.count)
        for var x in g.v {
            let a = q.act(V3(x.px, x.py, x.pz) * s) + p, n = q.act(one ? V3(x.nx, x.ny, x.nz) : simd_normalize(V3(x.nx, x.ny, x.nz) / s))
            x.px = a.x
            x.py = a.y
            x.pz = a.z
            x.nx = n.x
            x.ny = n.y
            x.nz = n.z
            if x.tint > 0 {
                x.r *= dye.x
                x.g *= dye.y
                x.b *= dye.z
                x.tint = 0
            }
            v.append(x)
        }
        for i in idx.indices where !g.idx[i].isEmpty { idx[i] += g.idx[i].map { $0 + base } }
    }
    /// a rounded body: ring centres and half sizes along the y axis, `sq` 2 round ... 6 boxy; `f` pushes the skin and gives its colour
    func body(
        _ rows: [(y: Float, x: Float, z: Float)], _ seg: Int, _ m: M, _ col: V3, sq: Float = 2, at o: V3 = .zero,
        _ f: ((Float, Float) -> (Float, V3))? = nil
    ) {
        func sp(_ x: Float) -> Float { sq == 2 ? x : (x < 0 ? -1 : 1) * pow(abs(x), 2 / sq) }
        var C: [[V3]] = []
        let n = rows.count
        let P: [[V3]] = rows.enumerated().map { i, r in
            var cs: [V3] = []
            let q: [V3] = (0..<seg).map { j in
                let a = Float(j) / Float(seg), t = -a * 2 * .pi, k = f?(a, Float(i) / Float(n - 1)) ?? (0, col)
                cs.append(k.1)
                return o + V3(sp(cos(t)) * (r.x + k.0), r.y, sp(sin(t)) * (r.z + k.0))
            }
            C.append(cs)
            return q
        }
        let ao0 = ao
        weave(P, m, wrap: true, uv: { i, j in V2(Float(j) / Float(seg) * max(rows[i].x, 0.02) * 6.28, rows[i].y) }) { (C[$0][$1], ao0) }
    }
    /// thrown on the wheel: like `lathe`, but the skin runs smoothly over the profile and breaks only at corners sharper than about 80 degrees. `fine` points at most are set into each stretch so that bends come out round; `shade`: colour by place, measured from `c`
    func thrown(
        _ c: V3, _ prof: [V2], _ seg: Int, _ m: M, _ col: V3, fine: Int = 1, from t0: Float = 0, to t1: Float = 2 * .pi,
        _ shade: ((V3) -> V3)? = nil
    ) {
        var p = [prof[0]]
        for q in prof.dropFirst() where simd_distance(q, p.last!) > 1e-6 { p.append(q) }
        if p.count < 2 { return }
        let N = p.count - 1, L = (0..<N).map { simd_distance(p[$0], p[$0 + 1]) }, D = (0..<N).map { (p[$0 + 1] - p[$0]) / L[$0] },
            wide = max(p.reduce(Float(0)) { max($0, $1.x) }, 0.01) * (t1 - t0)
        func bend(_ i: Int) -> V2? {
            i == 0 || i == N || simd_dot(D[i - 1], D[i]) < 0.17
                ? nil : simd_normalize(D[i - 1] * (L[i - 1] * L[i - 1]) + D[i] * (L[i] * L[i]))
        }  // the direction at a corner leans towards its longer side, so that straight sides stay straight
        var ring: [UInt32] = [], run: Float = 0
        func put(_ q: V2, _ d: V2) -> [UInt32] {
            let n = simd_normalize(V2(d.y, -d.x))
            return (0...seg).map { j in
                let f = Float(j) / Float(seg), t = t0 + (t1 - t0) * f, cs = cos(t), sn = sin(t)
                return add(
                    c + V3(cs * q.x, q.y, sn * q.x), V3(cs * n.x, n.y, sn * n.x), V2(f * wide, run),
                    shade?(V3(cs * q.x, q.y, sn * q.x)) ?? col)
            }
        }
        for i in 0..<N {
            let a = bend(i), b = bend(i + 1), A = a ?? D[i], B = b ?? D[i],
                turn = acos(clampf(simd_dot(A, D[i]), -1, 1)) + acos(clampf(simd_dot(D[i], B), -1, 1)),
                k = max(1, min(fine, Int((turn / 0.20).rounded(.up))))
            if a == nil || ring.isEmpty { ring = put(p[i], A) }
            for s in 1...k {
                let t = Float(s) / Float(k), u = t * t, w = u * t, h1 = 2 * w - 3 * u + 1, h2 = w - 2 * u + t, h3 = 3 * u - 2 * w,
                    h4 = w - u, q0 = p[i] * h1 + p[i + 1] * h3, q = q0 + (A * h2 + B * h4) * L[i], d0 = (p[i + 1] - p[i]) * (6 * t - 6 * u),
                    d = d0 + (A * (3 * u - 4 * t + 1) + B * (3 * u - 2 * t)) * L[i]
                run += L[i] / Float(k)
                let next = put(V2(max(q.x, 0), q.y), simd_length(d) > 1e-7 ? d : D[i])
                for j in 0..<seg {
                    let (e, f, g, h) = (ring[j], next[j], next[j + 1], ring[j + 1])
                    if q.x > 1e-5 { tri(e, f, g, m) }
                    if s > 1 || p[i].x > 1e-5 { tri(e, g, h, m) }
                }
                ring = next
            }
        }
    }
}

/// Where things stand in a small room, on a grid of 3 cm: answers whether light gets through.
struct Vox {
    let o: V3, n: SIMD3<Int32>, s: Float
    fileprivate var b: [UInt8]
    init(_ lo: V3, _ hi: V3, _ cell: Float) {
        o = lo
        s = 1 / cell
        let e = (hi - lo) / cell
        n = SIMD3(Int32(e.x) + 1, Int32(e.y) + 1, Int32(e.z) + 1)
        b = [UInt8](repeating: 0, count: Int(n.x) * Int(n.y) * Int(n.z))
    }
    @inline(__always) private func at(_ p: V3) -> Int {
        let q = (p - o) * s
        if q.x < 0 || q.y < 0 || q.z < 0 { return -1 }
        let x = Int(q.x), y = Int(q.y), z = Int(q.z)
        if x >= Int(n.x) || y >= Int(n.y) || z >= Int(n.z) { return -1 }
        return (y &* Int(n.z) &+ z) &* Int(n.x) &+ x
    }
    mutating func fill(_ m: Mesh, _ T: (V3) -> V3 = { $0 }) {
        for (k, ix) in m.idx.enumerated() where !ix.isEmpty && M(rawValue: k) != .pane && M(rawValue: k) != .signal {
            var i = 0
            while i < ix.count {
                func P(_ j: Int) -> V3 {
                    let q = m.v[Int(ix[i + j])]
                    return T(V3(q.px, q.py, q.pz))
                }
                let a = P(0), u = P(1) - a, w = P(2) - a
                i += 3
                let nu = max(1, Int(simd_length(u) * s * 1.5) + 1), nw = max(1, Int(simd_length(w) * s * 1.5) + 1)
                for x in 0...nu {
                    let fx = Float(x) / Float(nu)
                    for y in 0...nw {
                        let fy = Float(y) / Float(nw) * (1 - fx)
                        let c = at(a + u * fx + w * fy)
                        if c >= 0 { b[c] = 1 }
                    }
                }
            }
        }
    }
    /// is there anything between two heights over this spot
    func taken(_ x: Float, _ z: Float, _ y0: Float, _ y1: Float) -> Bool {
        var y = y0
        while y < y1 {
            let c = at(V3(x, y, z))
            if c >= 0 && b[c] != 0 { return true }
            y += 1 / s
        }
        return false
    }
    /// 1 when the way from p along d (unit) is free for `len`
    @inline(__always) func free(_ p: V3, _ d: V3, _ len: Float) -> Float {
        let st = 1 / s, k = Int(len / st)
        var q = p
        let e = d * st
        for _ in 0..<max(k, 0) {
            q += e
            let c = at(q)
            if c < 0 { return 1 }
            if b[c] != 0 { return 0 }
        }
        return 1
    }
}

/// A thing to sell or to use, in three finenesses: near, across the pavement, across the street.
final class Good {
    // mid: what stands in for the finest version beyond three metres; fine: above 1 for small things that people look at closely
    private(set) var lod: [Mesh], mid: Mesh, size: Float, fine: Float
    private static var all: [Good] = [], lock = NSLock()
    init(mid special: Bool = false, fine: Float = 1, _ f: (Mesh, Int) -> Void) {
        self.fine = fine
        lod = (0..<3).map {
            let m = Mesh()
            f(m, $0)
            return m
        }
        if special {
            mid = Mesh()
            f(mid, 3)
        } else {
            mid = lod[0]
        }
        size = lod[0].v.reduce(Float(0)) { max($0, abs($1.px), $1.py, abs($1.pz)) }
        Good.lock.lock()
        Good.all.append(self)
        Good.lock.unlock()
    }
    /// once every shop is fitted out, the graphics chip has its own copy
    static func clear() {
        for g in all {
            g.lod = [Mesh(), Mesh(), Mesh()]
            g.mid = Mesh()
        }
        all = []
    }
    /// which fineness a version of the shop takes: small things and things far from the glass are drawn with fewer faces
    func pick(_ l: Int, _ deep: Float) -> Int? {
        let px = size / (l == 0 ? 1.6 + deep : (l == 1 ? 11 + deep : 40 + deep))
        if px < 0.0016 { return nil }
        let q = px * fine
        return min(2, max(l, q > (l == 0 ? 0.019 : 0.090) ? 0 : (q > (l == 0 ? 0.008 : 0.026) ? 1 : 2)))
    }
    /// the same for the near version seen from three metres and more
    func far(_ deep: Float) -> Int? {
        let px = size / (4 + deep)
        return px < 0.0016 ? nil : (px * fine > 0.036 ? 0 : (px * fine > 0.004 ? 1 : 2))
    }
}

/// One thing standing in a shop: which model, where and in what colour. Its faces exist once, however often it stands there; only the lamplight is its own.
struct Ware {
    var g: Mesh, p: V3, q: simd_quatf, s: V3, dye: V3, show: UInt8 = 0  // show: 1 only close by, 2 only from further away, 0 always
    var key: Key { Key(g: ObjectIdentifier(g), show: show) }
    struct Key: Hashable { let g: ObjectIdentifier, show: UInt8 }
    @inline(__always) func at(_ v: V3) -> V3 { q.act(v * s) + p }
    @inline(__always) func dir(_ n: V3) -> V3 { q.act(s.x == s.y && s.y == s.z ? n : simd_normalize(n / s)) }
}
/// what the graphics chip gets of a `Ware`: three rows of its matrix, the dye, and where its light begins in the list
struct GStand { var r0: V4, r1: V4, r2: V4, dye: (Float, Float, Float), light: UInt32 }

/// Only the light, in the order in which the room and goods are drawn. All lengths come from the new meshes.
struct ShopLight {
    static let home: URL? = {
        let f = FileManager.default
        guard let u = BakeKey.folder?.appendingPathComponent("Paname shops"),
            (try? f.createDirectory(at: u, withIntermediateDirectories: true)) != nil
        else { return nil }
        return u
    }()
    let url: URL?, key: BakeKey, size: Int, hit: Bool
    private var data = Data(), at = 0
    init(_ file: URL?, _ k: BakeKey, _ n: Int) {
        key = k
        size = n
        url = n <= 4 << 20 ? file : nil
        if let u = url, (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) == n + 8,
            let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count == n + 8,
            d.withUnsafeBytes({ b in
                var q = k
                q.add(UnsafeRawBufferPointer(rebasing: b.prefix(n)))
                return q.h == b.loadUnaligned(fromByteOffset: n, as: UInt64.self)
            })
        {
            data = d
            hit = true
        } else {
            hit = false
            if url != nil { data.reserveCapacity(n + 8) }
        }
    }
    mutating func take<T>(_ n: Int, _ f: (UnsafeRawPointer) -> T) -> T {
        let i = at
        at += n
        return data.withUnsafeBytes { f($0.baseAddress! + i) }
    }
    mutating func put<T>(_ a: [T]) { if url != nil { a.withUnsafeBytes { data.append(contentsOf: $0) } } }
    mutating func save() {
        guard !hit, let u = url, data.count == size else { return }
        var q = key
        data.withUnsafeBytes { q.add($0) }
        withUnsafeBytes(of: q.h) { data.append(contentsOf: $0) }
        try? data.write(to: u, options: .atomic)
    }
}

/// A shop while it is being fitted out: near, middle and far versions grow side by side; then its lamps are baked into it.
/// x runs from -w/2 to w/2 as seen from the street, z from 0 at the glass to -d at the back, y from the pavement up.
final class Fit {
    let w: Float, d: Float, h: Float, y0: Float = 0.12
    var fixedFront = false
    var walk: ShopGrid?
    private var lining = Mesh()
    var counters: [V4] = []
    var lod = [Mesh(), Mesh(), Mesh()], solid = Mesh()
    // gap: where an open stand or a café leaves room to walk in; way: behind the door, from a to b and back to z, nothing stands on the floor or in the window; hung: door leaves that can open, each in its own space with the hinge at 0
    var lamps: [(p: V3, i: Float)] = [], r: RNG, stands: [[Ware]] = [[], [], []], fill: Float = 0.20, pics: [Int] = [],
        guests: [Guest] = [], chairs: [(x: Float, z: Float, turn: Float)] = [], gap: Float = 99, way: (a: Float, b: Float, z: Float)? = nil,
        hangs = false, hung: [(m: [Mesh], at: V3, flip: Bool)] = []
    init(_ w: Float, _ d: Float, _ h: Float, _ seed: UInt64) {
        self.w = w
        self.d = d
        self.h = h
        r = RNG(seed)
    }
    /// how far somebody can walk straight in from a door at `x` before furniture is in the way; to be asked before the light is baked
    func depth(_ x: Float) -> Float {
        var v = Vox(V3(x - 0.5, 0, -d), V3(x + 0.5, 1.9, 0.1), 0.05)
        v.fill(lod[1])
        for s in stands[1] { v.fill(s.g, s.at) }
        var n: Float = 0
        while n < d - 0.4 {
            for q in [Float(-0.24), 0, 0.24] {
                for y in [Float(0.30), 0.55, 0.80, 1.05, 1.35] where v.free(V3(x + q, y0 + y, -0.15), V3(0, 0, -1), n + 0.1) == 0 {
                    return n + 0.15
                }
            }
            n += 0.1
        }
        return n + 0.15
    }
    // Bump reads level one, including anything that projects onto the pavement.
    // Keep that mesh intact. Substitute only the changed pieces when sampling the floor.
    private var replaced: [(Range<Int>, Range<Int>, Mesh, [Ware])] = []
    func refit(_ build: (Bool) -> Void) {
        let seed = r, original = lod, proxy = solid, back = lining
        let start = original[1].v.count, first = stands[1].count
        var near = [Ware](), far = [Ware]()
        swap(&near, &stands[0])
        swap(&far, &stands[2])
        lod = [Mesh(), original[1], Mesh()]
        solid = Mesh()
        lining = Mesh()
        let count = counters.count
        build(false)
        counters.removeLast(counters.count - count)
        swap(&near, &stands[0])
        swap(&far, &stands[2])
        let end = original[1].v.count, last = stands[1].count
        var street = [Ware]()
        swap(&street, &stands[1])
        lod = [original[0], Mesh(), original[2]]
        solid = proxy
        lining = back
        let next = r
        r = seed
        build(true)
        r = next
        replaced.append((start..<end, first..<last, lod[1], stands[1]))
        lod = original
        stands[1] = street
    }

    func sample() -> Vox {
        var x = Vox(V3(-w / 2 - 0.05, 0, -d - 0.05), V3(w / 2 + 0.05, h + 0.05, 0.10), 0.03)
        if replaced.isEmpty {
            x.fill(lod[1])
            for s in stands[1] { x.fill(s.g, s.at) }
        } else {
            let m = Mesh()
            m.v = lod[1].v
            m.idx = lod[1].idx.map { list in
                list.filter { i in !replaced.contains { $0.0.contains(Int(i)) } }
            }
            x.fill(m)
            for (i, s) in stands[1].enumerated() where !replaced.contains(where: { $0.1.contains(i) }) { x.fill(s.g, s.at) }
            for (_, _, mesh, goods) in replaced {
                x.fill(mesh)
                for s in goods { x.fill(s.g, s.at) }
            }
        }
        return x
    }

    /// doors that cannot be used go back into the front
    func nail(_ ms: [Mesh]) {
        for h in hung {
            for l in 0..<2 { ms[l].append(h.m[l], simd_float4x4(translationQuat: h.at, simd_quatf(angle: 0, axis: V3(0, 1, 0)))) }
        }
        hung = []
    }
    /// the same thing in every version up to `l`
    func each(_ l: Int = 2, _ f: (Mesh, Int) -> Void) { for i in 0...l { f(lod[i], i) } }
    static let step: [Float] = [0.32, 0.6, 9]
    /// is this spot in the way of somebody coming in?
    func inWay(_ x: Float, _ y: Float, _ z: Float, _ r: Float = 0) -> Bool {
        if let q = way { return z > q.z && z < 0.02 && y < 2.15 && x > q.a - r && x < q.b + r }
        return false
    }
    /// what is left of a stretch along the window when the way in is kept free
    func beside(_ x0: Float, _ x1: Float, _ y: Float, _ z0: Float, _ z1: Float) -> [(Float, Float)] {
        guard let q = way, z1 > q.z, z0 > q.z - 0.40, y < 2.15, x1 > q.a + 0.001, x0 < q.b - 0.001 else { return [(x0, x1)] }
        return [(x0, q.a), (q.b, x1)].filter { $0.1 - $0.0 > min(0.12, (x1 - x0) * 0.5) }
    }
    /// a piece of furniture; `f` as in `Mesh.slab`; `s`: it also stops light rays of the game
    func box(
        _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float, _ m: M, _ c: V3, _ f: Int = 7, upTo l: Int = 2,
        s: Bool = false
    ) {
        let k = beside(x0, x1, y0, z0, z1)
        if k.count != 1 || k[0].0 != x0 || k[0].1 != x1 {
            for (u, v) in k { box(u, v, y0, y1, z0, z1, m, c, f | 4, upTo: l, s: s) }
            return
        }
        each(l) { $0.slab(x0, x1, y0, y1, z0, z1, Fit.step[$1], m, c, f) }
        // The street view omitted the backs of the window displays.
        if (z0 > -1.45 || s || (z1 - z0 > 0.24 && z0 > -d + 0.35)) && y1 > 0.18 && y0 < 2.2 && f & 16 == 0 && l > 0 {
            lining.lamp = 0.52
            lining.slab(x0, x1, y0, y1, z0, z1, 9, m, c, 16 | (f & 4 == 0 ? 4 : 0))
        }
        if s && f & 1 != 0 && y0 == self.y0 && y1 - y0 > 0.4 {
            counters.append(V4(x0, x1, y1, z1))
        }
        if s { solid.slab(x0, x1, y0, y1, z0, z1, 9, .flat, c * 0.85, 7) }
    }
    func put(_ g: Good, _ p: V3, _ yaw: Float = 0, _ dye: V3 = V3(1, 1, 1), tip: simd_quatf? = nil, upTo l: Int = 2) {
        put(g, p, yaw, V3(1, 1, 1), dye, tip: tip, upTo: l)
    }
    /// the same, stretched by `s`
    func put(_ g: Good, _ p: V3, _ yaw: Float, _ s: V3, _ dye: V3, tip: simd_quatf? = nil, upTo l: Int = 2) {
        if inWay(p.x, p.y, p.z) { return }
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0))
        let deep = max(-p.z, 0), t = tip.map { q * $0 } ?? q
        for i in 0...l {
            if let k = g.pick(i, deep) {
                if i == 0, let f = g.far(deep), f > k || (f == 0 && g.mid !== g.lod[0]) {
                    stands[0].append(Ware(g: g.lod[k], p: p, q: t, s: s, dye: dye, show: 1))
                    stands[0].append(Ware(g: f == 0 ? g.mid : g.lod[f], p: p, q: t, s: s, dye: dye, show: 2))
                } else {
                    stamp(i, g.lod[k], p, t, s, dye)
                }
                if Fit.count {
                    Fit.lock.lock()
                    Fit.tally[ObjectIdentifier(g), default: [0, 0, 0]][i] += g.lod[k].idx.reduce(0) { $0 + $1.count } / 3
                    Fit.lock.unlock()
                }
            }
        }
    }
    func put(_ g: Good, _ p: V3, _ s: V3, _ dye: V3, _ yaw: Float) { put(g, p, yaw, s, dye, upTo: 1) }
    /// near and middle version: a note is kept and the faces are shared; from across the street everything is one piece
    func stamp(_ l: Int, _ g: Mesh, _ p: V3, _ q: simd_quatf, _ s: V3 = V3(1, 1, 1), _ dye: V3 = V3(1, 1, 1)) {
        if l < 2 { stands[l].append(Ware(g: g, p: p, q: q, s: s, dye: dye)) } else { lod[l].stamp(g, p, q, s, dye) }
    }
    static let count = ProcessInfo.processInfo.environment["DUMP"] != nil, lock = NSLock()
    static var tally: [ObjectIdentifier: [Int]] = [:]
    func put(_ g: Good, _ p: V3, _ yaw: Float = 0, k: Float, _ dye: V3 = V3(1, 1, 1), upTo l: Int = 2) {
        put(g, p, yaw, V3(k, k, k), dye, upTo: l)
    }
    /// walls, floor and ceiling. The front stays open
    // cut: beyond this x and z the space belongs to the shop round the corner
    func room(wall: V3, _ wm: M = .plaster, floor: (M, V3), ceil: V3 = V3(0.78, 0.76, 0.72), dado: V3? = nil, cut: V2? = nil) {
        let a = -w / 2, b = w / 2, H = h, q = wall * (wm == .plaster ? 0.75 : 0.8), k = cut ?? V2(b, -d)
        var S: [(V3, V3, V3, V3, M, V3, V3)] = []
        func flat(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) {
            S.append((V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1), floor.0, floor.1, floor.1 * 0.7))
            S.append((V3(x0, H, z1), V3(x1, H, z1), V3(x1, H, z0), V3(x0, H, z0), .flat, ceil, ceil))
        }
        func up(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float) {
            S.append((V3(x0, y0, z0), V3(x1, y0, z1), V3(x1, H, z1), V3(x0, H, z0), wm, wall, q))
        }
        flat(a, b, 0, k.y)
        up(a, 0, a, -d)
        up(k.x, -d, k.x, k.y)
        if cut != nil {
            flat(a, k.x, k.y, -d)
            up(k.x, k.y, b, k.y)
            up(b, k.y, b, 0)
            up(a, -d, k.x, -d)
        } else {
            up(a, -d, b, -d)
            S.remove(at: 3)
            up(b, -d, b, 0)
        }
        each { m, l in for s in S { m.sheet(s.0, s.1, s.2, s.3, Fit.step[l], s.4, s.5) } }
        for s in S { solid.quad(s.0, s.1, s.2, s.3, .flat, s.6) }
        if let c = dado {
            box(a, b, y0, 1.05, -d, -d + 0.03, .wood, c, 3)
            each { m, l in
                for (x, f) in [(a, true), (b, false)] {
                    let k: Float = f ? x + 0.03 : x - 0.03
                    if f {
                        m.sheet(V3(k, y0, 0), V3(k, y0, -d), V3(k, 1.05, -d), V3(k, 1.05, 0), Fit.step[l], .wood, c)
                    } else {
                        m.sheet(V3(k, y0, -d), V3(k, y0, 0), V3(k, 1.05, 0), V3(k, 1.05, -d), Fit.step[l], .wood, c)
                    }
                }
            }
        }
    }
    func lamp(_ p: V3, _ i: Float = 1) { lamps.append((p, i)) }
    static let lampSides = 24

    // Share the rings and both poles. Negative u marks opal glass in the surface pass.
    private func opal(_ m: Mesh, _ c: V3, _ r: Float, _ colour: V3, cap: Bool = false) {
        let n = Fit.lampSides, rows = cap ? 3 : n / 2
        let bottom = m.add(c - V3(0, cap ? r * 0.24 : r, 0), V3(0, -1, 0), V2(-1, 0), colour)
        var last = bottom
        for j in 1...rows {
            let a = .pi * Float(j) / Float(cap ? 2 * rows : rows)
            if j == rows && !cap {
                let top = m.add(c + V3(0, r, 0), V3(0, 1, 0), V2(-1, 0), colour)
                for i in 0..<n { m.tri(last + UInt32(i), top, last + UInt32((i + 1) % n), .signal) }
                break
            }
            let start = UInt32(m.v.count)
            for i in 0..<n {
                let b = 2 * Float.pi * Float(i) / Float(n)
                let normal = V3(sin(a) * cos(b), -cos(a), sin(a) * sin(b))
                var p = normal * r
                if cap { p.y *= 0.24 }
                _ = m.add(c + p, normal, V2(-1, 0), colour)
                let k = UInt32(i), l = UInt32((i + 1) % n)
                if j == 1 {
                    m.tri(bottom, start + k, start + l, .signal)
                } else {
                    m.tri(last + k, start + k, start + l, .signal)
                    m.tri(last + k, start + l, last + l, .signal)
                }
            }
            last = start
        }
    }

    /// spotlights along the ceiling
    func spots(_ n: Int, z: Float, _ i: Float = 1, col: V3 = V3(1, 0.86, 0.66), rail: Bool = true) {
        if rail { box(-w / 2 + 0.3, w / 2 - 0.3, h - 0.05, h, z - 0.02, z + 0.02, .iron, V3(0.05, 0.05, 0.05), 13, upTo: 1) }
        for k in 0..<n {
            let x = -w / 2 + w * (Float(k) + 0.5) / Float(n)
            each { m, l in
                if l < 2 {
                    m.lathe(
                        V3(x, h - 0.20, z), [V2(0.034, 0), V2(0.040, 0.02), V2(0.036, 0.12), V2(0.0, 0.13)], l == 0 ? Fit.lampSides : 6,
                        .iron,
                        V3(0.06, 0.06, 0.06))
                } else {
                    m.beam(V3(x, h, z), V3(x, h - 0.195, z), 0.06, .iron, V3(0.06, 0.06, 0.06))
                }
                if l == 0 {
                    opal(m, V3(x, h - 0.20, z), 0.034, col, cap: true)
                    return
                }
                m.quad(
                    V3(x - 0.03, h - 0.195, z - 0.03), V3(x + 0.03, h - 0.195, z - 0.03), V3(x + 0.03, h - 0.195, z + 0.03),
                    V3(x - 0.03, h - 0.195, z + 0.03), .signal, col * 5)
            }
            lamp(V3(x, h - 0.24, z), i)
        }
    }
    /// a hanging lamp; shade profile from below
    func pendant(_ x: Float, _ y: Float, _ z: Float, _ prof: [V2], _ m: M, _ c: V3, glow: V3, r bulb: Float = 0.05, _ i: Float = 1) {
        each { q, l in
            let n = [Fit.lampSides, 10, 6][l]
            q.lathe(V3(x, y, z), prof, n, m, c)
            q.lathe(V3(x, y + 0.004, z), prof.map { V2(max($0.x - 0.004, 0), $0.y - 0.003) }.reversed(), n, .flat, c * 0.5 + glow * 0.3)
            if l == 0 {
                opal(q, V3(x, y + 0.02, z), bulb, glow)
            } else {
                q.lathe(
                    V3(x, y + 0.02, z),
                    [V2(0.002, -bulb), V2(bulb * 0.8, -bulb * 0.6), V2(bulb, 0), V2(bulb * 0.7, bulb * 0.7), V2(0.002, bulb)], 6,
                    .signal, glow * 5)
            }
            q.beam(V3(x, y + prof.last!.y, z), V3(x, h, z), 0.010, .iron, V3(0.04, 0.04, 0.04))
        }
        lamp(V3(x, y - 0.12, z), i)
    }
    /// opal globe
    func globe(_ x: Float, _ y: Float, _ z: Float, _ r: Float, _ i: Float = 1, stem: Bool = true) {
        each { q, l in
            if l == 0 {
                opal(q, V3(x, y, z), r, V3(1, 0.84, 0.61))
            } else {
                let k = [10, 6, 4][l]
                q.lathe(
                    V3(x, y, z),
                    (0...k).map {
                        let a = Float($0) / Float(k) * .pi
                        return V2(max(sin(a) * r, 0.002), -cos(a) * r)
                    }, [18, 10, 6][l], .signal, V3(1.5, 1.12, 0.72))
            }
            if stem {
                q.beam(V3(x, y + r, z), V3(x, h, z), 0.018, .gold, V3(0.75, 0.55, 0.28))
                if l < 2 { q.cyl(V3(x, y + r - 0.01, z), 0.035, 0.04, l == 0 ? Fit.lampSides : 10, .gold, V3(0.75, 0.55, 0.28)) }
            }
        }
        lamp(V3(x, y - r - 0.06, z), i)
    }

    /// the one copy of a model on the graphics chip, and by how much its colours had to be dimmed to fit
    private static var made: [ObjectIdentifier: (Mesh, Geo, Float)] = [:]
    static func shared(_ g: Mesh) -> (Geo, Float) {
        lock.lock()
        defer { lock.unlock() }
        if let a = made[ObjectIdentifier(g)] { return (a.1, a.2) }
        let most = g.v.reduce(Float(1)) { $1.tint > 0 ? max($0, $1.r, $1.g, $1.b) : $0 }, m = Mesh()
        m.v = g.v
        m.idx = g.idx
        if most > 1 {
            for i in m.v.indices where m.v[i].tint > 0 {
                m.v[i].r /= most
                m.v[i].g /= most
                m.v[i].b /= most
            }
        }
        let q = m.geo()!
        made[ObjectIdentifier(g)] = (g, q, most)
        return (q, most)
    }
    static func clear() { made = [:] }
    /// takes over what was built in another frame, such as a side wall
    func take(_ q: Fit, _ p: V3, _ t: simd_quatf) {
        let T = simd_float4x4(translationQuat: p, t)
        for l in 0..<3 {
            lod[l].append(q.lod[l], T)
            stands[l] += q.stands[l].map { Ware(g: $0.g, p: t.act($0.p) + p, q: t * $0.q, s: $0.s, dye: $0.dye, show: $0.show) }
        }
    }
    /// things that stand in the near and in the middle version, once lit
    private(set) var stock: [[Stock]] = [[], []]

    /// works out how much lamplight and how much open air reaches every point, then hands out the three versions
    var map = ""
    func bake(_ name: String, _ gain: Float = 1) -> Int {
        let X = sample()
        // a few faces are cheaper as part of the room
        for l in 0..<2 {
            var n: [Ware.Key: Int] = [:]
            for s in stands[l] { n[s.key, default: 0] += s.g.faces }
            stands[l].removeAll { s in
                if s.show > 0 || n[s.key]! >= 260 { return false }
                lod[l].stamp(s.g, s.p, s.q, s.s, s.dye)
                return true
            }
        }
        // where there is room to stand
        room(X)
        walk = ShopGrid(X, X.b)
        if Fit.count {
            var o = "floor w \(w) d \(d) y0 \(y0)\n"
            var z: Float = -0.05
            while z > -d {
                o += String(format: "%5.2f ", z)
                var x = -w / 2
                while x < w / 2 {
                    o += X.taken(x, z, y0 + 0.08, y0 + 0.5) ? "#" : (X.taken(x, z, y0 + 0.5, y0 + 1.9) ? "+" : ".")
                    x += 0.1
                }
                o += "\n"
                z -= 0.1
            }
            map = o
        }
        let
            dirs: [V3] = (0..<12).map {
                let t = Float($0) * 2.39996, y = 1 - (Float($0) + 0.5) / 12 * 0.93, k = (1 - y * y).squareRoot()
                return V3(cos(t) * k, sin(t) * k, y)
            },
            L = lamps, F = fill
        func light(_ at: V3, _ n: V3) -> (Float, Float) {
            let p = at + n * 0.05
            let t = abs(n.y) < 0.9 ? simd_normalize(simd_cross(V3(0, 1, 0), n)) : V3(1, 0, 0), b = simd_cross(n, t)
            var o: Float = 0
            let above = n.y < -0.9 && at.y > h - 0.03  // the ceiling: no blotches from the lamps' own fittings
            if above {
                o = 0.92
            } else {
                for e in dirs { o += X.free(p, t * e.x + b * e.y + n * e.z, 0.42) }
                o = 0.12 + 0.88 * o / 12
            }
            var li: Float = 0
            for l in L {
                let e = l.p - p, r2 = simd_length_squared(e), c = simd_dot(e, n)
                if c <= 0 { continue }
                let r = r2.squareRoot(), k = l.i * c / r / (r2 + 0.35)
                if k > 0.01 { li += above ? k * 0.55 : k * X.free(p, e / r, r - 0.15) }
            }
            return (o, max((li * 1.5 + F * o) * gain, 0.0005))
        }
        var key = BakeKey.build ?? BakeKey(), bytes = 0
        key.add([w, d, h, F, gain])
        key.add(L.map { V4($0.p, $0.i) })
        key.add(X.b)
        for m in lod {
            key.add(m.v)
            bytes += m.v.count * 8
        }
        for l in 0..<2 {
            var ids: [Ware.Key: Int] = [:]
            key.add([stands[l].count])
            for s in stands[l] {
                if ids[s.key] == nil {
                    ids[s.key] = ids.count
                    key.add(s.g.v)
                }
                key.add([V4(s.p, Float(ids[s.key]!)), s.q.vector, V4(s.s, 0)])
                bytes += s.g.v.count * 2
            }
        }
        var cache = ShopLight(BakeKey.build == nil ? nil : ShopLight.home?.appendingPathComponent(name), key, bytes)
        for m in lod {
            if cache.hit {
                cache.take(m.v.count * 8) { p in
                    for i in m.v.indices {
                        let a = p.loadUnaligned(fromByteOffset: i * 8, as: V2.self)
                        m.v[i].a = a.x
                        m.v[i].lamp = a.y
                    }
                }
                continue
            }
            m.v.withUnsafeMutableBufferPointer { v in
                let v = v
                shareOut(v.count, 2000) {
                    for i in $0 {
                        let q = v[i], (o, li) = light(V3(q.px, q.py, q.pz), V3(q.nx, q.ny, q.nz))
                        v[i].a *= o
                        v[i].lamp = li
                    }
                }
            }
            if cache.url != nil { cache.put(m.v.map { V2($0.a, $0.lamp) }) }
        }
        stock = (0..<2).map { l in
            var by: [Ware.Key: [Ware]] = [:], order: [Ware.Key] = []
            for s in stands[l] {
                let k = s.key
                if by[k] == nil { order.append(k) }
                by[k, default: []].append(s)
            }
            return order.map { k in
                let g = by[k]![0].g, R = g.v.reduce(Float(0)) { max($0, simd_length(V3($1.px, $1.py, $1.pz))) }
                func begin(_ s: Ware) -> Float { -s.p.z - R * max(s.s.x, s.s.y, s.s.z) - 0.05 }
                let S = by[k]!.sorted { begin($0) < begin($1) }, (geo, most) = Fit.shared(g), n = g.v.count
                var notes: [GStand] = [], L = [UInt16](repeating: 0, count: cache.hit ? 0 : S.count * n)
                notes.reserveCapacity(S.count)
                for s in S {
                    let x = s.q.act(V3(s.s.x, 0, 0)), y = s.q.act(V3(0, s.s.y, 0)), z = s.q.act(V3(0, 0, s.s.z)),
                        c = simd_min(s.dye * most, V3(1, 1, 1))
                    notes.append(
                        GStand(
                            r0: V4(x.x, y.x, z.x, s.p.x), r1: V4(x.y, y.y, z.y, s.p.y), r2: V4(x.z, y.z, z.z, s.p.z), dye: (c.x, c.y, c.z),
                            light: UInt32(notes.count * n)))
                }
                if !cache.hit {
                    L.withUnsafeMutableBufferPointer { L in
                        let L = L
                        shareOut(L.count, 2000) {
                            for i in $0 {
                                let s = S[i / n], q = g.v[i % n], (o, li) = light(s.at(V3(q.px, q.py, q.pz)), s.dir(V3(q.nx, q.ny, q.nz)))
                                L[i] = Geo.lit(q.a * o, li)
                            }
                        }
                    }
                    cache.put(L)
                }
                let size = S.count * n * 2,
                    lit = cache.hit ? cache.take(size) { GPU.store($0, size) } : L.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) }
                return Stock(
                    geo: geo, notes: notes.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) }, light: lit, n: S.count, show: k.show,
                    half: w / 2, deep: S.map(begin))
            }
        }
        // what the room throws back at people: the mean over whatever stands or lies between hip and head
        var sum = V4.zero
        for q in lod[0].v where q.py > y0 + 0.7 && q.py < y0 + 2.1 {
            if abs(q.ny) < 0.4 { sum += V4(q.lamp, 1, 0, 0) } else if q.ny > 0.8 { sum += V4(0, 0, q.lamp, 1) }
        }
        if sum.y > 0 { walk?.glow.x = sum.x / sum.y }
        if sum.w > 0 { walk?.glow.y = sum.z / sum.w }
        stands = [[], [], []]
        for i in solid.v.indices { solid.v[i].lamp = 0.45 * gain }
        cache.save()
        // These backs face away from the window. Give them soft reflected light.
        lod[0].append(lining)
        return cache.hit ? bytes : -bytes
    }
}

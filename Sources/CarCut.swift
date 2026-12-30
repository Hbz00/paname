import Foundation
import simd

/// A body being cut up: the net of its surface, and the tools that open doors, lamps and glass in it. Distances: 0 beside you, 1 near, 2 down the street, 3 far
struct CarCut {
    typealias P = CarForm.P
    typealias Tri = CarForm.Tri
    typealias Cut = CarForm.Cut
    let hull: Hull, lod: Int
    var s: [Tri]
    init(_ h: Hull, _ lod: Int, _ cols: (Int, Int, Int), _ rows: Int) {
        hull = h
        self.lod = lod
        s = h.shell(cols, rows)
    }
    func of(_ k: Int...) -> [Tri] { s.filter { k.contains($0.k) } }

    /// the same near a line: d is the distance to it, `band` how wide the fine strip is on either side
    mutating func refine(_ size: Float, _ band: Float, in box: (V3) -> Bool, _ d: (V3) -> Float) {
        refine(size, len: { q, l in box(q) && abs(d(q)) < band + l * 0.55 })
    }
    mutating func refine(_ size: Float, _ ok: (V3) -> Bool) { refine(size, len: { q, _ in ok(q) }) }
    /// lays edges of the net exactly along g = c, so that a crease or a lip is a clean line, then puts those points back on the surface
    mutating func trace(_ levels: [Float], in box: (V3) -> Bool, _ g: (V3) -> Float) {
        for c in levels { open([0], nil, near: { box($0) && abs(g($0) - c) < 0.06 }) { g($0) - c } }
        let h = hull
        for i in s.indices where s[i].k == 0 {
            func fix(_ q: inout P) {
                if !box(q.p) { return }
                let v = g(q.p)
                if levels.contains(where: { abs(v - $0) < 0.0008 }) { q = h.snap(q.p) }
            }
            fix(&s[i].a)
            fix(&s[i].b)
            fix(&s[i].c)
        }
    }
    /// halves long edges where `ok`, and puts the new points on the true surface so that reflections stay clean
    mutating func refine(_ size: Float, len ok: (V3, Float) -> Bool) {
        let h = hull, z2 = size * size
        func mid(_ a: P, _ b: P) -> P? {
            let l2 = simd_distance_squared(a.p, b.p)
            if l2 <= z2 { return nil }
            let m: V3 = (a.p + b.p) * 0.5
            if !ok(m, l2.squareRoot()) { return nil }
            var q = h.snap(m)
            if a.p.x == 0 && b.p.x == 0 {
                q.p.x = 0
                q.n = simd_normalize(V3(0, q.n.y, q.n.z))
            }
            return q
        }
        var todo = Array(0..<s.count)
        for _ in 0..<6 {
            var next: [Int] = []
            for i in todo {
                let t = s[i], ab = mid(t.a, t.b), bc = mid(t.b, t.c), ca = mid(t.c, t.a)
                if ab == nil && bc == nil && ca == nil { continue }
                var used = false
                func put(_ a: P, _ b: P, _ c: P) {
                    let q = Tri(a: a, b: b, c: c, k: t.k)
                    if used {
                        next.append(s.count)
                        s.append(q)
                    } else {
                        s[i] = q
                        used = true
                        next.append(i)
                    }
                }
                func one(_ a: P, _ b: P, _ c: P, _ m: P) {
                    put(a, m, c)
                    put(m, b, c)
                }
                func two(_ a: P, _ b: P, _ c: P, _ m: P, _ n: P) {
                    put(m, b, n)
                    if simd_distance_squared(m.p, c.p) < simd_distance_squared(a.p, n.p) {
                        put(a, m, c)
                        put(m, n, c)
                    } else {
                        put(a, m, n)
                        put(a, n, c)
                    }
                }
                switch (ab, bc, ca) {
                case (nil, nil, nil): continue
                case let (m?, n?, q?):
                    put(t.a, m, q)
                    put(m, t.b, n)
                    put(q, n, t.c)
                    put(m, n, q)
                case let (m?, nil, nil): one(t.a, t.b, t.c, m)
                case let (nil, n?, nil): one(t.b, t.c, t.a, n)
                case let (nil, nil, q?): one(t.c, t.a, t.b, q)
                case let (m?, n?, nil): two(t.a, t.b, t.c, m, n)
                case let (nil, n?, q?): two(t.b, t.c, t.a, n, q)
                case let (m?, nil, q?): two(t.c, t.a, t.b, q, m)
                }
            }
            if next.isEmpty { break }
            todo = next
        }
    }
    /// everything of kind `from` with g < 0 becomes kind `to`; gives back the cut line
    @discardableResult mutating func open(_ from: Set<Int>, _ to: Int?, near ok: (V3) -> Bool = { _ in true }, _ g: (V3) -> Float) -> [Cut]
    { CarForm.split(&s, from, to, near: ok, g) }
    /// a shut line, 2w wide: a dark slot, and beside you also the small radius along both edges
    mutating func gap(_ from: Set<Int>, w: Float = 0.0019, to: Int = 9, near ok: @escaping (V3) -> Bool, _ g: @escaping (V3) -> Float) {
        let ww: Float = [w, max(w, 0.0026), 0.0042, 0.006][lod], roll: Float = 0.0024, sink: Float = lod == 0 ? 0.010 : 0
        func close(_ q: V3) -> Bool { ok(q) && abs(g(q)) < 0.08 }
        if lod == 0 { for c in [-ww - roll, ww + roll] { open(from, nil, near: close) { g($0) - c } } }
        for c in [-ww, ww] { open(from, nil, near: close) { g($0) - c } }
        if lod == 0 { open(from, nil, near: close, g) }
        for i in s.indices where from.contains(s[i].k) {
            let m: V3 = (s[i].a.p + s[i].b.p + s[i].c.p) / 3
            if !ok(m) { continue }
            let v = abs(g(m))
            if v > ww + roll + 0.0004 { continue }
            if v < ww {
                s[i].k = to
                if lod == 0 {
                    func dip(_ q: inout P) { if abs(g(q.p)) < ww * 0.4 { q.p -= q.n * sink } }
                    dip(&s[i].a)
                    dip(&s[i].b)
                    dip(&s[i].c)
                }
            } else if lod == 0 {
                func bend(_ q: inout P) {
                    let f = g(q.p)
                    if abs(abs(f) - ww) > 0.0005 { return }
                    let e: Float = 0.0015
                    var d = V3(
                        g(q.p + V3(e, 0, 0)) - g(q.p - V3(e, 0, 0)), g(q.p + V3(0, e, 0)) - g(q.p - V3(0, e, 0)),
                        g(q.p + V3(0, 0, e)) - g(q.p - V3(0, 0, e)))
                    d -= q.n * simd_dot(d, q.n)
                    let l = simd_length(d)
                    if l > 1e-7 {
                        let k: Float = f > 0 ? -0.62 : 0.62
                        q.n = simd_normalize(q.n + d / l * k)
                        q.p -= q.n * 0.0006
                    }
                }
                bend(&s[i].a)
                bend(&s[i].b)
                bend(&s[i].c)
            }
        }
    }
    /// pushes the kind `k` inward by a depth given for each point; normals follow
    mutating func press(_ k: Set<Int>, _ depth: (V3) -> Float) {
        for i in s.indices where k.contains(s[i].k) {
            func go(_ q: inout P) {
                let e: Float = 0.002, d = depth(q.p)
                if d == 0 { return }
                let T = simd_normalize(simd_cross(abs(q.n.y) < 0.8 ? V3(0, 1, 0) : V3(1, 0, 0), q.n)), B = simd_cross(q.n, T)
                let a = (depth(q.p + T * e) - depth(q.p - T * e)) / (2 * e), b = (depth(q.p + B * e) - depth(q.p - B * e)) / (2 * e)
                let p = q.p - q.n * d
                q.n = simd_normalize(q.n + T * a + B * b)
                q.p = p
            }
            go(&s[i].a)
            go(&s[i].b)
            go(&s[i].c)
        }
    }
}

extension Mesh {
    /// adds pieces of surface, on both sides of the car unless told otherwise. shade gives colour and occlusion for a point
    func lay(
        _ t: [CarForm.Tri], _ m: M, _ col: V3, sink: Float = 0, flip: Bool = false, uv: Float = 1, sides: [Float] = [1, -1],
        shade: ((V3, V3) -> (V3, Float))? = nil
    ) {
        struct Key: Hashable { var a: SIMD3<Int32>, b: SIMD3<Int32> }
        let keep = ao
        defer {
            ao = keep
            wind = 0
        }
        for s in sides {
            var ids: [Key: UInt32] = [:]
            ids.reserveCapacity(t.count)
            func id(_ q: CarForm.P) -> UInt32 {
                let p = q.p - q.n * sink
                let k = Key(a: SIMD3<Int32>(p * 20000, rounding: .toNearestOrEven), b: SIMD3<Int32>(q.n * 60, rounding: .toNearestOrEven))
                if let i = ids[k] { return i }
                let n = flip ? -q.n : q.n
                var c = col
                if let f = shade {
                    let r = f(p, n)
                    c = r.0
                    ao = r.1
                }
                if let f = grime { wind = f(p, n) }
                let u = abs(n.y) > 0.75 ? V2(p.z, p.x) : (abs(n.x) > abs(n.z) ? V2(p.z, p.y) : V2(p.x, p.y))
                let i = add(V3(p.x * s, p.y, p.z), V3(n.x * s, n.y, n.z), u * uv, c)
                ids[k] = i
                return i
            }
            for q in t {
                let a = id(q.a), b = id(q.b), c = id(q.c)
                if a == b || b == c || a == c { continue }
                if (s > 0) != flip { tri(a, b, c, m) } else { tri(a, c, b, m) }
            }
        }
    }
    /// a copy put in place with a turn: rx, then ry
    func place(_ at: V3, yaw: Float = 0, pitch: Float = 0, mirror: Bool = false, _ f: (Mesh) -> Void) {
        let b = Mesh()
        b.ao = ao
        b.tint = tint
        f(b)
        var t = simd_float4x4(simd_quatf(angle: yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: pitch, axis: V3(1, 0, 0)))
        t.columns.3 = V4(at, 1)
        append(b, t)
        if mirror {
            for i in b.v.indices {
                let x = b.v[i]
                b.v[i].px = -x.px
                b.v[i].nx = -x.nx
            }
            for k in b.idx.indices {
                var q = b.idx[k]
                for i in stride(from: 0, to: q.count, by: 3) { q.swapAt(i + 1, i + 2) }
                b.idx[k] = q
            }
            var u = simd_float4x4(simd_quatf(angle: -yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: pitch, axis: V3(1, 0, 0)))
            u.columns.3 = V4(-at.x, at.y, at.z, 1)
            append(b, u)
        }
    }
    /// a flat plate with rounded corners, facing +z at c, with soft edges
    func slab(_ c: V3, _ w: Float, _ h: Float, _ t: Float, _ r: Float, _ m: M, _ col: V3, seg: Int = 4) {
        var o: [V2] = []
        for (k, q) in [V2(1, 1), V2(-1, 1), V2(-1, -1), V2(1, -1)].enumerated() {
            for i in 0...seg {
                let a = (Float(k) + Float(i) / Float(seg)) * .pi / 2
                o.append(V2(q.x * (w - r) + cos(a) * r, q.y * (h - r) + sin(a) * r))
            }
        }
        let e = min(r, t) * 0.35
        func row(_ k: Float, _ z: Float) -> [V3] {
            let sx = (w - k) / w, sy = (h - k) / h
            return o.map { V3(c.x + $0.x * sx, c.y + $0.y * sy, c.z + z) }
        }
        let a = row(0, -t), b = row(0, -e), d = row(e, 0)
        weave([a, b, d], m, wrap: true, uv: { i, j in V2(o[j % o.count].x, o[j % o.count].y) }) { _, _ in (col, 1) }
        let i0 = add(c, V3(0, 0, 1), V2(0, 0), col)
        let ring = d.map { add($0, V3(0, 0, 1), V2($0.x, $0.y), col) }
        for j in ring.indices { tri(i0, ring[j], ring[(j + 1) % ring.count], m) }
    }
}

import simd
import Foundation

/// A tube of cloth put over a limb that hangs, twists or bends, and left to fall: what a sleeve or a trouser leg really does with the length it has too much.
struct Tube {
    var N = 40, M = 64, long: Float = 0.52  // points round and down
    var cut: (Float) -> Float = { _ in 0.06 }  // radius the cloth is cut to, by the share of its length
    var limb: (Float) -> Float = { _ in 0.045 }  // radius of the limb
    var bend: Float = 0, joint: Float = 0.5, twist: Float = 0  // angle of the joint, where it is, how far the end is turned
    var spare: Float = 0.06, push: Float = 0  // how much longer than the limb; how much of that is gathered below
    var slack: (Float, Float) -> V3 = { _, _ in .zero }  // surplus across, along and slanting at a place (turns, share)
    var stiff: Float = 0.2, warp: Float = 0.9, seed: UInt64 = 1, wind = V3(0, 0, 0), endTight: Float = 1, noise: Float = 0.0015,
        pinEnd = true
    var uneven: Float = 0.10
    // grip: friction on the skin; cuff: from there on a band keeps its shape; flat: depth of a trunk by its width; lift: how far the upper edge is pulled up on each side
    var gravity: Float = 0.00003, grip: Float = 0.5, cuff: Float = 0.94, flat: Float = 1, lift: (Float) -> Float = { _ in 0 }

    func axis(_ s: Float) -> (V3, V3) {
        let e = V3(0, -long * joint, 0), d1 = V3(0, -1, 0), d2 = V3(sin(bend), -cos(bend), 0)
        if s <= joint { return (d1 * (s * long), d1) }
        return (e + d2 * ((s - joint) * long), d2)
    }
    /// a smooth place on the cloth before it falls
    func start(_ u: Float, _ s: Float) -> V3 {
        let (c0, _) = axis(s), c = c0 + V3(0, lift(u) * smooth(0.5, 0, s), 0), w = smooth(joint - 0.10, joint + 0.10, s) * bend,
            x = V3(cos(w), sin(w), 0), z = V3(0, 0, 1)
        let a = u * 2 * .pi + twist * s, r = max(cut(s), limb(s) + 0.002)
        return c + (x * (cos(a) * flat) + z * sin(a)) * r
    }

    /// where this one has more cloth than there, in blots of some centimetres
    func blots() -> [(V2, Float, Float, Float)] {
        var r = RNG(seed &+ 99)
        return (0..<26).map { _ in (V2(r.f(), r.f()), r.r(0.10, 0.26), r.r(-0.5, 1) * uneven, r.r(-0.5, 0.5) * uneven) }
    }
    func run(_ levels: [(Int, Int)]) -> (p: [V3], N: Int, M: Int) {
        var N = self.N, M = self.M, p: [V3] = [], r = RNG(seed)
        for j in 0..<M {
            for i in 0..<N {
                p.append(start(Float(i) / Float(N), Float(j) / Float(M - 1)) + V3(r.r(-1, 1), r.r(-1, 1), r.r(-1, 1)) * noise)
            }
        }
        for (l, (steps, rounds)) in levels.enumerated() {
            if l > 0 {
                let N0 = N, M0 = M, o = p
                N *= 2
                M = M0 * 2 - 1
                p = []
                for j in 0..<M {
                    for i in 0..<N {
                        let a = i / 2, b = min(j / 2, M0 - 2), u = Float(i % 2) / 2, v = Float(j - b * 2) / 2
                        func q(_ i: Int, _ j: Int) -> V3 { o[j * N0 + i % N0] }
                        p.append(mix3(mix3(q(a, b), q(a + 1, b), u), mix3(q(a, b + 1), q(a + 1, b + 1), u), v))
                    }
                }
            }
            var old = p
            let dv = 1 / Float(M - 1), n = N * M, grav = gravity / Float(1 << (2 * l))
            var X = [Float](repeating: 0, count: n), Y = X, D = X, E = X, w = [Float](repeating: 1, count: n)
            let bl = blots()
            for j in 0..<M {
                let s = Float(j) * dv
                for i in 0..<N {
                    let u = Float(i) / Float(N), k = j * N + i
                    var t = slack(u, s)
                    let on = smooth(0, 0.08, s) * smooth(1, 0.9, s)
                    for b in bl {
                        var d = u - b.0.x
                        d -= d.rounded()
                        let e = d * d * 4 + (s - b.0.y) * (s - b.0.y) * 1.5, m = exp(-e / (b.1 * b.1)) * on
                        t.y += b.2 * m
                        t.x += b.3 * m * 0.35
                    }
                    let gather = spare * (1 - push) + spare * push * 3.2 * smooth(0.60, 0.80, s) * smooth(1.0, 0.94, s)
                    let x = 2 * .pi * cut(s) / Float(N) * (1 + t.x), y = long * dv * (1 + t.y + gather)
                    X[k] = x
                    Y[k] = y
                    let c = sqrt(x * x + y * y)
                    D[k] = c + t.z * x * y / c
                    E[k] = c - t.z * x * y / c
                }
            }
            for i in 0..<N {
                w[i] = 0
                if pinEnd { w[(M - 1) * N + i] = 0 }
            }
            // nobody's cloth is even: where it was sat on, washed and pressed it has given way
            let em = simd_normalize(axis(1).1 + V3(0, -1, 0)), el = axis(joint).0, dir2 = axis(1).1, L1 = long * joint,
                limbR = (0...64).map { limb(Float($0) / 64) }, gap: Float = 0.0016
            @inline(__always) func rad(_ s: Float) -> Float {
                let x = clampf(s, 0, 1) * 64, i = min(Int(x), 63)
                return mix(limbR[i], limbR[i + 1], x - Float(i))
            }
            p.withUnsafeMutableBufferPointer { p in
                old.withUnsafeMutableBufferPointer { old in
                    w.withUnsafeBufferPointer { w in
                        X.withUnsafeBufferPointer { X in
                            Y.withUnsafeBufferPointer { Y in
                                D.withUnsafeBufferPointer { D in
                                    E.withUnsafeBufferPointer { E in
                                        @inline(__always) func tie(_ a: Int, _ b: Int, _ l: Float, _ k: Float) {
                                            let d = p[b] - p[a], m = simd_length(d)
                                            let W = w[a] + w[b]
                                            if m < 1e-8 || W == 0 { return }
                                            let e = d * ((m - l) / m * k / W)
                                            p[a] += e * w[a]
                                            p[b] -= e * w[b]
                                        }
                                        @inline(__always) func far(_ a: Int, _ b: Int, _ l: Float, _ k: Float) {
                                            let d = p[b] - p[a], m = simd_length(d)
                                            let W = w[a] + w[b]
                                            if m < 1e-8 || m > l || W == 0 { return }
                                            let e = d * ((m - l) / m * k / W)
                                            p[a] += e * w[a]
                                            p[b] -= e * w[b]
                                        }
                                        for st in 0..<steps {
                                            let damp: Float = st > steps * 3 / 4 ? 0.80 : 0.96
                                            let c0 = Int(cuff * Float(M - 1)) + 1
                                            if cuff < 1 && l == 0 {
                                                for a in (c0 * N)..<n {
                                                    p[a] += (start(Float(a % N) / Float(N), Float(a / N) * dv) - p[a]) * 0.3
                                                }
                                            }
                                            for a in 0..<n where w[a] > 0 {
                                                let v = (p[a] - old[a]) * damp
                                                old[a] = p[a]
                                                p[a] += v + V3(0, -grav, 0) + wind
                                            }
                                            for rd in 0..<rounds {
                                                let up = (st + rd) & 1 == 0
                                                for jj in 0..<M {
                                                    let j = up ? jj : M - 1 - jj, o = j * N
                                                    for ii in 0..<N {
                                                        let i = up ? ii : N - 1 - ii, i1 = i + 1 == N ? 0 : i + 1, a = o + i
                                                        tie(a, o + i1, X[a], 0.9)
                                                        if j + 1 < M {
                                                            tie(a, a + N, Y[a], warp)
                                                            tie(a, o + N + i1, D[a], 0.25)
                                                            tie(o + i1, a + N, E[a], 0.25)
                                                        }
                                                    }
                                                }
                                                if rd >= rounds - 1 - 2 * l {
                                                    for j in 0..<M {
                                                        let o = j * N
                                                        for i in 0..<N {
                                                            let a = o + i, i2 = (i + 2) % N
                                                            far(a, o + i2, X[a] * 1.98, stiff)
                                                            if j + 2 < M { far(a, a + 2 * N, Y[a] * 1.99, stiff) }
                                                        }
                                                    }
                                                }
                                                for a in 0..<n where w[a] > 0 {
                                                    var q = p[a]
                                                    let s = Float(a / N) * dv
                                                    // the two halves of a bent limb press against each other where it folds
                                                    if abs(bend) > 0.9 {
                                                        let h = simd_dot(q - el, em)
                                                        if s < joint - 0.004 {
                                                            if h > -0.0008 { q -= em * (h + 0.0008) }
                                                        } else if s > joint + 0.004 {
                                                            if h < 0.0008 { q += em * (0.0008 - h) }
                                                        }
                                                    }
                                                    // out of the limb, with friction
                                                    if flat != 1 {
                                                        let c = V3(0, q.y, 0), d = q - c, m = simd_length(V2(d.x / flat, d.z)),
                                                            r = rad(-q.y / long) + gap
                                                        if m < r {
                                                            let v = d * (r / max(m, 1e-5) - 1),
                                                                nn = simd_normalize(V3(d.x / (flat * flat), 0, d.z))
                                                            q += v
                                                            let mv = q - old[a]
                                                            q -= (mv - nn * simd_dot(mv, nn)) * grip
                                                            p[a] = q
                                                        }
                                                        continue
                                                    }
                                                    let t1 = clampf(-q.y, -0.02, L1), c1 = V3(0, -t1, 0),
                                                        t2 = clampf(simd_dot(q - el, dir2), 0, long - L1 + 0.02), c2 = el + dir2 * t2,
                                                        d1 = q - c1, d2 = q - c2, m1 = simd_length(d1), m2 = simd_length(d2),
                                                        r1 = rad(t1 / long) + gap, r2 = rad((L1 + t2) / long) + gap
                                                    if m1 < r1 {
                                                        let nn = d1 / max(m1, 1e-5)
                                                        q += nn * (r1 - m1)
                                                        let mv = q - old[a]
                                                        q -= (mv - nn * simd_dot(mv, nn)) * grip
                                                    }
                                                    if m2 < r2 {
                                                        let nn = d2 / max(m2, 1e-5)
                                                        q += nn * (r2 - m2)
                                                        let mv = q - old[a]
                                                        q -= (mv - nn * simd_dot(mv, nn)) * grip
                                                    }
                                                    p[a] = q
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        return (p, N, M)
    }

    /// how far the cloth stands off its own smooth shape, on a picture W by H, in metres
    static func height(_ p: [V3], _ N: Int, _ M: Int, W: Int, H: Int, wide: Float, long: Float, reach: Float) -> [Float] {
        // the smooth shape: the same places evened out over some centimetres
        func even(_ a: [V3], _ ru: Int, _ rv: Int) -> [V3] {
            var a = a, b = a
            for _ in 0..<3 {
                for j in 0..<M {
                    for i in 0..<N {
                        var s = V3(0, 0, 0)
                        for d in -ru...ru { s += a[j * N + (i + d + N * 4) % N] }
                        b[j * N + i] = s / Float(2 * ru + 1)
                    }
                }
                for j in 0..<M {
                    let r = min(rv, j, M - 1 - j)
                    for i in 0..<N {
                        var s = V3(0, 0, 0)
                        for d in -r...r { s += b[(j + d) * N + i] }
                        a[j * N + i] = s / Float(2 * r + 1)
                    }
                }
            }
            return a
        }
        let ru = max(1, Int(reach / wide * Float(N) / 1.7)), rv = max(1, Int(reach / long * Float(M) / 1.7)), q = even(p, ru, rv)
        var h = [Float](repeating: 0, count: N * M)
        for j in 0..<M {
            for i in 0..<N {
                let a = j * N, du = q[a + (i + 1) % N] - q[a + (i + N - 1) % N],
                    dv = q[min(j + 1, M - 1) * N + i] - q[max(j - 1, 0) * N + i], n = simd_normalize(simd_cross(dv, du))
                h[a + i] = simd_dot(p[a + i] - q[a + i], n)
            }
        }
        // what the evening out itself took off a round thing is the same all along
        func low(_ a: [Float]) -> [Float] {
            var a = a, b = a
            for _ in 0..<2 {
                for j in 0..<M {
                    for i in 0..<N {
                        var s: Float = 0
                        for d in -ru...ru { s += a[j * N + (i + d + N * 4) % N] }
                        b[j * N + i] = s / Float(2 * ru + 1)
                    }
                }
                for j in 0..<M {
                    for i in 0..<N {
                        var s: Float = 0
                        for d in -rv...rv { s += b[min(max(j + d, 0), M - 1) * N + i] }
                        a[j * N + i] = s / Float(2 * rv + 1)
                    }
                }
            }
            return a
        }
        let m = low(h)
        for k in h.indices { h[k] -= m[k] }
        func cub(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float {
            b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
        }
        var o = [Float](repeating: 0, count: W * H)
        for y in 0..<H {
            let fy = Float(y) / Float(H - 1) * Float(M - 1), j = min(Int(fy), M - 2), b = fy - Float(j)
            for x in 0..<W {
                let fx = Float(x) / Float(W) * Float(N), i = Int(fx), a = fx - Float(i)
                func g(_ i: Int, _ j: Int) -> Float { h[min(max(j, 0), M - 1) * N + (i + N) % N] }
                func row(_ j: Int) -> Float { cub(g(i - 1, j), g(i, j), g(i + 1, j), g(i + 2, j), a) }
                o[y * W + x] = cub(row(j - 1), row(j), row(j + 1), row(j + 2), b)
            }
        }
        return o
    }
}

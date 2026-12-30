import Foundation
import simd

/// Finds what the front rows of buildings hide. Walls raise a skyline around the eye, from near to far;
/// anything that stays under the skyline built by strictly nearer walls cannot be seen.
final class Horizon {
    private static let N = 1440, bins = 360, step: Float = 4
    private static let dirs: [V2] = (0..<N).map {
        let a = (Float($0) + 0.5) * 2 * .pi / Float(N)
        return V2(sin(a), cos(a))
    }
    private var line = [Float](repeating: -99, count: N), testHead = [Int32](repeating: -1, count: bins),
        wallHead = [Int32](repeating: -1, count: bins)
    private var testNext: [Int32] = [], wallNext: [Int32] = []
    private(set) var blds: [Bool] = [], cells: [Bool] = [], chunks: [Bool] = []
    var hidden = 0
    /// several worlds share one skyline: where the numbers of each begin, and whose a number is
    private(set) var from: [(b: Int, c: Int, k: Int)] = []
    private var owner: [Int32] = [], seen = -1
    /// squares of ground in view, filled in by the caller, and which of them cannot be seen
    var fine: [(V3, Float)] = []
    private(set) var fineHid: [Bool] = []
    private var fineHead = [Int32](repeating: -1, count: bins), fineNext: [Int32] = []

    /// how the skyline rose in every direction: from which distance on (in steps of 4 m), and how steep it is there. With this a single thing can be looked up after `update`, wherever it stands
    private static let rises = 12
    private var far = [Int16](repeating: 0, count: N * rises), high = [Float](repeating: 0, count: N * rises),
        many = [UInt8](repeating: 0, count: N)
    /// the walls hide a ball from the eye of the last `update` when they stand at least `room` metres before it
    static var off = false
    func hides(_ e: V3, _ c: V3, _ r: Float, room: Float = 1) -> Bool {
        if Horizon.off { return false }
        let q = V2(c.x - e.x, c.z - e.z), d = simd_length(q), near = d - r
        if near < 8 { return false }
        let rise = c.y + r - e.y, slope = (rise > 0 ? rise / near : rise / (d + r)) + 0.004, a = atan2(q.x, q.y), h = asin(min(r / d, 1)),
            k = Float(Horizon.N) / (2 * .pi), last = min(Int((near - room) / Horizon.step), Horizon.bins)
        var i = Int(((a - h) * k).rounded(.down))
        let j = Int(((a + h) * k).rounded(.down))
        if j - i > Horizon.N / 3 { return false }
        while i <= j {
            let n = (i + 2 * Horizon.N) % Horizon.N
            var m = Int(many[n]) - 1
            while m >= 0 && Int(far[n * Horizon.rises + m]) > last { m -= 1 }
            if m < 0 || high[n * Horizon.rises + m] < slope { return false }
            i += 1
        }
        return true
    }

    /// the same for an upright box between `lo` and `hi`: closer than a ball round a long wall or a flat roof
    func hides(_ e: V3, _ lo: V3, _ hi: V3, room: Float = 1) -> Bool {
        if Horizon.off { return false }
        let nx = max(lo.x - e.x, 0, e.x - hi.x), nz = max(lo.z - e.z, 0, e.z - hi.z), near = (nx * nx + nz * nz).squareRoot()
        if near < 8 { return false }
        let fx = max(abs(lo.x - e.x), abs(hi.x - e.x)), fz = max(abs(lo.z - e.z), abs(hi.z - e.z)), rise = hi.y - e.y,
            slope = (rise > 0 ? rise / near : rise / (fx * fx + fz * fz).squareRoot()) + 0.004
        let m = V2((lo.x + hi.x) / 2 - e.x, (lo.z + hi.z) / 2 - e.z), k = Float(Horizon.N) / (2 * .pi),
            last = min(Int((near - room) / Horizon.step), Horizon.bins)
        func covered(_ i: Int) -> Bool {
            let n = (i + 2 * Horizon.N) % Horizon.N
            var m = Int(many[n]) - 1
            while m >= 0 && Int(far[n * Horizon.rises + m]) > last { m -= 1 }
            return m >= 0 && high[n * Horizon.rises + m] >= slope
        }
        // most of what can be seen shows its middle
        let mid = atan2(m.x, m.y)
        if !covered(Int((mid * k).rounded(.down))) { return false }
        var a: Float = 0, b: Float = 0
        for c in [V2(lo.x, lo.z), V2(lo.x, hi.z), V2(hi.x, lo.z), V2(hi.x, hi.z)] {
            let q = c - V2(e.x, e.z), d = atan2(q.x * m.y - q.y * m.x, q.x * m.x + q.y * m.y)
            a = min(a, d)
            b = max(b, d)
        }
        // one direction more on either side: a wall may end in the middle of one
        let i = Int(((mid + a) * k).rounded(.down)) - 1, j = Int(((mid + b) * k).rounded(.down)) + 1
        if j - i > Horizon.N / 3 { return false }
        return (i...j).allSatisfy(covered)
    }

    /// only walls this much nearer hide a square of ground: between two houses one sees the wall they share
    static let deep = ProcessInfo.processInfo.environment["DEEP"].flatMap { Float($0) } ?? 14
    private static func reach(_ p: V2, _ a: V2, _ b: V2) -> Float {
        let d = b - a, t = clampf(simd_dot(p - a, d) / max(simd_length_squared(d), 1e-6), 0, 1)
        return simd_distance(p, a + d * t)
    }
    private func under(_ e: V2, _ c: V2, _ r: Float, _ near: Float, _ rise: Float) -> Bool {
        let d = simd_distance(e, c)
        if near < 3 || r >= d { return false }
        let slope = rise > 0 ? rise / near : rise / (d + r), a = atan2(c.x - e.x, c.y - e.y), h = asin(min(r / d, 1)),
            k = Float(Horizon.N) / (2 * .pi)
        var i = Int(((a - h) * k).rounded(.down))
        let j = Int(((a + h) * k).rounded(.down))
        if j - i > Horizon.N / 3 { return false }
        while i <= j {
            if line[(i + 2 * Horizon.N) % Horizon.N] < slope + 0.004 { return false }
            i += 1
        }
        return true
    }
    private func raise(_ e: V2, _ y: Float, _ b: Bld, _ at: Int) {
        let p = b.a - e, q = b.b - e, k = Float(Horizon.N) / (2 * .pi)
        var a0 = atan2(p.x, p.y), a1 = atan2(q.x, q.y)
        if a1 - a0 > .pi { a1 -= 2 * .pi } else if a0 - a1 > .pi { a1 += 2 * .pi }
        if a0 > a1 { swap(&a0, &a1) }
        let w = q - p, c = p.x * w.y - p.y * w.x
        var i = Int((a0 * k - 0.5).rounded(.up))
        let j = Int((a1 * k - 0.5).rounded(.down))
        while i <= j {
            let n = (i + 2 * Horizon.N) % Horizon.N, u = Horizon.dirs[n], den = u.x * w.y - u.y * w.x
            if abs(den) > 1e-5 {
                let t = c / den
                if t > 0.5 {
                    let s = (b.top - y) / t
                    if s > line[n] {
                        line[n] = s
                        let o = n * Horizon.rises, m = Int(many[n])
                        if m > 0 && Int(far[o + m - 1]) == at {
                            high[o + m - 1] = s
                        } else if m < Horizon.rises {
                            far[o + m] = Int16(at)
                            high[o + m] = s
                            many[n] = UInt8(m + 1)
                        }
                    }
                }
            }
            i += 1
        }
    }
    func update(_ ws: [World], _ version: Int, _ eye: V3, _ vis: (V3, Float) -> Bool, open: Int = -1) {
        let last = Horizon.bins - 1
        hidden = 0
        if seen != version || from.count != ws.count {
            seen = version
            from = []
            var b = 0, c = 0, k = 0
            for w in ws {
                from.append((b, c, k))
                b += w.blds.count
                c += w.cells.count
                k += w.chunks.count
            }
            testNext = Array(repeating: -1, count: b + c + k)
            wallNext = Array(repeating: -1, count: b)
            blds = Array(repeating: false, count: b)
            cells = Array(repeating: false, count: c)
            chunks = Array(repeating: false, count: k)
            owner = []
            owner.reserveCapacity(b + c + k)
            for (i, w) in ws.enumerated() { for _ in w.blds.indices { owner.append(Int32(i)) } }
            for (i, w) in ws.enumerated() { for _ in w.cells.indices { owner.append(Int32(i)) } }
            for (i, w) in ws.enumerated() { for _ in w.chunks.indices { owner.append(Int32(i)) } }
        }
        let nb = blds.count, nc = cells.count
        for i in 0..<Horizon.N {
            line[i] = -99
            many[i] = 0
        }
        for i in 0...last {
            testHead[i] = -1
            wallHead[i] = -1
        }
        func at(_ d: Float) -> Int { min(Int(max(d, 0) / Horizon.step), last) }
        for (wi, w) in ws.enumerated() {
            let o = w.shift, e = V2(eye.x - o.x, eye.z - o.z), (b0, c0, k0) = from[wi]
            if let q = w.bound, !vis(q.0 + o, q.1 + 12) { continue }
            for (ci, cell) in w.bldCells.enumerated() {
                let (cc, cr) = w.bldBounds[ci]
                if !vis(cc + o, cr + 12) { continue }
                for j in cell {
                    let b = w.blds[j], i = b0 + j
                    blds[i] = false
                    if !vis(b.center + o, b.radius + 12) { continue }
                    let n = at(Horizon.reach(e, b.a, b.b))
                    testNext[i] = testHead[n]
                    testHead[n] = Int32(i)
                    let f = max(simd_distance(e, b.a), simd_distance(e, b.b))
                    // A glazed shop or an arcade breaks the continuous wall assumed by the skyline.
                    if f < 600 && i != open && !b.open {
                        let m = at(f) + 1
                        wallNext[i] = wallHead[m]
                        wallHead[m] = Int32(i)
                    }
                }
            }
            for i in w.cells.indices {
                cells[c0 + i] = false
                let c = w.cells[i]
                if !vis(c.0 + o, c.1) { continue }
                let n = at(simd_distance(e, V2(c.0.x, c.0.z)) - c.1), k = nb + c0 + i
                testNext[k] = testHead[n]
                testHead[n] = Int32(k)
            }
            for i in w.chunks.indices {
                chunks[k0 + i] = false
                let g = w.chunks[i]
                if g.flatR > (w.bound == nil ? 150 : 400) || !vis(g.center + o, g.radius) { continue }
                let n = at(simd_distance(e, V2(g.center.x, g.center.z)) - g.flatR), k = nb + nc + k0 + i
                testNext[k] = testHead[n]
                testHead[n] = Int32(k)
            }
        }
        let e = V2(eye.x, eye.z)
        while fineHid.count < fine.count {
            fineHid.append(false)
            fineNext.append(-1)
        }
        for i in 0...last { fineHead[i] = -1 }
        for i in fine.indices {
            let c = fine[i], n = at(simd_distance(e, V2(c.0.x, c.0.z)) - c.1 - Horizon.deep)
            fineNext[i] = fineHead[n]
            fineHead[n] = Int32(i)
        }
        for n in 0...last {
            var i = Int(wallHead[n])
            while i >= 0 {
                let wi = Int(owner[i]), w = ws[wi]
                raise(V2(eye.x - w.shift.x, eye.z - w.shift.z), eye.y, w.blds[i - from[wi].b], n)
                i = Int(wallNext[i])
            }
            i = Int(testHead[n])
            while i >= 0 {
                let wi = Int(owner[i]), w = ws[wi], e = V2(eye.x - w.shift.x, eye.z - w.shift.z)
                if i < nb {
                    let b = w.blds[i - from[wi].b]
                    blds[i] = under(
                        e, (b.a + b.b) * 0.5, simd_distance(b.a, b.b) * 0.5 + 1.2, Horizon.reach(e, b.a, b.b) - 1.2, b.hi - eye.y)
                    if blds[i] { hidden += 1 }
                } else if i < nb + nc {
                    let c = w.cells[i - nb - from[wi].c], p = V2(c.0.x, c.0.z)
                    cells[i - nb] = under(e, p, c.1, simd_distance(e, p) - c.1, c.0.y + c.1 - eye.y)
                } else {
                    let g = w.chunks[i - nb - nc - from[wi].k], p = V2(g.center.x, g.center.z)
                    chunks[i - nb - nc] = under(e, p, g.flatR, simd_distance(e, p) - g.flatR, g.hi - eye.y)
                }
                i = Int(testNext[i])
            }
            i = Int(fineHead[n])
            while i >= 0 {
                let c = fine[i], p = V2(c.0.x, c.0.z)
                fineHid[i] = under(e, p, c.1, simd_distance(e, p) - c.1, c.0.y + c.1 - eye.y)
                i = Int(fineNext[i])
            }
        }
    }
}

import Foundation
import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

@inline(__always) func v3(_ p: V2, _ y: Float) -> V3 { V3(p.x, y, p.y) }
@inline(__always) func cross2(_ a: V2, _ b: V2) -> Float { a.x * b.y - a.y * b.x }
/// Inward normal of a positively oriented polygon edge. Also "driver's right".
@inline(__always) func perp(_ a: V2) -> V2 { V2(-a.y, a.x) }
@inline(__always) func headingVec(_ h: Float) -> V2 { V2(sin(h), cos(h)) }
@inline(__always) func headingOf(_ d: V2) -> Float { atan2(d.x, d.y) }
@inline(__always) func len(_ a: V2) -> Float { simd_length(a) }
@inline(__always) func dist(_ a: V2, _ b: V2) -> Float { simd_distance(a, b) }
@inline(__always) func norm(_ a: V2) -> V2 {
    let l = simd_length(a)
    return l > 1e-6 ? a / l : V2(1, 0)
}
@inline(__always) func clampf(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
@inline(__always) func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func mix2(_ a: V2, _ b: V2, _ t: Float) -> V2 { a + (b - a) * t }
@inline(__always) func mix3(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
@inline(__always) func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clampf((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}
@inline(__always) func damp(_ a: Float, _ b: Float, _ rate: Float, _ dt: Float) -> Float { mix(a, b, 1 - exp(-rate * dt)) }
extension Array {
    /// gives back the room it took while it grew, up to half of all it holds. For lists that are finished and stay
    mutating func trim() {
        if capacity > count + count / 8 { self = withUnsafeBufferPointer { Array($0) } }
    }
}
func wrapPi(_ a: Float) -> Float {
    var x = a.truncatingRemainder(dividingBy: 2 * .pi)
    if x > .pi { x -= 2 * .pi }
    if x < -.pi { x += 2 * .pi }
    return x
}

struct RNG: RandomNumberGenerator {
    /// the moment of the launch, or SEED for tests that must run twice alike
    static let birth = ProcessInfo.processInfo.environment["SEED"].flatMap { UInt64($0) } ?? UInt64(Date().timeIntervalSince1970)
    /// for chances that belong to nobody
    static var dice = RNG(birth &+ 1)
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next() -> UInt64 {
        s = s &+ 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func f() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * f() }
    mutating func i(_ n: Int) -> Int { n <= 0 ? 0 : Int(next() % UInt64(n)) }
    mutating func chance(_ p: Float) -> Bool { f() < p }
    mutating func pick<T>(_ a: [T]) -> T { a[i(a.count)] }
}

// MARK: polygons

func polyArea(_ p: [V2]) -> Float {
    var a: Float = 0
    for i in 0..<p.count { a += cross2(p[i], p[(i + 1) % p.count]) }
    return a * 0.5
}
func polyCentroid(_ p: [V2]) -> V2 {
    var c = V2(0, 0)
    for q in p { c += q }
    return c / Float(max(p.count, 1))
}
func polyContains(_ p: [V2], _ q: V2) -> Bool {
    var inside = false
    var j = p.count - 1
    for i in 0..<p.count {
        let a = p[i], b = p[j]
        if (a.y > q.y) != (b.y > q.y) {
            let x = (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x
            if q.x < x { inside.toggle() }
        }
        j = i
    }
    return inside
}
func closestOnSeg(_ a: V2, _ b: V2, _ p: V2) -> (V2, Float) {
    let d = b - a
    let l2 = simd_length_squared(d)
    if l2 < 1e-8 { return (a, 0) }
    let t = clampf(simd_dot(p - a, d) / l2, 0, 1)
    return (a + d * t, t)
}

/// Convex polygon whose edges remember which source line produced them.
struct LPoly {
    var p: [V2]
    var e: [Int]
    var area: Float { p.count < 3 ? 0 : polyArea(p) }
    /// keep dot(n, x) >= d
    func clip(_ n: V2, _ d: Float, _ label: Int) -> LPoly {
        var op: [V2] = [], oe: [Int] = []
        let c = p.count
        if c < 3 { return LPoly(p: [], e: []) }
        for i in 0..<c {
            let a = p[i], b = p[(i + 1) % c]
            let da = simd_dot(n, a) - d, db = simd_dot(n, b) - d
            let ia = da >= 0, ib = db >= 0
            if ia {
                op.append(a)
                oe.append(e[i])
                if !ib {
                    op.append(a + (b - a) * (da / (da - db)))
                    oe.append(label)
                }
            } else if ib {
                op.append(a + (b - a) * (da / (da - db)))
                oe.append(e[i])
            }
        }
        // drop degenerate edges
        var rp: [V2] = [], re: [Int] = []
        for i in 0..<op.count {
            let nx = op[(i + 1) % op.count]
            if simd_distance_squared(op[i], nx) > 1e-4 {
                rp.append(op[i])
                re.append(oe[i])
            }
        }
        return rp.count < 3 ? LPoly(p: [], e: []) : LPoly(p: rp, e: re)
    }
}

func insetConvex(_ p: [V2], _ dists: [Float]) -> LPoly {
    var r = LPoly(p: p, e: Array(0..<p.count))
    for i in 0..<p.count {
        let a = p[i], b = p[(i + 1) % p.count]
        let n = perp(norm(b - a))
        r = r.clip(n, simd_dot(n, a) + dists[i], i)
        if r.p.isEmpty { break }
    }
    return r
}

/// Chamfer the corners of a convex polygon. Labels of cut corners are 1000 + source corner index when known.
func chamfer(_ q: LPoly, _ c: Float) -> LPoly {
    var r = q
    let n = q.p.count
    for i in 0..<n {
        let v = q.p[i]
        let nx = q.p[(i + 1) % n], pv = q.p[(i + n - 1) % n]
        let l1 = dist(v, nx), l2 = dist(v, pv)
        let e1 = (nx - v) / max(l1, 1e-4), e2 = (pv - v) / max(l2, 1e-4)
        let cosA = simd_dot(e1, e2)
        if cosA < -0.86 { continue }  // almost straight
        let cc = min(c * (cosA > 0.4 ? 1.7 : 1.0), 0.28 * min(l1, l2))
        if cc < 0.6 { continue }
        let bis = norm(e1 + e2)
        r = r.clip(bis, simd_dot(bis, v + e1 * cc), 1000 + q.e[i])
        if r.p.isEmpty { return r }
    }
    return r
}

/// Tiles the area between a polygon and its labelled inset. Returns for every outer edge (A,B,B',A').
func ringQuads(_ outer: [V2], _ inner: LPoly) -> [(Int, V2, V2, V2, V2)] {
    var out: [(Int, V2, V2, V2, V2)] = []
    let m = inner.p.count
    if m < 3 { return out }
    let n = outer.count
    for k in 0..<n {
        let a = outer[k], b = outer[(k + 1) % n]
        if let j = inner.e.firstIndex(of: k) {
            out.append((k, a, b, inner.p[(j + 1) % m], inner.p[j]))
        } else {
            var found: V2? = nil
            for back in 1..<max(n, 2) {
                let kk = (k + n - back) % n
                if let j = inner.e.firstIndex(of: kk) {
                    found = inner.p[(j + 1) % m]
                    break
                }
            }
            let q = found ?? inner.p[0]
            out.append((k, a, b, q, q))
        }
    }
    return out
}

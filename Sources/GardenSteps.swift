import Foundation
import simd

/// One coordinate system for the cut in the bank, the stone and the walking surface.
/// x runs along the parapet, y downhill from the gap.
struct GardenSteps {
    let id: Int
    let head: V2
    let across: V2
    let down: V2
    let width: Float
    let run: Float
    let high: Float
    let low: Float
    let count: Int
    var tread: Float { run / Float(count) }
    var rise: Float { (high - low) / Float(count) }
    var foot: V2 { head + down * run }

    init?(_ area: PlanArea, _ town: Town, _ ends: [V2]) {
        // The western flight crosses two tile boundaries. Use the same gap on all three tiles.
        let a: V2, b: V2, toe: V2
        func end(_ x: Float, _ y: Float) -> V2 {
            let p = V2(x, y)
            return ends.first { dist($0, p) < 0.1 } ?? p
        }
        switch area.id {
        case 5777:
            a = end(1450.4, 1031.2)
            b = end(1450.1, 1041.6)
            toe = V2(1438.9, 1035)
        case 5781:
            a = end(1269.7, 1023.3)
            b = end(1269.5, 1035)
            toe = V2(1279.4, 1028)
        case 5362:
            a = end(1284, 931.32)
            b = end(1290.1, 937.6)
            toe = V2(1297, 926)
        case 6145:
            a = end(1311.143, 1104.72)
            b = end(1311.643, 1094.36)
            toe = V2(1322.6, 1100)
        case 6147:
            a = end(1401.125, 1099.106)
            b = end(1400.66, 1107.705)
            toe = V2(1386.5, 1103)
        // One bank ends here. The two short flights further south have no parapet.
        case 5358:
            a = end(1450.4, 931.9)
            b = a + norm(V2(2.55, -5.87)) * 9.9
            toe = V2(1441.9, 922.65)
        case 6352:
            a = V2(1347.46, 1181.05)
            b = V2(1353.85, 1181.45)
            toe = V2(1351.5, 1166)
        case 6353:
            a = V2(1370.44, 1172.05)
            b = V2(1375.85, 1168.65)
            toe = V2(1367.55, 1161.45)
        default: return nil
        }
        id = area.id
        head = (a + b) / 2
        across = norm(b - a)
        width = dist(a, b) / 2
        let length = simd_dot(toe - head, perp(across))
        down = perp(across) * (length < 0 ? -1 : 1)
        run = abs(length)
        high = town.stand(head - down * 1.65, 0)
        low = town.stand(head + down * (run + 0.45), 0)
        guard high > low, low > 0 else { return nil }
        count = max(1, Int(((high - low) / 0.15).rounded()))
    }

    func local(_ p: V2) -> V2 { V2(simd_dot(p - head, across), simd_dot(p - head, down)) }
    func grade(_ q: V2, _ h: Float) -> Float {
        let gap = max(abs(q.x) - width, -q.y, q.y - run)
        let y = mix(high, low, clampf(q.y / run, 0, 1))
        return mix(y, h, clampf(gap / 3, 0, 1))
    }
    func level(_ q: V2, _ h: Float) -> Float? {
        guard abs(q.x) <= width + 3 && q.y >= -3 && q.y <= run + 3 else { return nil }
        if abs(q.x) < width && q.y >= 0 && q.y < run {
            return high - floor(q.y / tread) * rise
        }
        return grade(q, h)
    }

    func stone(_ m: Mesh, _ origin: V2) {
        let c = V3(0.93, 0.888, 0.79)
        func p(_ x: Float, _ y: Float) -> V2 { head - origin + across * x + down * y }
        for i in 0..<count {
            let a = Float(i) * tread, b = Float(i + 1) * tread, h = high - Float(i) * rise
            let r = width - 0.18
            let edge = b - 0.043
            m.flat(p(-r, a), p(r, a), p(r, edge), p(-r, edge), (h, h, h, h), .dressed, c)
            m.flat(p(-r, edge), p(r, edge), p(r, b), p(-r, b), (h, h, h - 0.008, h - 0.008), .dressed, c)
            m.wall(p(-r, b), p(r, b), h - rise - 0.01, h - rise - 0.01, h - 0.04, h - 0.04, out: down, .ashlar, c * 0.83)
            m.wall(p(-r, b), p(r, b), h - 0.04, h - 0.04, h - 0.008, h - 0.008, out: down, .dressed, c)
        }
        for s: Float in [-1, 1] {
            let x = s * width
            for side: Float in [-1, 1] {
                let u = x + side * 0.21
                m.wall(p(u, 0), p(u, run), high - 0.38, low - 0.38, high + 0.31, low + 0.31, out: across * side, .ashlar, c)
            }
            let a = x - 0.21, b = x + 0.21
            m.wall(p(a, run), p(b, run), low - 0.28, low - 0.28, low + 0.31, low + 0.31, out: down, .ashlar, c)
            m.wall(p(a, 0), p(b, 0), high - 0.28, high - 0.28, high + 0.31, high + 0.31, out: -down, .ashlar, c)
            let h = high + 0.41, l = low + 0.41
            m.flat(p(a, 0), p(b, 0), p(b, run), p(a, run), (h, h, l, l), .dressed, c)
            for side: Float in [-1, 1] {
                let u = x + side * 0.21
                m.wall(p(u, 0), p(u, run), high + 0.31, low + 0.31, h, l, out: across * side, .dressed, c)
            }
            m.wall(p(a, run), p(b, run), low + 0.31, low + 0.31, l, l, out: down, .dressed, c)
            m.wall(p(a, 0), p(b, 0), high + 0.31, high + 0.31, h, h, out: -down, .dressed, c)
        }
    }

    // Split the original triangles at the landings and cheeks. The outside edges keep the survey heights.
    func cut(_ m: Mesh, _ origin: V2, _ points: [V2], _ heights: [Float], _ mat: M, _ tint: V3, remaining: ArraySlice<GardenSteps> = [])
        -> Bool
    {
        let q = points.map { local($0 + origin) }
        let lo = simd_min(q[0], simd_min(q[1], q[2])), hi = simd_max(q[0], simd_max(q[1], q[2]))
        guard lo.x < width + 3 && hi.x > -width - 3 && lo.y < run + 3 && hi.y > -3 else { return false }
        var polys = [(0..<3).map { V3(q[$0], heights[$0]) }]
        func split(_ axis: Int, _ edge: Float) {
            guard lo[axis] < edge, hi[axis] > edge else { return }
            for i in polys.indices {
                let poly = polys[i]
                var left: [V3] = [], right: [V3] = []
                var a = poly.last!
                for b in poly {
                    let u = a[axis] - edge, v = b[axis] - edge
                    if u * v < 0 {
                        let p = mix3(a, b, u / (u - v))
                        left.append(p)
                        right.append(p)
                    }
                    if v <= 0 { left.append(b) }
                    if v >= 0 { right.append(b) }
                    a = b
                }
                if left.count >= 3 && right.count >= 3 {
                    polys[i] = left
                    polys.append(right)
                }
            }
        }
        for x in [-width - 3, -width, width, width + 3] { split(0, x) }
        for y in [-3, 0, run, run + 3] { split(1, y) }
        for poly in polys {
            let mid = poly.reduce(V3.zero, +) / Float(poly.count)
            let beside = mid.y > 0 && mid.y < run
            if beside && abs(mid.x) < width { continue }
            let grass = beside && abs(mid.x) < width + 3
            let p = poly.map { v3(head - origin + across * $0.x + down * $0.y, grade(V2($0.x, $0.y), $0.z)) }
            for j in 2..<p.count {
                let surface: M = grass ? .grass : mat
                let colour = grass ? V3(0.78, 0.94, 0.8) : tint
                // A long survey triangle can reach both of the southern flights.
                if !remaining.isEmpty {
                    let tri = [p[0], p[j - 1], p[j]]
                    let plan = tri.map { V2($0.x, $0.z) }
                    if remaining.indices.contains(where: { i in
                        remaining[i].cut(m, origin, plan, tri.map(\.y), surface, colour, remaining: remaining[(i + 1)...])
                    }) {
                        continue
                    }
                }
                m.triangle(p[0], p[j], p[j - 1], surface, colour)
            }
        }
        return true
    }
}

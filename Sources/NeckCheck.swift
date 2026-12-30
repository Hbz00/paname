import Foundation
import simd

/// Inspect the triangles that survive sewing, decimation and the trip through the closet.
enum NeckCheck {
    struct Counts {
        var vertices = 0, centres = 0, tested = 0, leaks = 0, rays = 0
        var thickness: Float = 0, rough: Float = 0, corner: Float = 0, spacing: Float = 0
        var reach = -Float.infinity, fold: Float = 0, upper: Float = 0
    }

    static func inspect(_ w: Persona, _ k: Cast.Skel, _ l: Int, _ v: [PV], _ sk: [UInt8], _ ix: [UInt32]) -> Counts? {
        let neck = k.at("Neck"), chest = k.at("Spine2"), pivot = k.pos[neck]
        let centre = V3(0, pivot.y, pivot.z * 0.8)
        let step = 1 << l, cols = 64 / step + 1, rows = 24 / step + 2
        let wrap = w.outfit.contains { $0.kind == .scarf }
        var result = Counts()
        // The wrap has its own continuous strip of UVs, ahead of the tails and fringe.
        let start = v.indices.first { i in
            v[i].aux >> 28 == 4 && abs(v[i].v - .pi * 0.085) < 1e-6 && i + cols * rows <= v.count
                && abs(v[i + cols - 1].v - 3 * .pi * 0.085) < 1e-6
        }
        if wrap && start == nil { return nil }
        let begin = start ?? v.count, end = begin + (wrap ? rows * cols : 0)
        let p = v.map { V3($0.px, $0.py, $0.pz) }
        if wrap && l == 0 {
            // Ignore the distance spent going round the neck. A step is a jump in height or radius.
            func profile(_ i: Int) -> V2 {
                let d = p[i] - centre
                return V2(simd_length(V2(d.x, d.z)), d.y)
            }
            for row in 0..<rows {
                let first = begin + row * cols
                for j in first..<(first + cols - 1) {
                    let d = simd_distance(profile(j), profile(j + 1))
                    result.fold = max(result.fold, d)
                    if row < rows / 2 { result.upper = max(result.upper, d) }
                }
            }
        }
        if w.outfit.contains(where: { $0.kind == .hood }) && l == 0 {
            // Both faces of the hood and the rolled cord that follows them in the mesh.
            let size = 17 * 45
            guard
                let last = v.indices.first(where: {
                    v[$0].aux >> 28 == 4 && abs(v[$0].u - (2 * .pi - 0.62) * 0.09) < 1e-6 && abs(v[$0].v - 0.24) < 1e-6
                }), last >= size - 1, last + size + 45 * 10 < v.count
            else { return nil }
            let left = abs(k.pos[k.at("L UpperArm")].x), right = abs(k.pos[k.at("R UpperArm")].x)
            for j in (last + 1 - size)...(last + size + 45 * 10) {
                result.reach = max(result.reach, abs(p[j].x) - (p[j].x > 0 ? left : right))
            }
        }
        if w.name == "f14" {
            guard let last = v.indices.first(where: { v[$0].aux >> 28 == 4 && abs(v[$0].u - 0.46) < 1e-6 && abs(v[$0].v - 0.12) < 1e-6 }),
                let first = (0...last).last(where: { v[$0].u == 0 }),
                let roll = (0..<first).last(where: { v[$0].u == 0 && abs(v[$0].v - 0.04) < 1e-6 })
            else { return nil }
            let width = last - first + 1
            guard width >= 41, first - roll >= 7 * width, (first - roll) % width == 0 else { return nil }
            for j in first...last {
                let d = simd_distance(p[j], p[j - width])
                result.thickness = max(result.thickness, abs(d - 0.004))
                if j != first && j != last {
                    result.rough = max(result.rough, simd_distance(p[j], (p[j - 1] + p[j + 1]) / 2))
                }
            }
            // Also keep the original 40-interval span for the midpoint test on the denser edge.
            func point(_ j: Int) -> V3 {
                let x = Float(j * (width - 1)) / 40, a = first + Int(x)
                return mix3(p[a], p[min(a + 1, last)], x - floor(x))
            }
            for j in 1..<40 {
                result.rough = max(result.rough, simd_distance(point(j), (point(j - 1) + point(j + 1)) / 2))
            }
            // From one lapel to the other, including the two transitions from stand to fall.
            let left = stride(from: first - width, to: roll, by: -width)
            let right = stride(from: roll + 2 * width - 1, to: first, by: width)
            let edge = Array(left) + Array(roll..<(roll + width)) + Array(right)
            for path in [edge, Array((first - width)..<first), Array(first...last)] {
                var previous: V3?
                for (a, b) in zip(path, path.dropFirst()) {
                    let d = p[b] - p[a], length = simd_length(d)
                    guard length > 1e-6 else { return nil }
                    result.spacing = max(result.spacing, length)
                    if let previous {
                        let bend = acos(clampf(simd_dot(previous, d / length), -1, 1))
                        result.corner = max(result.corner, bend * 180 / .pi)
                    }
                    previous = d / length
                }
            }
            return result
        }
        let nearby = stride(from: 0, to: ix.count, by: 3).compactMap { i -> SIMD3<Int>? in
            let a = Int(ix[i]), b = Int(ix[i + 1]), c = Int(ix[i + 2])
            if min(p[a].y, p[b].y, p[c].y) > pivot.y + 0.13 || max(p[a].y, p[b].y, p[c].y) < pivot.y - 0.16 { return nil }
            return SIMD3(a, b, c)
        }
        let cloth = nearby.filter { t in
            let kind = v[t.x].aux >> 28
            return t.x < begin && (kind == 0 || kind == 4)
        }
        let points = Set(cloth.flatMap { [$0.x, $0.y, $0.z] })
        let surface = nearby.filter { $0.x >= begin && $0.x < end }
        if wrap && (points.isEmpty || surface.isEmpty) { return nil }
        var above = [Int](repeating: 0, count: 256)
        for i in k.parent.indices {
            above[i] = i == neck ? 1 : i == chest ? 0 : k.parent[i] >= 0 ? above[k.parent[i]] : -1
        }
        let throat = nearby.filter { t in
            let code = v[t.x].aux >> 24
            return (code == 16 || code == 130) && min(p[t.x].y, p[t.y].y, p[t.z].y) <= pivot.y + 0.043
                && max(p[t.x].y, p[t.y].y, p[t.z].y) >= pivot.y + 0.012
        }
        for angle in -30...30 {
            // Work in chest space. The turn of the chest cancels for its children, except for the extra turn of the neck.
            let turn = simd_quatf(angle: Float(angle) * .pi / 180, axis: V3(0, 1, 0))
            let q = p.indices.map { i -> V3 in
                var x = p[i]
                for j in 0..<4 {
                    let b = i * 8 + j, a = above[Int(sk[b])]
                    if a == 0 || sk[b + 4] == 0 { continue }
                    let r = p[i] - (a == 1 ? pivot : k.pos[chest])
                    x += ((a == 1 ? turn : turn.inverse).act(r) - r) * (Float(sk[b + 4]) / 255)
                }
                return x - centre
            }
            if wrap {
                // Find the lower edge at the same azimuth, then ray-test the actual folds, including overhangs.
                let hem = end - cols
                var bins = [[SIMD3<Int>]](repeating: [], count: 64)
                func bin(_ y: Float) -> Int { min(63, max(0, Int((y + 0.16) * 200))) }
                for t in surface {
                    let a = bin(q[t.x].y), b = bin(q[t.y].y), c = bin(q[t.z].y)
                    for i in min(a, b, c)...max(a, b, c) { bins[i].append(t) }
                }
                func outside(_ x: V3) -> Bool {
                    if x.y < -0.16 { return false }
                    let d = V2(x.x, x.z)
                    for i in hem..<(end - 1) {
                        let a = q[i], b = q[i + 1], u = cross2(V2(a.x, a.z), d), z = cross2(d, V2(b.x, b.z))
                        if u > 0 || z > 0 || u + z == 0 { continue }
                        result.tested += 1
                        if x.y < mix(a.y, b.y, u / (u + z)) { return false }
                        let to = x + V3(x.x, 0, x.z) * 4
                        return !bins[bin(x.y)].contains { t in Fitting.cut(x, to, q[t.x], q[t.y], q[t.z]) != nil }
                    }
                    return false
                }
                for i in points where outside(q[i]) { result.vertices += 1 }
                for t in cloth where outside((q[t.x] + q[t.y] + q[t.z]) / 3) { result.centres += 1 }
            }
            if l == 2 { continue }
            // Look past the neck, not into its centre. Back faces cannot stop daylight.
            for i in 0..<24 {
                let a = (Float(i) + 0.5) * .pi / 12, out = V3(sin(a), 0, cos(a)), side = V3(out.z, 0, -out.x)
                let heights: [Float] = [0.012, 0.026, 0.043]
                let skin = throat.compactMap { t -> Float? in
                    for y in heights {
                        let from = V3(0, y, 0)
                        if let t = Fitting.cut(from, from + out, q[t.x], q[t.y], q[t.z]) { return t }
                    }
                    return nil
                }.min()
                guard let skin else { return nil }
                func sight(_ y: Float, _ rise: Float) {
                    let at = out * (skin + 0.006) + V3(0, y, 0)
                    let eye = at + side * 0.6 + V3(0, rise, 0), far = at - (eye - at) * 0.4
                    result.rays += 1
                    if !nearby.contains(where: { t in
                        let a = q[t.x], b = q[t.y], c = q[t.z]
                        return simd_dot(simd_cross(b - a, c - a), eye - a) > 0 && Fitting.cut(eye, far, a, b, c) != nil
                    }) {
                        result.leaks += 1
                    }
                }
                sight(0.006, 0.12)
                if wrap {
                    // Graze the rolled edge too. Some gaps are high above the base of the neck.
                    let row = begin + ((3 + step - 1) / step) * cols
                    func facing(_ j: Int) -> Float { simd_dot(out, simd_normalize(V3(q[j].x, 0, q[j].z))) }
                    let best = (row..<(row + cols)).max { facing($0) < facing($1) }!
                    sight(q[best].y - 0.008, 0.04)
                }
            }
        }
        return result
    }

    // A perspective depth buffer casts a ray per millimetre at the neck. Opaque backs are culled in Renderer.
    // Keep their hits separately so a ray with only a reverse hit still fails.
    private struct Sight {
        var rays = 0, daylight = 0, backs = 0, foreign = 0, skin = 0, views = 0
        mutating func measure(_ mat: UInt32, _ k: Cast.Skel, _ v: [PV], _ sk: [UInt8], _ ix: [UInt32]) {
            let neck = k.at("Neck"), head = k.at("Head"), pivot = k.pos[neck]
            let centre = pivot + V3(0, -0.025, 0.010)
            let width = 300, height = 260
            let cx = Float(width - 1) / 2, cy = Float(height - 1) / 2
            var bone = [Int](repeating: 0, count: 256)
            for i in k.parent.indices {
                let parent = k.parent[i]
                bone[i] = i == neck ? 1 : i == head ? 2 : k.name[i].contains("Clavicle") ? 3 : parent < 0 ? 0 : bone[parent]
            }
            var depth = [Float](repeating: 0, count: width * height)
            var reverse = [Bool](repeating: false, count: depth.count), id = [Int](repeating: -1, count: depth.count)
            var throat = reverse
            let positions = v.map { V3($0.px, $0.py, $0.pz) - centre }
            let near = stride(from: 0, to: ix.count, by: 3).filter {
                let p = positions[Int(ix[$0])]
                return abs(p.x) < 0.38 && abs(p.y) < 0.48
            }
            // Rest, both 60° turns, a 30° nod and a 30 mm shoulder lift. The head inherits the neck rotation.
            for pose in 0..<5 {
                let axis = pose == 3 ? V3(1, 0, 0) : V3(0, 1, 0)
                let angle: Float = pose == 3 ? .pi / 6 : pose == 1 ? .pi / 3 : pose == 2 ? -.pi / 3 : 0
                let turn = simd_quatf(angle: angle * 0.38, axis: axis)
                let nod = simd_quatf(angle: angle, axis: axis)
                let chin = k.pos[head] - pivot
                let p = positions.indices.map { i -> V3 in
                    let a = positions[i], r = a + centre - pivot
                    var x = a
                    for j in 0..<4 {
                        let b = i * 8 + j
                        if sk[b + 4] == 0 { continue }
                        let weight = Float(sk[b + 4]) / 255
                        switch bone[Int(sk[b])] {
                        case 1: x += (turn.act(r) - r) * weight
                        case 2: x += (nod.act(r - chin) + turn.act(chin) - r) * weight
                        case 3: if pose == 4 { x.y += 0.030 * weight }
                        default: break
                        }
                    }
                    return x
                }
                for view in 0..<7 {
                    views += 1
                    let yaw: Float = [0, .pi / 4, -.pi / 4, .pi / 2, -.pi / 2, .pi, 0][view]
                    let rise: Float = view == 6 ? .pi * 40 / 180 : 0
                    let right = V3(cos(yaw), 0, -sin(yaw)), out = V3(sin(yaw) * cos(rise), sin(rise), cos(yaw) * cos(rise))
                    let up = simd_cross(out, right)
                    let q = p.map { a -> V3 in
                        let z = 1 / (0.9 - simd_dot(a, out))
                        return V3(cx + 900 * simd_dot(a, right) * z, cy - 900 * simd_dot(a, up) * z, z)
                    }
                    depth.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
                    reverse.withUnsafeMutableBufferPointer { $0.update(repeating: false) }
                    for t in near {
                        let j = Int(ix[t]), a = q[j], b = q[Int(ix[t + 1])], c = q[Int(ix[t + 2])]
                        let y0 = max(0, Int(ceil(min(a.y, b.y, c.y)))), y1 = min(height - 1, Int(max(a.y, b.y, c.y)))
                        if y0 > y1 { continue }
                        let x0 = max(0, Int(ceil(min(a.x, b.x, c.x)))), x1 = min(width - 1, Int(max(a.x, b.x, c.x)))
                        let u = b - a, r = c - a, det = u.x * r.y - r.x * u.y
                        if x0 > x1 || det == 0 { continue }
                        let chart = V3(v[j].v * a.z, v[Int(ix[t + 1])].v * b.z, v[Int(ix[t + 2])].v * c.z)
                        for y in y0...y1 {
                            for x in x0...x1 {
                                let dx = Float(x) - a.x, dy = Float(y) - a.y
                                let h = (dx * r.y - dy * r.x) / det, m = (dy * u.x - dx * u.y) / det
                                if h < -1e-5 || m < -1e-5 || h + m > 1.00001 { continue }
                                let z = a.z + h * u.z + m * r.z, i = y * width + x
                                if det > 0 {
                                    reverse[i] = true
                                } else if z > depth[i] {
                                    depth[i] = z
                                    id[i] = j
                                    throat[i] = (1 - h - m) * chart.x + h * chart.y + m * chart.z >= 0.56 * z
                                }
                            }
                        }
                    }

                    // Flood from the border to separate outside air from holes enclosed by the silhouette.
                    var stack: [Int] = []
                    func exterior(_ i: Int) {
                        if depth[i] == 0 {
                            depth[i] = -1
                            stack.append(i)
                        }
                    }
                    for x in 0..<width {
                        exterior(x)
                        exterior(x + width * (height - 1))
                    }
                    for y in 0..<height {
                        exterior(y * width)
                        exterior(y * width + width - 1)
                    }
                    while let i = stack.popLast() {
                        for j in [i - width, i, i + width] where depth.indices.contains(j) {
                            if j % width != 0 { exterior(j - 1) }
                            if j % width != width - 1 { exterior(j + 1) }
                            exterior(j)
                        }
                    }
                    var section = [UInt8](repeating: 0, count: depth.count)
                    for i in depth.indices where depth[i] > 0 {
                        let a = v[id[i]], kind = a.aux >> 28
                        let point =
                            centre - pivot + out * (0.9 - 1 / depth[i])
                            + (right * (Float(i % width) - cx) + up * (cy - Float(i / width))) / (900 * depth[i])
                        if point.y > 0.060 || point.y < -0.140 || abs(point.x) > 0.115 || point.z < -0.095 || point.z > 0.155 { continue }
                        if kind == 1 || kind == 8 {
                            skin += 1
                            if a.aux >> 24 != 16 || a.aux & 255 != mat { foreign += 1 }
                            // The chin can pass in front of the shoulder in a nod.
                            if point.y <= 0.045 && point.z < 0.115 && (throat[i] || point.y < 0 || point.z < 0.065) { section[i] = 1 }
                        } else if kind == 0 || kind == 4 {
                            section[i] = 2
                        }
                        rays += 1
                    }
                    // Look across the whole opening between skin and cloth, without a limit on its width.
                    // Away from the torso two silhouettes can overlap in projection. For empty air require
                    // the lips to be within a neck radius in depth, or a reverse hit somewhere in the gap.
                    for step in [1, width] {
                        for i in step..<depth.count where depth[i] == 0 && depth[i - step] > 0 && section[i - step] > 0 {
                            var j = i
                            while j < depth.count && depth[j] == 0 { j += step }
                            if j >= depth.count || section[i - step] + section[j] != 3 { continue }
                            let gap = stride(from: i, to: j, by: step)
                            if abs(1 / depth[i - step] - 1 / depth[j]) > 0.040 && !gap.contains(where: { reverse[$0] }) { continue }
                            for h in gap { section[h] = 4 }
                        }
                    }
                    // Always require a solid neck and chest, even when a hole reaches the outside
                    // or is surrounded entirely by cloth. The shoulders are wider than the chest is deep.
                    for i in depth.indices where depth[i] <= 0 {
                        let x = Float(i % width) - cx, y = cy - Float(i / width)
                        let h = y * 0.001 * up.y - 0.025
                        let r = mix(30, 60 + 30 * abs(right.x), smooth(0.015, -0.070, h))
                        if section[i] != 4 && !(h > -0.12 && h < 0.04 && abs(x) < r) { continue }
                        if reverse[i] { backs += 1 } else { daylight += 1 }
                        rays += 1
                    }
                }
            }
        }
    }

    // Look for daylight, skin or an underlayer bounded by the same piece of cloth.
    // Use half-millimetre samples in the plane of the neckline. Only the nearest
    // front-facing triangle counts, even when a lining has the same weave as the coat.
    private static func slots(_ v: [PV], _ ix: [UInt32], _ neck: V3, _ l: Int) -> Int {
        let step = 1 << l, cols = 64 / step + 1, loopSize = cols * (24 / step + 2)
        // Identify the continuous UV strips of the loop and turned leaf. A scarf
        // and its coat can have identical weave numbers, as on Vesper.
        var wrap = 0..<0, collar = 0..<0
        for i in v.indices where v[i].aux >> 28 == 4 {
            if abs(v[i].v - .pi * 0.085) < 1e-6 && i + loopSize <= v.count && abs(v[i + cols - 1].v - 3 * .pi * 0.085) < 1e-6 {
                wrap = i..<(i + loopSize)
                break
            }
            if abs(v[i].u - 0.46) < 1e-6 && abs(v[i].v - 0.12) < 1e-6,
                let start = (0...i).last(where: { v[$0].u == 0 })
            {
                collar = (i + 1 - (i - start + 1) * (20 / step + 2))..<(i + 1)
                break
            }
        }
        let width = 560, height = 440  // 280 × 220 mm, looking slightly down onto the front seams
        var depth = [Float](repeating: -.infinity, count: width * height)
        var under = [Bool](repeating: false, count: depth.count)
        var garment = [UInt32](repeating: 0, count: depth.count)
        var cloth = [Int](repeating: 0, count: depth.count)
        let p = v.map { q -> V3 in
            let d = V3(q.px, q.py, q.pz) - neck
            return V3(280 + 2000 * d.x, 180 - 2000 * (d.y - 0.08 * d.z), d.z)
        }
        for i in stride(from: 0, to: ix.count, by: 3) {
            let j = Int(ix[i]), a = p[j], b = p[Int(ix[i + 1])], c = p[Int(ix[i + 2])]
            let y0 = max(0, Int(ceil(min(a.y, b.y, c.y)))), y1 = min(height - 1, Int(max(a.y, b.y, c.y)))
            if y0 > y1 { continue }
            let x0 = max(0, Int(ceil(min(a.x, b.x, c.x)))), x1 = min(width - 1, Int(max(a.x, b.x, c.x)))
            let u = b - a, t = c - a, det = u.x * t.y - t.x * u.y
            if x0 > x1 || det >= 0 { continue }
            let kind = v[j].aux >> 28
            let layer = wrap.contains(j) ? 3 : collar.contains(j) ? 4 : kind == 4 ? 2 : kind == 0 ? 1 : 0
            // A second face of the stand can poke through the leaf, just as
            // the tops of the tails can poke through the loop.
            let back = j - collar.count
            let inside =
                collar.contains(back) && j >= collar.upperBound && v[j].v < 0.04
                && v[back].v == v[j].v && v[back].u == v[j].u
            let tail = !wrap.isEmpty && j >= wrap.upperBound && kind == 4 && v[j].v > 1
            for y in y0...y1 {
                for x in x0...x1 {
                    let dx = Float(x) - a.x, dy = Float(y) - a.y
                    let h = (dx * t.y - dy * t.x) / det, k = (dy * u.x - dx * u.y) / det
                    if h < -1e-5 || k < -1e-5 || h + k > 1.00001 { continue }
                    let z = a.z + h * u.z + k * t.z, index = y * width + x
                    if z > depth[index] {
                        depth[index] = z
                        cloth[index] = layer
                        garment[index] = (v[j].aux >> 24) | (wrap.contains(j) || tail ? 0x100 : 0)
                        under[index] = inside || tail
                    }
                }
            }
        }
        // In each direction keep runs shorter than 12 mm between matching edges.
        // Measure the separation in depth too. A button or strap on top is not a hole.
        var across = [Int](repeating: 0, count: depth.count)
        var down = across
        func scan(_ stride: Int, _ marks: inout [Int]) {
            let rows = stride == 1 ? height : width, columns = stride == 1 ? width : height
            for row in 0..<rows {
                let base = row * (stride == 1 ? width : 1)
                var first = 0
                for col in 1..<columns {
                    let i = base + col * stride, j = base + first * stride
                    if cloth[i] == cloth[j] { continue }
                    defer { first = col }
                    if first == 0 || col - first >= 24 || cloth[i] == 0 || cloth[j - stride] != cloth[i]
                        || garment[j - stride] != garment[i]
                    {
                        continue
                    }
                    let length = Float(col - first) * 0.0005, dz = depth[j - stride] - depth[i]
                    if dz * dz + length * length >= 0.012 * 0.012 { continue }
                    let inner = under[j] && cloth[i] >= 3 && garment[j] == garment[i]
                    if !inner && (cloth[j] >= cloth[i] || depth[j] >= depth[j - stride] - 0.001 || depth[i - stride] >= depth[i] - 0.001) {
                        continue
                    }
                    for k in first..<col { marks[base + k * stride] = col - first }
                }
            }
        }
        scan(1, &across)
        scan(width, &down)
        // Count connected holes once. An open slit has parallel sides for longer
        // than it is wide. A V-neck or lapel notch opens out towards the mouth.
        // Discard isolated raster specks below one square millimetre.
        var count = 0
        for i in across.indices where across[i] + down[i] > 0 {
            var stack = [i], size = 0, both = 0
            var x0 = width, y0 = height, x1 = 0, y1 = 0, horizontal = 0, vertical = 0
            while let k = stack.popLast() {
                if across[k] + down[k] == 0 { continue }
                let x = k % width, y = k / width
                size += 1
                if across[k] > 0 && down[k] > 0 { both += 1 }
                horizontal = max(horizontal, across[k])
                vertical = max(vertical, down[k])
                across[k] = 0
                down[k] = 0
                x0 = min(x0, x)
                x1 = max(x1, x)
                y0 = min(y0, y)
                y1 = max(y1, y)
                if x > 0 { stack.append(k - 1) }
                if x + 1 < width { stack.append(k + 1) }
                if y > 0 { stack.append(k - width) }
                if y + 1 < height { stack.append(k + width) }
            }
            let w = x1 - x0 + 1, h = y1 - y0 + 1
            let slit = (horizontal > 0 && h >= 2 * horizontal) || (vertical > 0 && w >= 2 * vertical)
            let lining = under[i] && ((horizontal > 0 && h > horizontal) || (vertical > 0 && w > vertical))
            if size >= 4 && (both * 2 >= size || slit || lining) {
                count += 1
            }
        }
        return count
    }

    private static func seams(_ cast: Cast) -> [(Bool, String)] {
        let company = Cast.company + (Life.active ? [] : Town.wanted ? Crowd.keepers : Crowd.waiters + Crowd.keepers)
        cast.prepare(company)
        var meshes = 0, total = 0, failures: [String] = []
        var sight = Sight(), tested = 0, gaps: [String] = [], cost = [0, 0, 0]
        for w in company {
            guard let made = cast.finished([w]).first, made.geo.count == 3 else {
                failures.append(w.name + " missing meshes")
                continue
            }
            let k = cast.skel(w.body), neck = k.pos[k.at("Neck")]
            for (l, g) in made.geo.enumerated() {
                let p = (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self)
                let ix = g.order(g.opaque)
                guard g.vn > 0, !ix.isEmpty else {
                    failures.append("\(w.name) L\(l) missing geometry")
                    continue
                }
                let v = Array(UnsafeBufferPointer(start: p, count: g.vn))
                let n = slots(v, ix, neck, l)
                if n > 0 { failures.append("\(w.name) L\(l) × \(n)") }
                meshes += 1
                total += n
                guard let b = g.skin else { continue }
                let sk = (b.0.contents() + b.1).assumingMemoryBound(to: UInt8.self)
                let before = sight
                sight.measure(UInt32(cast.base(w.head, l).mats[1]), k, v, Array(UnsafeBufferPointer(start: sk, count: g.vn * 8)), ix)
                cost[l] = max(cost[l], Wardrobe.Lining(w, l, neck, v, ix).triangles)
                let air = sight.daylight - before.daylight, back = sight.backs - before.backs, other = sight.foreign - before.foreign
                if air + back + other > 0 { gaps.append("\(w.name) L\(l) \(air)/\(back)/\(other)") }
                if sight.skin > before.skin { tested += 1 }
            }
        }
        let complete = company.count >= 66 && tested == 3 * company.count && sight.views == 35 * tested
        // Before lining, 85,040 rays missed, 579,515 saw only backs and 3,259,283 used the body skin.
        // No extra triangles before this repair.
        return [
            Opening.check(cast, company),
            ShoulderCheck.check(cast, company),
            (
                company.count >= 66 && meshes == 3 * company.count && failures.isEmpty && total == 0,
                "\(total) neckline slots under 12 mm on \(company.count) people (\(meshes) meshes). " + failures.joined(separator: ", ")
            ),
            (
                complete && sight.daylight == 0 && sight.backs == 0 && sight.foreign == 0,
                "\(tested) necks at 0.9 m, \(sight.views) views. \(sight.daylight) misses and \(sight.backs) backs in \(sight.rays) rays, "
                    + "\(sight.foreign) wrong skin sources in \(sight.skin) samples. " + gaps.joined(separator: ", ")
            ),
            (
                complete && cost[0] <= 400 && cost[1] <= 100,
                "Extra lining triangles at most \(cost[0]) near, \(cost[1]) middle, \(cost[2]) far"
            )
        ]
    }

    static func check(_ ws: [Persona]) -> [(Bool, String)] {
        guard let cast = Cast.shared else { return [(false, "No cast for neck fitting")] }
        let zelie = Crowd.zelie
        var people = (ws + [zelie, Body.helmeted(zelie), Crowd.baron, Crowd.vesper]).filter { w in
            w.name == "f14" || w.outfit.contains { $0.kind == .scarf || $0.kind == .hood }
        }
        guard var bob = people.first(where: { $0.style == .long && $0.outfit.contains { $0.kind == .scarf } }) else {
            return [(false, "0 long-haired scarf wearers")]
        }
        bob.name += "~bob"
        bob.style = .bob
        people.append(bob)
        cast.prepare(people)
        var total = Counts(), models = 0, failures: [String] = []
        var jackets = 0, outside = 0
        var hood = -Float.infinity, scarfStep: Float = 0
        for w in people {
            let scarf = w.outfit.contains { $0.kind == .scarf }
            guard let made = cast.finished([w]).first, made.geo.count == 3,
                !scarf || (w.style != .long && w.style != .bob) || made.hair != nil
            else {
                failures.append(w.name)
                continue
            }
            for l in 0..<(scarf ? 3 : w.name == "f14" ? 1 : 2) {
                let g = made.geo[l]
                guard let sk = g.skin else {
                    failures.append(w.name)
                    continue
                }
                let v = (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self)
                let b = (sk.0.contents() + sk.1).assumingMemoryBound(to: UInt8.self)
                guard
                    let result = inspect(
                        w, cast.skel(w.body), l, Array(UnsafeBufferPointer(start: v, count: g.vn)),
                        Array(UnsafeBufferPointer(start: b, count: g.vn * 8)), g.order(g.opaque))
                else {
                    failures.append("\(w.name) L\(l) missing geometry")
                    continue
                }
                models += 1
                if w.name.hasPrefix("zelie") {
                    jackets += 1
                    outside += result.vertices + result.centres
                }
                total.vertices += result.vertices
                total.centres += result.centres
                total.tested += result.tested
                total.leaks += result.leaks
                total.rays += result.rays
                total.reach = max(total.reach, result.reach)
                total.fold = max(total.fold, result.fold)
                total.upper = max(total.upper, result.upper)
                if w.name == "m7" && l == 0 { hood = result.reach }
                if w.name.hasPrefix("zelie") { scarfStep = max(scarfStep, result.upper) }
                if w.name == "f14" {
                    total.corner = result.corner
                    total.spacing = result.spacing
                    total.thickness = result.thickness
                    total.rough = result.rough
                }
                if result.vertices + result.centres + result.leaks > 0 {
                    failures.append("\(w.name) L\(l) \(result.vertices) vertices, \(result.centres) centres, \(result.leaks) rays")
                }
            }
        }
        // Town8 has 34 meshes. Count f17 again for the bob, which uses the same clothes.
        // Zélie alone had 1,176 vertices and 3,765 centres outside, the same again in the helmet.
        // All scarves had 24,344 vertices and 39,817 centres outside. 458 of 67,344 rays escaped.
        // The f14 edge was 5.50 mm thick with a 3.82 mm midpoint error.
        let count = Body.count
        defer { Body.count = count }
        let hair = Fitting.tresses(people)
        return seams(cast) + [
            (
                failures.isEmpty && models >= 37,
                "\(models) neck meshes, including helmet, bob, long hair and hoods. " + failures.joined(separator: ", ")
            ),
            (jackets == 6 && outside == 0, "Zélie with and without helmet, \(outside) jacket crossings in \(jackets) meshes at 61 turns"),
            (
                total.tested > 0 && total.vertices + total.centres == 0,
                "Outside scarves, previously 24,344 vertices and 39,817 centres. "
                    + "Now \(total.vertices) vertices and \(total.centres) centres in \(total.tested) samples from −30° to +30°"
            ),
            (total.rays >= 67344 && total.leaks == 0, "Daylight through necklines in \(total.leaks) of \(total.rays) rays"),
            (
                total.rough > 0 && total.rough < 0.003 && total.thickness < 0.0001,
                String(format: "f14 fold, %.2f mm worst midpoint error, %.3f mm off 4 mm thick", total.rough * 1000, total.thickness * 1000)
            ),
            (
                total.corner > 0 && total.corner < 12 && total.spacing <= 0.00601,
                String(format: "f14 collar, largest corner %.1f°, longest edge segment %.2f mm", total.corner, total.spacing * 1000)
            ),
            (
                hood.isFinite && hood < -0.050 && total.reach < -0.030,
                String(
                    format: "Maximum hood reach past the shoulder joint, %.1f mm overall, %.1f mm on m7 (negative is inside)",
                    total.reach * 1000, hood * 1000)
            ),
            (
                scarfStep > 0 && scarfStep < 0.007 && total.upper < 0.010 && total.fold < 0.016,
                String(
                    format: "Largest scarf step, %.2f mm overall, %.2f mm in upper folds, %.2f mm in Zélie’s upper folds",
                    total.fold * 1000, total.upper * 1000, scarfStep * 1000)
            )
        ] + hair
    }
}

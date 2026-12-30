import simd
import Foundation

extension Cast {
    // The simplified scans have diagonals crossing the lip corner. Turn them before fitting or cutting the sockets.
    static func corners(_ b: Base, _ name: String, _ level: Int) {
        // Identify each diagonal by its ends on the shared UV chart, in thousandths.
        func turn(_ x: Int, _ y: Int, _ u: Int, _ v: Int, _ tip: Int = 0) {
            var pair: [(Int, UInt32, UInt32, UInt32)] = []
            func point(_ i: UInt32) -> SIMD2<Int> { SIMD2<Int>((b.uv[Int(i)] * 1000).rounded(.toNearestOrAwayFromZero)) }
            for t in b.code.indices where b.code[t] == Kind.face.rawValue << 4 {
                for j in 0..<3 {
                    let a = b.tri[t * 3 + j], p = point(a)
                    if p != SIMD2(x, y) && p != SIMD2(u, v) { continue }
                    let d = b.tri[t * 3 + (j + 1) % 3], c = b.tri[t * 3 + (j + 2) % 3]
                    if point(d) == (p == SIMD2(x, y) ? SIMD2(u, v) : SIMD2(x, y)) && (tip == 0 || point(c).y >= tip) {
                        pair.append((t * 3, a, d, c))
                    }
                }
            }
            guard pair.count == 2 else { return }
            let (i, a, d, c) = pair[0], (j, e, f, g) = pair[1]
            guard a == f && d == e else { return }
            b.tri[i...i + 2] = [c, a, g]
            b.tri[j...j + 2] = [g, d, c]
        }
        // Stop a long cheek edge reaching all the way from a moving corner to the socket.
        func divide(_ a: V2, _ d: V2) {
            guard let i = b.uv.indices.first(where: { b.role[$0] == 1 && simd_distance(b.uv[$0], a) < 0.001 }),
                let j = b.uv.indices.first(where: { b.role[$0] == 1 && simd_distance(b.uv[$0], d) < 0.001 })
            else { return }
            let n = UInt32(b.p.count)
            b.split(lining: false) { x, y in
                guard (x == i && y == j) || (x == j && y == i) else { return nil }
                if b.p.count == n {
                    b.p.append((b.p[i] + b.p[j]) * 0.5)
                    b.sk.append(b.blend(i, j))
                    b.uv.append((b.uv[i] + b.uv[j]) * 0.5)
                    b.n.append(simd_normalize(b.n[i] + b.n[j]))
                    b.weld.append(Int32(b.welds))
                    b.welds += 1
                    b.role.append(1)
                }
                return n
            }
        }
        switch (name, level) {
        case ("f11", 1): turn(427, 433, 486, 384)
        case ("f11", 2):
            turn(436, 476, 522, 364)
            turn(522, 364, 573, 433)
            divide(V2(0.4335, 0.2716), V2(0.4558, 0.4065))
        case ("m14", 1):
            turn(434, 411, 485, 387)
            turn(515, 387, 566, 411)
        case ("m14", 2):
            turn(456, 406, 535, 338)
            divide(V2(0.500, 0.487), V2(0.619, 0.345))
        case ("m05", 2): turn(456, 406, 545, 406)
        case ("m08", 1):
            turn(434, 338, 450, 414)
            turn(450, 414, 500, 466)
            turn(500, 466, 554, 424)
            turn(446, 396, 487, 375)
            turn(513, 375, 554, 396)
        case ("m08", 2):
            turn(456, 406, 500, 487)
            turn(446, 396, 513, 375)
        case ("b03", 1): turn(450, 414, 451, 401)
        case ("b03", 2):
            // Four faces share the same diagonal, one pair on each lip.
            turn(470, 404, 544, 406, 404)
            turn(470, 404, 511, 278)
            turn(470, 404, 500, 340)
            turn(470, 404, 544, 406)
        default: break
        }
    }

    // Reuse the bone sums across the four passes over each lip.
    private struct LipWeights {
        var sums = [Float](repeating: 0, count: 256)
        var used = [Int]()

        mutating func add(_ bone: Int, _ value: Float) {
            if value <= 0 { return }
            if sums[bone] == 0 { used.append(bone) }
            sums[bone] += value
        }
        mutating func pack() -> (UInt32, UInt32) {
            used.sort { sums[$0] == sums[$1] ? $0 < $1 : sums[$0] > sums[$1] }
            let n = min(4, used.count)
            var total: Float = 0
            for i in 0..<n { total += sums[used[i]] }
            var ids: UInt32 = 0, values: UInt32 = 0, left: UInt32 = 255
            for i in (0..<n).reversed() {
                let id = used[i]
                let value = i == 0 ? left : min(left, UInt32(sums[id] / total * 255))
                left -= value
                ids |= UInt32(id) << (8 * i)
                values |= value << (8 * i)
            }
            for id in used { sums[id] = 0 }
            used.removeAll(keepingCapacity: true)
            return (ids, values)
        }
    }

    // Relax across the cheek but along each lip. The two sides of the slit must still move independently.
    static func soften(
        _ b: Base, _ join: Base.Join, _ p: inout [V3], _ weights: inout [(UInt32, UInt32)], _ w: Persona, _ level: Int
    ) -> [Int: Int] {
        let rim = Set(join.seam.map(\.lip))
        guard let left = rim.min(by: { b.uv[$0].x < b.uv[$1].x }),
            let right = rim.max(by: { b.uv[$0].x < b.uv[$1].x })
        else { return [:] }
        var links: [Int: [Int]] = [:], line: [Int: [Int]] = [:]
        for t in b.code.indices where b.code[t] == Kind.face.rawValue << 4 {
            for j in 0..<3 {
                let i = Int(b.tri[t * 3 + j])
                if min(simd_distance(p[left], p[i]), simd_distance(p[right], p[i])) > 0.020 { continue }
                let a = Int(b.tri[t * 3 + (j + 1) % 3]), c = Int(b.tri[t * 3 + (j + 2) % 3])
                links[i, default: []] += [a, c]
                if rim.contains(i), rim.contains(a) {
                    line[i, default: []].append(a)
                    line[a, default: []].append(i)
                }
            }
        }
        let original = p
        if b.parents.isEmpty {
            for (i, list) in links where !rim.contains(i) && simd_distance(p[i], p[left]) < 0.015 {
                let uv = b.uv[i]
                if simd_distance(uv, V2(0.4702, 0.4132)) < 0.001 || simd_distance(uv, V2(0.450, 0.414)) < 0.001
                    || simd_distance(uv, V2(0.451, 0.401)) < 0.001
                {
                    p[i] = mix3(p[i], list.reduce(V3.zero) { $0 + original[$1] } / Float(list.count), 0.3)
                }
            }
            // The coarse triangles fan out at one lip vertex. Smooth in plan so the lips still meet.
            if w.streetFace {
                let point: V2
                switch (w.head, level) {
                case ("m14", 1): point = V2(0.470, 0.404)
                case ("f11", 1): point = V2(0.470, 0.413)
                case ("b03", 2): point = V2(0.544, 0.406)
                default: return [:]
                }
                for (i, list) in links where simd_distance(b.uv[i], point) < 0.00071 {
                    let mean = list.reduce(V3.zero) { $0 + p[$1] } / Float(list.count)
                    p[i] += (mean - p[i]) * V3(0.24, 0, 0.24)
                }
            }
            return [:]
        }
        var portions = LipWeights()
        for _ in 0..<4 {
            let q = p, sk = weights
            for (i, neighbors) in links {
                let corner = i == left || i == right
                let list = corner ? neighbors : line[i] ?? neighbors
                let distance = min(simd_distance(original[i], original[left]), simd_distance(original[i], original[right]))
                // Fade vertically before reaching the cheek fold.
                let band = smooth(0.021, 0.009, abs(b.uv[i].y - 0.407))
                if band == 0 { continue }
                let amount: Float = (corner ? 1 : 0.65) * smooth(0.020, 0.011, distance) * band
                var target = list.reduce(V3.zero) { $0 + q[$1] } / Float(list.count)
                if corner { target.z += 0.00014 }
                if rim.contains(i) { target.y = q[i].y }
                p[i] = mix3(q[i], target, amount)
                func add(_ j: Int, _ t: Float) {
                    let (bones, f) = sk[j]
                    for k in 0..<4 {
                        let a = Float(f >> (k * 8) & 255)
                        if a > 0 { portions.add(Int(bones >> (k * 8) & 255), t * a) }
                    }
                }
                let blend: Float = amount * (rim.contains(i) ? 0.55 : 0.85)
                add(i, 1 - blend)
                for j in list { add(j, blend / Float(list.count)) }
                weights[i] = portions.pack()
            }
        }
        // Leave the two tiny cheek triangles beside each f11 corner room to turn with a smile.
        if w.streetFace && w.head == "f11" {
            for i in links.keys where !rim.contains(i) {
                let uv = b.uv[i]
                if abs(abs(uv.x - 0.5) - 0.04455) < 0.0002 && abs(uv.y - 0.406) < 0.0015 {
                    p[i].y += uv.y < 0.406 ? 0.00051 : -0.00051
                }
            }
        }
        for (i, j) in join.seam { weights[i] = weights[j] }
        // Weld the tiny interior edge on both sides of f11. Keep the lip and lining seam intact.
        var weld: [Int: Int] = [:]
        for (i, list) in links where !rim.contains(i) && abs(b.uv[i].y - 0.407) < 0.003 && abs(b.uv[i].x - 0.5) > 0.035 {
            for j in list where !rim.contains(j) && b.uv[j].y > b.uv[i].y && simd_distance(b.uv[i], b.uv[j]) < 0.00021 {
                weld[i] = j
            }
        }
        return weld
    }

    // The scan binds a fifth of each corner to the jaw. Let the cheek take
    // that weight so opening the jaw cannot pull the ends of a smile down.
    static func smile(_ b: Base, _ join: Base.Join, _ p: inout [V3], _ sk: inout [(UInt32, UInt32)], _ k: Skel) {
        let rim = join.seam.map(\.lip)
        guard let left = rim.min(by: { p[$0].x < p[$1].x }), let right = rim.max(by: { p[$0].x < p[$1].x }),
            let middle = rim.min(by: { abs(p[$0].x) < abs(p[$1].x) })
        else { return }
        let line = rim.filter { abs(p[$0].x) < 0.003 }
        let centre = line.isEmpty ? p[middle] : line.reduce(V3.zero) { $0 + p[$1] } / Float(line.count)
        let ends = [p[left], p[right]]
        let corners = [UInt32(k.at("RMouthCorner")), UInt32(k.at("LMouthCorner"))]
        let up = UInt32(k.at("MUpperLip")), down = UInt32(k.at("MBottomLip"))
        let bow = ["R", "L"].map { UInt32(max(k.at($0 + "Upperlip"), k.at($0 + "UpperLip"))) }
        let base = [UInt32(k.at("RMouthBottom")), UInt32(k.at("LMouthBottom"))]
        let upper = Set(join.seam.filter { b.uv[$0.inside].x < 0.070 }.map(\.lip))
        var portions = LipWeights()
        let edge = Set(rim), coarse = b.parents.isEmpty
        for i in p.indices where b.role[i] == 1 {
            let d = p[i] - centre
            guard abs(d.y) < 0.031, abs(d.x) < 0.058, abs(d.z) < 0.044, abs(b.uv[i].x - 0.5) < 0.18 else { continue }
            let side = p[i].x < 0 ? 0 : 1
            let end = ends[side], radius = max(0.012, abs(end.x))
            let t = min(1, abs(p[i].x) / radius)
            let outside = max(0, abs(p[i].x) - radius)
            let band = smooth(0.030, 0, abs(d.y)) * smooth(0.034, 0, outside) * smooth(0.043, 0.018, abs(d.z))
            let rise =
                (centre.y + 0.00042 - end.y)
                / max(0.45, smooth(0.030, 0, abs(end.y - centre.y)) * smooth(0.043, 0.018, abs(end.z - centre.z)))
            p[i].y += rise * t * t * band
            if edge.contains(i) {
                let line = max(smooth(0.34, 0.14, t), smooth(0.56, 0.92, t))
                p[i].y = mix(p[i].y, centre.y + 0.00042 * t * t, coarse ? 1 : line)
            }
            // Leave the middle of the arch wide. Only the tip moves entirely with the corner.
            let arch = mix(t * t * (0.75 + 0.25 * t), 1, smooth(0.60, 0.90, t))
            let weight = coarse ? smooth(0.24, 1, t) : arch
            let corner = corners[side]
            // The simplified lower lip has a single fan between the rim and chin.
            let lower = coarse && b.uv[i].y > 0.408 && d.y > -0.007 && t < 0.94
            if edge.contains(i) || lower {
                let high = upper.contains(i)
                let lip = high ? up : down
                let q = UInt32((weight * 255).rounded())
                sk[i] = (corner | lip << 8, q | (255 - q) << 8)
                continue
            }
            // Grade the stretch from the slit to the skin using the two existing lip bones.
            let height = p[i].y - centre.y - 0.00042 * t * t
            let red = coarse ? 0 : smooth(0.019, 0.011, abs(height)) * smooth(0.010, 0, outside)
            if band * weight < 0.01 && red == 0 { continue }
            var rest: Float = 0
            let (ids, values) = sk[i]
            for slot in stride(from: 0, to: 32, by: 8) {
                let id = ids >> slot & 255
                if id != corner {
                    let share = Float(values >> slot & 255) / 255
                    rest += share
                    portions.add(Int(id), share * (1 - red))
                }
            }
            guard rest > 0.001 else { continue }
            let amount = min(0.9999, weight * band)
            portions.add(Int(corner), rest * amount / (1 - amount))
            if red > 0 {
                let outer = min(1, abs(height) / 0.012)
                // Near the corners the lower lip can sit above the centre line.
                let high = b.uv[i].y < 0.404 + 0.0023 * t * t
                let scale = red * rest
                portions.add(Int(high ? up : down), scale * (1 - outer))
                portions.add(Int(high ? bow[side] : base[side]), scale * outer)
            }
            sk[i] = portions.pack()
        }
        for (i, j) in join.seam { sk[i] = sk[j] }
    }

    // The left island is fixed to the jaw. Do not lower the tongue between the two rows.
    static func setTeeth(_ b: Base, _ join: Base.Join, _ p: inout [V3]) {
        let lower = Set(join.teeth.filter { b.uv[$0].x < 0.041 }.map { b.weld[$0] })
        let upper = Set(join.teeth.filter { b.uv[$0].x > 0.10 }.map { b.weld[$0] })
        for i in join.teeth {
            if lower.contains(b.weld[i]) {
                p[i].y -= 0.0034
                p[i].z -= 0.0025
            } else if upper.contains(b.weld[i]) {
                // The original upper teeth hide behind the modelled row, side teeth included, and up under the lip.
                p[i].z -= 0.0095
                p[i].y += 0.0035
            }
        }
    }

    /// the back of the mouth: without it one looks through an open mouth at the street behind
    func palate(_ street: Bool, _ o: inout Soup, _ k: Skel, _ p: [V3], _ b: Base, _ lips: [V3], _ lip: V3) {
        // narrow faces have narrow mouths: it must not come out through the cheeks
        var room: Float = 0.034
        for i in p.indices
        where b.role[i] == 1 && abs(p[i].y - lip.y + 0.006) < 0.020 && p[i].z > lip.z - 0.042 && p[i].z < lip.z - 0.018
            && abs(p[i].x) > 0.015 && abs(b.uv[i].x - 0.5) > 0.06
        { room = min(room, abs(p[i].x)) }
        let half = clampf(room - 0.005, 0.016, 0.029), c = V3(0, lip.y - 0.003, lip.z - 0.026), r = V3(half, 0.024, 0.027),
            jaw = UInt32(k.at("MJaw")), head = UInt32(k.at("Head"))
        let mat = b.mats[1]
        var id: [UInt32] = []
        // Two short chords at either end turn the corners without cutting a V into the edge.
        let samples: [Float] = [0, 0.042, 0.14, 0.5, 0.86, 0.958, 1]
        let widths: [Float] = [8.5, 6.5, 7.5, 7, 7, 9]
        let lengths: [Float] = [8.2, 7.85, 7.95, 7.85, 7.80, 7.75]
        let steps = 6 * widths.count, n = 2 * steps + 1
        var row: [UInt32] = []
        for i in 0...4 {
            let t = Float(max(0, i - 1)) / 3
            for j in -steps...steps {
                let k = min(abs(j) / 6, widths.count - 1)
                let f = samples[abs(j) - k * 6]
                let side: Float = j < 0 ? -1 : 1
                let a = side * (widths.prefix(k).reduce(0, +) + f * widths[k]) / 22.5
                let end = min(f, 1 - f), gap = smooth(0, 0.065, end)
                let joint = f < 0.5 ? k : k + 1
                let adjacent = lengths[min(widths.count - 1, max(0, f < 0.5 ? k - 1 : k + 1))]
                let notch = min(lengths[k], adjacent) - (joint < 2 ? 0.48 : 0.18)
                let long = 0.001 * mix(notch, lengths[k], end == 0 ? 0 : end < 0.10 ? 0.78 : 1)
                let u = V3(sin(a), 0, cos(a))
                let y = lip.y + (i == 0 ? 0.008 : 0.0055) - t * (long - (street ? 0.00055 : 0))
                let z = lip.z - 0.0093 - (1 - u.z) * (street ? 0.0195 : 0.0225) + 0.0008 * sin(t * 2.2) + 0.0004 * gap
                let normal = simd_normalize(u + V3(u.z, 0, -u.x) * (side * (f - 0.5) * 0.28 * gap) + V3(0, 0.10 - 0.25 * t, 0))
                row.append(
                    o.add(
                        V3(u.x * (street ? 0.0225 : min(0.0225, half * 0.90)), y, z), normal, V2(0.045, 0.70),
                        col: V3(mix(0.46, 1, gap) * mix(0.72, 1, t), i == 0 ? 1 : 0, 0), mat: mat, kind: .mouth, sub: 2,
                        sk: (head | head << 16 | jaw << 24, 255)))
            }
        }
        let back = Refine.setback(
            row.map { i in
                let v = o.v[Int(i)]
                return V3(v.px, v.py, v.pz)
            }, lips)
        for i in row { o.v[Int(i)].pz -= back }
        for i in 0..<4 {
            for j in 0..<(n - 1) {
                let a = row[i * n + j], b = row[i * n + j + 1], d = row[(i + 1) * n + j], f = row[(i + 1) * n + j + 1]
                o.o += [a, d, b, b, d, f]
            }
        }
        for i in 0...7 {
            let t = Float(i) / 7, b = mix(0.12, 1, t) * Float.pi / 2
            for j in 0..<16 {
                let a = Float(j) / 16 * 2 * .pi, u = V3(cos(a) * cos(b - 0.12 * (1 - t)), sin(a) * cos(b - 0.12 * (1 - t)), -sin(b)),
                    low = UInt32(255 * smooth(0.004, -0.012, u.y * r.y))
                id.append(
                    o.add(
                        c + u * r, -u, V2(0.045 + 0.02 * u.x, 0.700 + 0.01 * u.y), ao: 1, mat: mat, kind: .mouth,
                        sub: 1, sk: (head | jaw << 8, (255 - low) | low << 8)))
            }
        }
        for i in 0..<7 {
            for j in 0..<16 {
                let a = id[i * 16 + j], b = id[i * 16 + (j + 1) % 16], d = id[(i + 1) * 16 + j], f = id[(i + 1) * 16 + (j + 1) % 16]
                o.o += [a, b, d, b, f, d]
            }
        }
    }
}

import simd

/// The scan closes each socket with a fan to a point inside the ball. The opposite edges
/// are the actual opening, including the new samples inserted by Refine.
struct Lids {
    static let shut: Float = 0.72
    static let rise: Float = 0.21

    let centre: V3, axis: V3, radius: Float, side: Float
    let top: Int, bottom: Int, head: Int, openHeight: Float
    var upper: [Int] = [], lower: [Int] = []

    init(_ w: Persona, _ k: Cast.Skel, _ side: Float) {
        self.side = side
        let eye = w.eye(side), e = k.pos[k.at("LEye")], name = side > 0 ? "LEye" : "REye"
        centre = V3(side * abs(e.x), e.y, e.z) + eye.at
        axis = V3(cos(eye.turn), sin(eye.turn), 0)
        radius = (w.female ? 0.0155 : 0.0181) * w.headSize
        // The deep inner rim on b03 gains more height when projected off the ball.
        openHeight = w.female ? 0.00540 : (w.head == "b03" ? 0.00550 : 0.00578)
        head = k.at("Head")
        top = k.at(name + "BlinkTop")
        bottom = k.at(name + "BlinkBottom")
    }

    static func rim(_ b: Cast.Base, _ eye: V3) -> [Int] {
        var ring = Set<Int>()
        let poles = Set(b.p.indices.filter { b.role[$0] == 1 && simd_distance_squared(b.p[$0], eye) < 0.012 * 0.012 })
        for t in b.code.indices where b.code[t] == Cast.Kind.face.rawValue << 4 {
            let a = Int(b.tri[3 * t]), d = Int(b.tri[3 * t + 1]), f = Int(b.tri[3 * t + 2])
            if poles.contains(a) || poles.contains(d) || poles.contains(f) { ring.formUnion([a, d, f]) }
        }
        return ring.subtracting(poles).sorted { b.p[$0].x == b.p[$1].x ? $0 < $1 : b.p[$0].x < b.p[$1].x }
    }

    private func pair(_ row: [Int], _ p: [V3], _ x: Float) -> (Int, Int, Float) {
        let j = row.firstIndex { p[$0].x >= x } ?? row.count - 1
        let a = row[max(0, j - 1)], b = row[j]
        return (a, b, clampf((x - p[a].x) / max(1e-8, p[b].x - p[a].x), 0, 1))
    }

    private func skin(_ bone: Int, _ weight: Float) -> (UInt32, UInt32) {
        let q = UInt32((clampf(weight, 0, 1) * 255).rounded())
        return (UInt32(bone) | UInt32(head) << 8, q | (255 - q) << 8)
    }

    // Moving along a chord loses radius. Allow for the whole turn, including the heavier middle columns.
    private func clear(_ d: V3, _ weight: Float) -> V3 {
        let r = radius + 0.0013 + (1 - cos(Self.shut)) * weight * (1 - weight) * radius
        return d * max(1, r / max(1e-6, simd_length(d)))
    }

    mutating func fit(_ b: Cast.Base, _ eye: V3, _ p: inout [V3], _ sk: inout [(UInt32, UInt32)]) {
        let ring = Self.rim(b, V3(side * abs(eye.x), eye.y, eye.z))
        func weight(_ i: Int, _ bone: Int) -> Float { b.bones(i).first { $0.0 == bone }?.1 ?? 0 }
        upper = ring.filter { weight($0, top) > 0 }
        lower = ring.filter { weight($0, top) == 0 }
        guard upper.count >= 3, lower.count >= 2 else { return }

        // Set the resting aperture first. The oldest scans already hide much of the iris.
        let (a, d, f) = pair(upper, p, centre.x + side * radius * 0.065)
        let lift = openHeight - (mix(p[a].y, p[d].y, f) - centre.y)
        let moving = b.p.indices.filter { i in
            b.role[i] == 1 && p[i].x * side > 0 && abs(b.uv[i].y - 0.284) < 0.065 && (weight(i, top) > 0 || weight(i, bottom) > 0)
        }
        for i in moving {
            let x = abs(p[i].x - centre.x)
            p[i].y += lift * smooth(0.014, 0.003, x) * smooth(0, 0.48, weight(i, top))
        }
        upper.sort { p[$0].x < p[$1].x }
        lower.sort { p[$0].x < p[$1].x }
        let down = simd_quatf(angle: Self.shut, axis: axis), up = simd_quatf(angle: -Self.rise, axis: axis)
        func raised(_ i: Int) -> Float {
            let w = weight(i, bottom), v = clear(p[i] - centre, w)
            return mix(v.y, up.act(v).y, w)
        }
        // Solve the linear blend actually used by the vertex shader, with a small overlap at closure.
        var targets: [Int: Float] = [:]
        for i in upper {
            let (j, k, t) = pair(lower, p, p[i].x)
            let seam = mix(raised(j), raised(k), t) - 0.00072
            var w = weight(i, top)
            for _ in 0..<3 {
                let v = clear(p[i] - centre, w)
                w = clampf((v.y - seam) / max(0.001, v.y - down.act(v).y), 0, 1)
            }
            targets[i] = w
        }
        for i in moving {
            let (j, k, t) = pair(upper, p, p[i].x)
            let scale = mix(targets[j]! / weight(j, top), targets[k]! / weight(k, top), t)
            let high = targets[i] ?? min(1, weight(i, top) * scale)
            let bone = weight(i, top) > 0 ? top : bottom
            let w = bone == top ? high : weight(i, bottom)
            // Neither gaze nor a raised eyebrow should pull the margin off its seam.
            if ring.contains(i) || w > 0.30 {
                sk[i] = skin(bone, w)
            } else if bone == top {
                var q: [UInt32: Float] = [:]
                for (id, value) in b.bones(i) where id != top && id != head { q[UInt32(id)] = value }
                q[UInt32(top)] = w
                q[UInt32(head)] = max(0, 1 - q.values.reduce(0, +))
                sk[i] = Wardrobe.Fit.pack(q)
            }
        }
        for i in moving {
            let bone = weight(i, top) > 0 ? top : bottom
            var w: Float = 0
            for slot in stride(from: 0, to: 32, by: 8) where Int(sk[i].0 >> slot & 255) == bone {
                w = Float(sk[i].1 >> slot & 255) / 255
            }
            p[i] = centre + clear(p[i] - centre, w)
        }
    }

    // The open scan folds back on itself here. A radial normal follows the same
    // turn as the skin, even where the resting triangles face into the socket.
    func fold(_ uv: V2, _ p: V3, _ sk: (UInt32, UInt32), _ n: inout V3) -> V2 {
        let d = p - centre
        let x = abs(uv.x - 0.5) - 0.066
        let crease = 0.266 + 8 * x * x
        var weight: Float = 0
        for slot in stride(from: 0, to: 32, by: 8) where Int(sk.0 >> slot & 255) == top {
            weight += Float(sk.1 >> slot & 255) / 255
        }
        let edge = smooth(0.041, 0.023, abs(x)) * smooth(0.287, 0.279, uv.y) * smooth(-0.001, 0.002, d.y)
        let mask = edge * max(smooth(crease - 0.0045, crease + 0.001, uv.y), smooth(0, 0.13, weight))
        guard mask > 0 && d.z > 0.003 else { return .zero }
        let out = simd_normalize(V3(d.x, d.y * 0.80, d.z))
        n = simd_normalize(mix3(n, out, smooth(0.04, 0.86, mask)))
        // Spread the clean strip just under the crease by travel, not by the compressed scan UV.
        let donor = crease + 0.0017 + 0.0024 * weight
        return V2(mask, (donor - 0.26) * 32)
    }

    func shade(_ point: V3, _ p: [V3], _ sk: [(UInt32, UInt32)]) -> V3 {
        guard upper.count > 2 else { return V3(0.75, 0.7, 1) }
        let (i, j, t) = pair(upper, p, point.x)
        let y = mix(p[i].y, p[j].y, t) - centre.y
        let w = mix(Float(sk[i].1 & 255), Float(sk[j].1 & 255), t) / 255
        return V3(0.5 + y / 0.020, w, (mix(p[i].z, p[j].z, t) - centre.z) / 0.025)
    }
}

extension Lids {
    func margins(_ w: Persona, _ o: inout Cast.Soup, _ p: [V3], _ sk: [(UInt32, UInt32)]) {
        guard upper.count > 2, lower.count > 2 else { return }
        let dark = w.outfit.contains { $0.kind == .shades }
        let glasses = dark || w.outfit.contains { $0.kind == .glasses }
        var rng = RNG(Hair.seed(w.name) ^ (side > 0 ? 0x73D6 : 0x73D7))
        for high in [true, false] {
            let row = high ? upper : lower, sign: Float = high ? 1 : -1
            let x0 = p[row.first!].x, x1 = p[row.last!].x
            // The cut edge turns into the eye. Only the last millimetre carries the tear film.
            if !dark {
                for (j, i) in row.enumerated() {
                    let r = p[i] - centre, n = simd_normalize(r)
                    let inner = smooth(0.0022, 0, side > 0 ? p[i].x - x0 : x1 - p[i].x)
                    let lip = V3(side * inner * 0.0008, -sign * (0.00025 + inner * 0.00032), 0)
                    let w = Float(sk[i].1 & 255) / 255
                    let dir = simd_normalize(r + lip)
                    let turn = simd_quatf(angle: high ? Self.shut : -Self.rise, axis: axis)
                    let depth = simd_length(mix3(dir, turn.act(dir), w))
                    let end = centre + dir * ((radius + 0.00003) / depth)
                    let width = simd_distance(end, p[i])
                    let a = UInt32(o.v.count)
                    let wet = V3(high ? 1 : 0, min(1, 0.00115 / width), 0)
                    _ = o.add(p[i], n, V2(inner, 0), col: wet, mat: 0, kind: .lash, sub: 3, sk: sk[i])
                    let normal = simd_normalize(n - V3(0, sign * 1.7, 0))
                    _ = o.add(end, normal, V2(inner, 1), col: wet, mat: 0, kind: .lash, sub: 3, sk: sk[i])
                    if j > 0 {
                        let tri = [a - 2, a - 1, a, a, a - 1, a + 1]
                        o.o += high ? tri : tri.reversed()
                    }
                }
            }
            let count = high ? 78 : 36
            for j in 0..<count {
                let f = (Float(j) + rng.r(0.05, 0.95)) / Float(count)
                let t = mix(0.12, 0.97, f), x = mix(x0, x1, side > 0 ? t : 1 - t)
                let (a, b, u) = pair(row, p, x)
                let root = mix3(p[a], p[b], u)
                let weight = mix(Float(sk[a].1 & 255), Float(sk[b].1 & 255), u) / 255
                let bones = skin(high ? top : bottom, weight)
                let bow = 1 - 2.4 * (t - 0.58) * (t - 0.58)
                let length = rng.r(0.75, 1.14) * bow * (high ? (w.female ? 0.007 : 0.0054) : 0.0034)
                let out = side * (0.75 * t - 0.23 + rng.r(-0.15, 0.15))
                let along = simd_normalize(V3(out, sign * rng.r(0.2, 0.55), 1)) * min(length, glasses ? 0.0042 : 0.009)
                let span = simd_normalize(V3(1, 0, -out)) * rng.r(0.000055, 0.000105) * (high ? 1 : 0.62)
                let mid = root + along * 0.52 - V3(0, sign * length * 0.13, 0)
                let n = simd_normalize(root - centre), start = UInt32(o.v.count)
                for (h, q) in [root - span, root + span, mid - span * 0.65, mid + span * 0.65, root + along].enumerated() {
                    _ = o.add(q, n, V2(Float(h / 2) * 0.5, high ? 1 : 0), mat: 0, kind: .lash, sub: 4, sk: bones)
                }
                o.c += [start, start + 1, start + 2, start + 2, start + 1, start + 3, start + 2, start + 3, start + 4]
            }
        }
    }
}

extension Lids {
    // At 9 m the decimator kept as few as three points around the socket. At 26 m
    // it dropped the entire opening. Keep a narrow backing under the scan in both.
    func backing(_ o: inout Cast.Soup, _ p: [V3], _ sk: [(UInt32, UInt32)], _ eye: Int, _ mat: Int, _ level: Int) {
        guard upper.count >= 3 else { return }
        let count = level == 1 ? 10 : 6
        let up = V3(-axis.y, axis.x, 0), front = V3(0, 0, 1)
        let first = UInt32(o.v.count)
        for j in 0...count {
            let x = mix(-0.0105, 0.0115, Float(j) / Float(count)) * side
            let (a, b, t) = pair(upper, p, centre.x + x)
            let (c, d, u) = pair(lower, p, centre.x + x)
            let edge = mix3(p[a], p[b], t) - centre
            let low = mix3(p[c], p[d], u) - centre
            let w = mix(Float(sk[a].1 & 255), Float(sk[b].1 & 255), t) / 255
            let y = simd_dot(edge, up), z = simd_dot(low, up)
            func point(_ h: Float, _ r: Float) -> V3 {
                axis * x + up * h + front * max(0, r * r - h * h - x * x).squareRoot()
            }
            let col = shade(centre + axis * x, p, sk)
            let bones = UInt32(head) | UInt32(eye) << 8 | UInt32(top) << 16 | UInt32(head) << 24
            for h in [z, (y + z) * 0.5, y] {
                let q = point(h, radius - 0.00065) - axis * (x * 0.024)
                _ = o.add(centre + q, simd_normalize(q), .zero, col: col, mat: mat, kind: .eye, sub: side > 0 ? 1 : 0, sk: (bones, 255))
            }
            // Allow 0.2 mm plus the loss from blending. Keep the real edge's weights.
            let allowance = radius * (1 - cos(Self.shut)) * w * (1 - w)
            let lip = point(y, radius + 0.0002 + allowance)
            let closed = mix3(lip, simd_quatf(angle: Self.shut, axis: axis).act(lip), w)
            let seam = simd_dot(closed, up) + 0.0011
            let rise = clampf((seam - z) / (radius * Self.rise), 0, 1)
            let rows = [(y, w, top), (y + 0.001, w * 0.50, top), (y + 0.006, 0, top), (z, rise, bottom), (z - 0.005, 0, bottom)]
            for (j, row) in rows.enumerated() {
                let (h, f, bone) = row
                let r = j == 0 ? radius + 0.0002 + allowance : radius + 0.0017
                let q = point(h, r)
                let uv = V2(0.5 + side * 0.067 + x * 1.8, 0.284 - h * 1.9)
                _ = o.add(centre + q, simd_normalize(q), uv, col: .zero, mat: mat, kind: .lash, sub: 5, sk: skin(bone, f))
            }
            if j == 0 { continue }
            for row: UInt32 in [0, 1, 3, 4, 6] {
                let a = first + UInt32(j - 1) * 8 + row
                let tri = [a, a + 8, a + 1, a + 1, a + 8, a + 9]
                o.o += (side > 0) != (row == 6) ? tri : tri.reversed()
            }
        }
    }
}

extension Lids {
    // The last version sometimes has a single cheek triangle across the whole eye.
    // Restore the socket pole without changing the triangle's boundary.
    func socket(_ o: inout Cast.Soup) {
        for t in stride(from: 0, to: o.o.count, by: 3) {
            let a = o.o[t], b = o.o[t + 1], c = o.o[t + 2]
            if o.v[Int(a)].aux >> 24 != Cast.Kind.face.rawValue << 4 { continue }
            func point(_ i: UInt32) -> V2 {
                let q = o.v[Int(i)]
                return V2(q.px - centre.x, q.py - centre.y)
            }
            let x = point(a), y = point(b), z = point(c)
            if min(cross2(x, y), cross2(y, z), cross2(z, x)) <= 0 { continue }
            let v = o.v[Int(a)]
            let i = o.add(
                centre, V3(0, 0, 1), V2(0.5 + side * 0.067, 0.284), col: .zero, mat: Int(v.aux & 255), kind: .face,
                sk: (UInt32(head), 255))
            o.o[t + 2] = i
            o.o += [b, c, i, c, a, i]
            return
        }
    }
}

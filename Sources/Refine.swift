import simd

/// Maximum edge lengths in millimetres, measured before shaping.
enum Refine {
    static let lids: Float = 3
    static let nose: Float = 4
    static let lips: Float = 4
    static let ears: Float = 6
    static let cheek: Float = 8
    static let neck: Float = 12
    static let lining: Float = 9

    enum Zone: Int, CaseIterable {
        case lids, nose, lips, ears, cheek, neck
        var limit: Float {
            switch self {
            case .lids: return Refine.lids
            case .nose: return Refine.nose
            case .lips: return Refine.lips
            case .ears: return Refine.ears
            case .cheek: return Refine.cheek
            case .neck: return Refine.neck
            }
        }
    }

    static func zone(_ uv: V2) -> Zone? {
        let p = V2(abs(uv.x - 0.5), uv.y)
        if simd_length_squared((p - V2(0.070, 0.284)) / V2(0.050, 0.030)) < 1 { return .lids }
        if simd_length_squared((p - V2(0, 0.335)) / V2(0.055, 0.055)) < 1 { return .nose }
        if simd_length_squared((p - V2(0, 0.408)) / V2(0.070, 0.036)) < 1 { return .lips }
        if simd_length_squared((p - V2(0.262, 0.360)) / V2(0.050, 0.072)) < 1 { return .ears }
        if p.x < 0.21 && (0.20..<0.50).contains(p.y) { return .cheek }
        if p.x < 0.24 && (0.50...0.62).contains(p.y) { return .neck }
        return nil
    }

    // The two dental islands in the shared mouth texture.
    static func dental(_ u: V2) -> Bool {
        // The top row extends a little further at either end on m05.
        u.x < 0.14 && abs(u.y - 0.812) < (u.x > 0.11 ? 0.084 : 0.082)
    }

    // Leave room for both rows, including the edges between samples.
    static func setback(_ teeth: [V3], _ lips: [V3]) -> Float {
        var back: Float = 0
        for t in teeth {
            for p in lips where abs(p.x - t.x) < 0.002 && abs(p.y - t.y) < 0.002 {
                back = max(back, t.z - p.z + 0.0005)
            }
        }
        return back
    }

    // Project onto both tangent planes. Reduce the lift across sharp folds.
    static func curved(_ x: V3, _ y: V3, _ nx: V3, _ ny: V3) -> V3 {
        let m = (x + y) * 0.5
        let d = (nx * simd_dot(m - x, nx) + ny * simd_dot(m - y, ny)) * 0.25
        let scale = min(smooth(-0.25, 0.45, simd_dot(nx, ny)), 0.15 * simd_distance(x, y) / max(1e-9, simd_length(d)))
        return m - d * scale
    }
}

extension Cast.Base {
    // Keep the signed bend of the scanned surface. Store the four vertices
    // around each shared edge once, before the same scan is fitted many times.
    struct Hinge {
        let i, j, k, l: Int
        let angle: Float
        static func region(_ uv: V2) -> Int? {
            let a = abs(uv.x - 0.5), v = uv.y
            if v < 0.315 || v > 0.498 || a > 0.175 || (a < 0.065 && v < 0.432) { return nil }
            return v < 0.414 ? 2 : (a < 0.065 ? 0 : 1)
        }
        static func turn(_ axis: V3, _ u: V3, _ v: V3) -> Float {
            atan2(simd_dot(axis, simd_cross(v, u)), simd_dot(u, v))
        }
        static func angle(_ a: V3, _ b: V3, _ c: V3, _ d: V3) -> Float {
            let e = simd_normalize(b - a)
            return turn(e, simd_cross(e, c - a), simd_cross(d - a, e))
        }
    }
    func hingesOnFace() -> [Hinge] {
        var previous: [SIMD2<Int>: Int] = [:], out: [Hinge] = []
        for t in code.indices where code[t] == Cast.Kind.face.rawValue << 4 {
            let a = Int(tri[t * 3]), b = Int(tri[t * 3 + 1]), c = Int(tri[t * 3 + 2])
            for (i, j, k) in [(a, b, c), (b, c, a), (c, a, b)] where Hinge.region((uv[i] + uv[j]) * 0.5) != nil {
                let id = SIMD2(min(i, j), max(i, j))
                if let l = previous[id] {
                    let angle = Hinge.angle(p[i], p[j], p[k], p[l])
                    out.append(Hinge(i: i, j: j, k: k, l: l, angle: angle))
                } else {
                    previous[id] = k
                }
            }
        }
        return out
    }
    // A narrow triangle can magnify a smooth displacement. Distribute the
    // excess rotation along the four angle gradients, leaving the scan intact.
    func relax(_ points: inout [V3]) {
        var active = hinges
        for pass in 0..<32 {
            var done = true
            var next = [Hinge]()
            for h in active {
                let a = points[h.i], e = points[h.j] - a, u = points[h.k] - a, v = points[h.l] - a
                let r = 1 / simd_length_squared(e), axis = e * sqrt(r)
                let n = simd_cross(axis, u), m = simd_cross(v, axis)
                let change = Hinge.turn(axis, n, m) - h.angle
                if pass == 2 && abs(change) > 0.025 { next.append(h) }
                let error = change - clampf(change, -0.063, 0.063)
                if abs(error) < 0.0001 { continue }
                done = false
                let c = n / simd_length_squared(n), d = m / simd_length_squared(m)
                let b = -(c * simd_dot(e, u) + d * simd_dot(e, v)) * r
                let base = -(b + c + d)
                let length = simd_length_squared(base) + simd_length_squared(b) + simd_length_squared(c) + simd_length_squared(d)
                let scale = error / length
                points[h.i] -= base * scale
                points[h.j] -= b * scale
                points[h.k] -= c * scale
                points[h.l] -= d * scale
            }
            if done { break }
            if pass == 2 { active = next }
            if pass == 29 { active = hinges }
        }
    }

    func copyMesh() -> Cast.Base {
        let b = Cast.Base()
        b.p = p
        b.n = n
        b.uv = uv
        b.sk = sk
        b.role = role
        b.mats = mats
        b.weld = weld
        b.welds = welds
        b.tri = tri
        b.triRole = triRole
        b.code = code
        return b
    }

    func blend(_ i: Int, _ j: Int) -> (UInt32, UInt32) {
        if sk[i] == sk[j] { return sk[i] }
        var weights: [UInt32: Float] = [:]
        for (bone, w) in bones(i) + bones(j) { weights[UInt32(bone), default: 0] += w }
        return Wardrobe.Fit.pack(weights)
    }

    // Both UV charts must split the same edge, even if only one asked for it.
    func refine(_ eye: V3) {
        // Each socket closes with a fan to a point deep inside the eye. Only cut its rim.
        let pole = p.map { simd_length_squared(V3(abs($0.x) - eye.x, $0.y - eye.y, $0.z - eye.z)) < 0.012 * 0.012 }

        let face = UInt8(Cast.Kind.face.rawValue << 4), mouth = UInt8(Cast.Kind.mouth.rawValue << 4)
        func key(_ i: Int, _ j: Int) -> SIMD2<Int32> {
            let a = weld[i], b = weld[j]
            return SIMD2(min(a, b), max(a, b))
        }
        for _ in 0..<4 {
            var wanted = Set<SIMD2<Int32>>()
            for t in code.indices where code[t] == face || code[t] == mouth {
                for e in 0..<3 {
                    let i = Int(tri[t * 3 + e]), j = Int(tri[t * 3 + (e + 1) % 3])
                    if (i < pole.count && pole[i]) || (j < pole.count && pole[j]) { continue }
                    let u = (uv[i] + uv[j]) * 0.5
                    let limit: Float
                    if code[t] == mouth {
                        if Refine.dental(u) { continue }
                        limit = Refine.lining
                    } else {
                        guard let zone = Refine.zone(u) else { continue }
                        limit = zone.limit
                    }
                    if simd_distance_squared(p[i], p[j]) > limit * limit * 1e-6 { wanted.insert(key(i, j)) }
                }
            }
            if wanted.isEmpty { break }
            var made: [SIMD2<UInt32>: UInt32] = [:], welded: [SIMD2<Int32>: Int] = [:]
            split(lining: true) { a, b in
                let i = Int(a), j = Int(b), edge = key(i, j)
                guard wanted.contains(edge) else { return nil }
                let pair = SIMD2(min(a, b), max(a, b))
                if let m = made[pair] { return m }
                let v = self.p.count, u = (self.uv[i] + self.uv[j]) * 0.5
                let normal = self.n[i] + self.n[j]
                if let m = welded[edge] {
                    self.p.append(self.p[m])
                    self.weld.append(self.weld[m])
                    self.sk.append(self.sk[m])
                } else {
                    welded[edge] = v
                    let mid = (self.p[i] + self.p[j]) * 0.5
                    let inner = u.x < 0.21 && u.y > 0.59
                    self.p.append(inner ? mid : Refine.curved(self.p[i], self.p[j], self.n[i], self.n[j]))
                    self.sk.append(self.blend(i, j))
                    self.weld.append(Int32(self.welds))
                    self.welds += 1
                }
                self.parents.append(SIMD2(i, j))
                self.n.append(simd_length_squared(normal) > 1e-8 ? simd_normalize(normal) : self.n[i])
                self.uv.append(u)
                self.role.append(1)
                made[pair] = UInt32(v)
                return UInt32(v)
            }
        }
    }

    func split(lining: Bool, cut: (UInt32, UInt32) -> UInt32?) {
        let face = UInt8(Cast.Kind.face.rawValue << 4), mouth = UInt8(Cast.Kind.mouth.rawValue << 4)
        var nt: [UInt32] = [], nr: [UInt8] = [], nc: [UInt8] = []
        for t in 0..<(tri.count / 3) {
            let v = [tri[t * 3], tri[t * 3 + 1], tri[t * 3 + 2]]
            func put(_ x: UInt32, _ y: UInt32, _ z: UInt32) {
                nt += [x, y, z]
                nr.append(triRole[t])
                nc.append(code[t])
            }
            if code[t] != face && !(lining && code[t] == mouth) {
                put(v[0], v[1], v[2])
                continue
            }
            let m = [cut(v[0], v[1]), cut(v[1], v[2]), cut(v[2], v[0])]
            switch m.filter({ $0 != nil }).count {
            case 0: put(v[0], v[1], v[2])
            case 3:
                put(v[0], m[0]!, m[2]!)
                put(m[0]!, v[1], m[1]!)
                put(m[2]!, m[1]!, v[2])
                put(m[0]!, m[1]!, m[2]!)
            case 1:
                let j = m.firstIndex { $0 != nil }!, a = v[j], d = v[(j + 1) % 3], e = v[(j + 2) % 3], x = m[j]!
                put(a, x, e)
                put(x, d, e)
            default:
                let j = m.firstIndex { $0 == nil }!, a = v[j], d = v[(j + 1) % 3], e = v[(j + 2) % 3], x = m[(j + 1) % 3]!,
                    y = m[(j + 2) % 3]!
                if simd_distance_squared(p[Int(a)], p[Int(x)]) < simd_distance_squared(p[Int(d)], p[Int(y)]) {
                    put(a, d, x)
                    put(a, x, y)
                } else {
                    put(a, d, y)
                    put(y, d, x)
                }
                put(y, x, e)
            }
        }
        tri = nt
        triRole = nr
        code = nc
    }

    // Shaping can leave a corner at the transition from the tip to its underside.
    // Ease just that turn, falling away before the nostril rims.
    func roundTip(_ hp: inout [V3]) {
        let tip = uv.indices.filter { role[$0] == 1 && abs(uv[$0].x - 0.5) < 0.019 && (0.325...0.361).contains(uv[$0].y) }
        let line = tip.filter { abs(uv[$0].x - 0.5) < 0.0004 }.sorted { uv[$0].y < uv[$1].y }
        for i in line.indices where (0.334...0.352).contains(uv[line[i]].y) {
            let j = line[i], p = hp[j]
            guard let a = line[..<i].last, let b = line[(i + 1)...].first else { continue }
            let u = hp[a] - p, v = hp[b] - p
            let x = simd_length(u), y = simd_length(v)
            guard min(x, y) > 0.0005 else { continue }
            let bend = u / x + v / y
            let strength = smooth(0.40, 0.75, simd_length(bend))
            if strength == 0 { continue }
            let move = bend * (min(0.00055, 0.22 * min(x, y)) * strength)
            for k in tip {
                let r = (uv[k] - uv[j]) / V2(0.017, 0.004)
                hp[k] += move * (1 - smooth(0, 1, simd_length(r)))
            }
        }
    }

    struct Join {
        var seam: [(inside: Int, lip: Int)] = []
        var teeth: [Int] = []
        var lips: [Int] = []
    }

    // The two tooth charts share their borders with the lining. Move those welds as a unit too.
    func fitMouth(_ mixed: inout [V3]) -> Join {
        let face = UInt8(Cast.Kind.face.rawValue << 4), mouth = UInt8(Cast.Kind.mouth.rawValue << 4)
        var lips: [Int32: Int] = [:], inside = Set<Int>(), teeth = Set<Int32>()
        for t in code.indices where code[t] == mouth || code[t] == face {
            for j in 0..<3 {
                let i = Int(tri[t * 3 + j]), u = uv[i]
                if code[t] == mouth {
                    inside.insert(i)
                    if Refine.dental(u) { teeth.insert(weld[i]) }
                } else if abs(u.x - 0.5) < 0.08 && abs(u.y - 0.405) < 0.025 {
                    lips[weld[i]] = i
                }
            }
        }
        let rim = Set(inside.compactMap { lips[weld[$0]] }).sorted()
        guard !rim.isEmpty else { return Join() }
        let mean = rim.reduce(V3.zero) { $0 + (mixed[$1] - p[$1]) } / Float(rim.count)
        var join = Join(lips: Array(lips.values))
        for i in inside {
            if let j = lips[weld[i]] {
                mixed[i] = mixed[j]
                join.seam.append((i, j))
            } else if teeth.contains(weld[i]) {
                join.teeth.append(i)
                mixed[i] += mean
            } else {
                let j = rim.min { simd_distance_squared(p[i], p[$0]) < simd_distance_squared(p[i], p[$1]) }!
                mixed[i] += (mixed[j] - p[j]) * smooth(0.015, 0, simd_distance(p[i], p[j]))
            }
        }
        return join
    }

    func sewMouth(_ join: Join, _ hp: inout [V3], _ street: Bool) -> [V3] {
        // Close the resting slit without sharing weights between upper and lower lips.
        if !parents.isEmpty {
            let lower = join.seam.filter { uv[$0.inside].x > 0.070 }.map { hp[$0.lip] }.sorted { $0.x < $1.x }
            for (inside, lip) in join.seam where uv[inside].x < 0.070 {
                let p = hp[lip]
                guard let a = lower.last(where: { $0.x <= p.x }) ?? lower.first,
                    let b = lower.first(where: { $0.x > p.x }) ?? lower.last
                else { continue }
                let y = a.x < b.x ? mix(a.y, b.y, (p.x - a.x) / (b.x - a.x)) : a.y
                hp[lip].y += clampf(y + (street ? -0.00006 : 0.00003) - p.y, -0.0006, 0.0006)
            }
        }
        let lips = join.lips.map { hp[$0] }
        let back = Refine.setback(join.teeth.map { hp[$0] }, lips)
        for i in join.teeth { hp[i].z -= back }
        for (inside, lip) in join.seam { hp[inside] = hp[lip] }
        return lips
    }
}

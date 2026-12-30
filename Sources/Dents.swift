import Foundation
import simd

/// A copy of the contact before the solver changes either velocity. Mesh X points left.
struct Blow {
    static let threshold: Float = 8 / 3.6
    var world: V2, at: V2, inward: V2, speed: Float, slide: Float
    init(_ p: V2, _ n: V2, _ h: Float, _ slip: Float, _ origin: V2, _ f: V2) {
        func local(_ d: V2) -> V2 { V2(-simd_dot(d, perp(f)), simd_dot(d, f)) }
        world = p
        at = local(p - origin)
        inward = local(n)
        speed = h
        slide = slip
    }

    /// A flat wall gives two endpoints. Keep the leading corner when the car is turning into it.
    static func face(_ hits: [Chassis.Hit], _ into: (Chassis.Hit) -> Float) -> Chassis.Hit {
        var h = hits.min { into($0) < into($1) }!
        let v = into(h), t = perp(h.n)
        var lo: Float = 0, hi: Float = 0
        for q in hits where simd_dot(q.n, h.n) > 0.999 && into(q) < v + 0.25 && abs(q.deep - h.deep) < 0.012 {
            let u = simd_dot(q.at - h.at, t)
            lo = min(lo, u)
            hi = max(hi, u)
        }
        h.at += t * ((lo + hi) * 0.5)
        return h
    }
}

struct Dent: Codable, Equatable {
    var at: V3, radius: Float, inward: V3, depth: Float, transfer: V3, slide: Float

    // Optional for cars saved before the edge had its own seed.
    var lipSeed: UInt32?

    // Half the front shut line in millimetres, before it turns back along the wing.
    static func lipHalf(_ kind: Kind) -> Int {
        kind == .van ? 750 : kind == .sport ? 600 : kind == .hatch ? 640 : 690
    }

    // A glancing hit can land on the straight part of a wide nose.
    var cornerLip: Bool { abs(at.x) > 0.52 || (abs(at.x) > 0.20 && abs(inward.x) > 0.30) }

    func buckles(_ kind: Kind) -> V4 {
        let location = UInt64(at.x.bitPattern) << 32 | UInt64(at.z.bitPattern)
        let seed = Int(lipSeed ?? depth.bitPattern)
        var random = RNG(location ^ UInt64(inward.x.bitPattern) ^ (UInt64(kind.rawValue) << 56) ^ UInt64(seed))
        let half = Self.lipHalf(kind)
        let limit = half - 30
        let corner = cornerLip
        let side = abs(at.x) > 0.08 ? (at.x < 0 ? -1 : 1) : (location & 1 == 0 ? -1 : 1)
        // Alternate the high side and cycle through the crest counts before repeating a shape.
        let variant = (seed / (corner ? 2 : 3) + kind.rawValue) % (corner ? 6 : 4)
        let count: Int
        if corner {
            count = seed % 2 == 1 ? 2 : variant == 5 ? 3 : 1
        } else {
            count = [2, 1, 3][seed % 3]
        }
        let reverse = variant % 2 == 1
        let tall = count == 3 && variant >= 2 ? 1 : reverse ? count - 1 : 0
        var heights = SIMD3<Int>.zero
        for i in 0..<count {
            if corner && count == 3 {
                heights[i] = i == tall ? 43 + random.i(3) : 31 + random.i(2)
            } else if corner {
                let high = variant < 2 ? 44 : variant < 4 ? 72 : count == 1 ? 86 : 60
                let low = variant < 4 ? 31 : 35
                heights[i] = (i == tall ? high : low) + random.i(4)
            } else if i == tall {
                heights[i] = (variant < 2 ? (count == 3 ? 66 : 84) : 50) + random.i(6)
            } else {
                heights[i] = 31 + random.i(variant < 2 ? 13 : 7)
            }
        }
        // Smoothstep peaks at 1.5 times the mean slope. Allow 3.5 heights at the ends.
        // Inner shoulders need only 2.6 because their trough is at least 26% of the taller crest.
        func run(_ height: Int) -> Int { max(124, (height * 35 + 9) / 10) }
        var left = run(heights.x)
        let right = run(heights[count - 1])
        var middle = 0
        for i in 1..<count { middle += (26 * (heights[i - 1] + heights[i]) + 9) / 10 }
        let minimum = left + middle + right
        let width: Int
        let start: Int
        if corner {
            width = max(minimum, half * 93 / 100 + random.i(45))
            // Only the last taper crosses the middle. Spend spare width between the smaller crests.
            let spread = count == 2 && variant < 2
            let nearWing = (spread || variant >= 4) != reverse
            let end = limit - (nearWing ? 10 : 100) - random.i(18)
            start = min(-40, limit - width, max(end - width, -left * 2 / 3))
            if spread {
                middle += width - minimum
            } else {
                left += Int(Float(width - minimum) * (variant >= 4 ? 0.5 : reverse ? 0.94 : 0.06))
            }
        } else {
            let fraction: Float
            switch count {
            case 1: fraction = variant < 2 ? 0.54 : 0.76
            case 2: fraction = variant < 2 ? 0.88 : 0.67
            default: fraction = variant < 2 ? 0.94 : 0.83
            }
            width = max(minimum, Int(Float(2 * limit) * (fraction + random.r(-0.04, 0.04))))
            let spare = 2 * limit - width
            let offset = Int(Float(spare) * random.r(0.02, 0.32))
            start = reverse ? limit - width - offset : -limit + offset
            let extra = width - minimum
            let outside = count == 1 ? extra : Int(Float(extra) * random.r(0.25, 0.65))
            left += Int(Float(outside) * (reverse ? 0.63 : 0.37))
            middle += extra - outside
        }
        // One exact float per crest, with 11 bits for x and 7 for height in mm.
        // The two ends and count fill the remaining 24 bits. See bonnetFold in 29_dents.
        var result = V4.zero
        var x = start + left
        for i in 0..<count {
            let index = side > 0 ? i : count - i - 1
            result[index] = Float(((1024 + side * x) << 7) | heights[i])
            if i + 1 < count {
                let span = count == 3 && i == 0 ? middle * (heights.x + heights.y) / (heights.x + 2 * heights.y + heights.z) : middle
                x += span
                middle -= span
            }
        }
        let first = side > 0 ? start : -start - width
        result.w = Float(((1024 + first) << 13) | ((1024 + first + width) << 2) | count)
        return result
    }

    // A saved strike must grow exactly the same folds when the car is loaded again.
    var folds: [V4] {
        var rng = RNG(UInt64(at.x.bitPattern) << 32 | UInt64(at.z.bitPattern) ^ UInt64(depth.bitPattern))
        let count = 2 + rng.i(4)
        return (0..<count).map { i in
            // The first two run up towards opposite panel corners. The others can run down to the sill.
            let side: Float = i & 1 == 0 ? 1 : -1
            let y = i < 2 ? rng.r(0.32, 1.8) : rng.r(-1.6, 0.95)
            let axis = norm(V2(side, y)) / (radius * rng.r(0.51, 1.03))
            let width = rng.r(0.045, 0.117)
            let height = rng.r(0.058, 0.165) * (rng.chance(0.5) ? 1 : -1)
            return V4(axis.x, axis.y, width, height)
        }
    }

    static func crush(_ speed: Float) -> Float {
        speed < Blow.threshold ? 0 : min(0.30, speed * speed * 0.00091)
    }
}

/// Dimensions of the closed cabin tub, axle line, tyres and lamps in the model's rest pose.
struct Clearance {
    let core: V4, tyre: V4, front: V3, rear: V3, height: Float, kind: Kind, screen: Float, plates: V2, mounts: V4

    let edge: [V4]

    init(_ k: Kind, _ models: CarModels) {
        edge = Panels.leadingEdge(k)
        kind = k
        let hubs = CarModels.wheelPos(k), a = hubs[0], b = hubs.last!
        var radius: Float = 0, inner = a.x
        for i in CarModels.rims(k).indices {
            guard let g = models.wheels[k.rawValue * 8 + i]?.lods[1] else { continue }
            for w in g.corners {
                // A sphere about the axle contains the whole tyre at every steering angle.
                radius = max(radius, simd_length(V3(w.px, w.py, w.pz)))
                inner = min(inner, a.x + w.px)
            }
        }
        tyre = V4(min(inner, a.x - radius), a.y, a.z, b.z)
        let body = models.bodies[k.rawValue * 2]!.lods[1]
        var low = V3(repeating: 100), high = -low
        var heights = V2.zero, counts = V2.zero, ends = V2.zero, rearX: Float = 0
        var plate: Float = 0, count: Float = 0, sill: Float = 10
        for p in body.corners {
            let m = Int(p.aux & 255)
            if m == M.glass.rawValue && abs(p.px) < 0.40 && p.pz > 0 && p.py > 0.78 {
                sill = min(sill, p.py)
            }
            if m == M.plate.rawValue {
                let end = p.pz > 0 ? 0 : 1
                heights[end] += p.py
                ends[end] += p.pz
                if end == 1 { rearX += p.px }
                counts[end] += 1
                plate += p.py
                count += 1
            }
            if m == (k == .bus ? M.canvas : M.seat).rawValue {
                let q = V3(abs(p.px), p.py, p.pz)
                low = simd_min(low, q)
                high = simd_max(high, q)
            }
        }
        let cabin: Cabin
        switch k {
        case .hatch: cabin = HatchCar.inside
        case .van: cabin = VanCar.inside
        case .sport: cabin = SportCar.inside
        default: cabin = SaloonCar.inside(k == .taxi)
        }
        let z: Float = k == .police ? PoliceCar.squash : 1
        // The engine isn't modelled separately. Reserve the space between the front tyres through their leading edge.
        let width = k == .bus ? high.x : max(high.x, cabin.half + 0.05)
        let end = k == .bus ? low.z : min(low.z, cabin.end * z)
        let nose = k == .bus ? max(high.z, BusCar.driver.z) : max(a.z + radius, (cabin.screen + 0.02) * z)
        core = k == .scooter ? .zero : V4(width, end, nose, radius)
        height = k == .scooter ? a.y * 2 : max(a.y * 1.55, plate / max(1, count))
        counts = simd_max(V2(repeating: 1), counts)
        plates = heights / counts
        mounts = V4(ends.x / counts.x, ends.y / counts.y, rearX / counts.y, (cabin.screen + 0.015) * z)
        screen = sill < 3 ? sill + 0.071 : height + 0.41
        func lamp(_ front: Bool) -> V3 {
            var sum = V3.zero, n: Float = 0
            if let g = models.lamps[k.rawValue * 8]?.lods.first {
                for v in g.corners
                where Int(v.aux & 255) == (front ? M.head : M.tail).rawValue && abs(v.px) > a.x * 0.5
                    && (front ? v.pz > a.z : v.pz < b.z)
                {
                    sum += V3(abs(v.px), v.py, v.pz)
                    n += 1
                }
            }
            return n > 0 ? sum / n : V3(a.x, a.y * 2, front ? a.z + radius : b.z - radius)
        }
        front = lamp(true)
        rear = lamp(false)
    }

    // Rays leaving a hollow must not hit the undented proxy. Pull its struck faces in, keeping the far ends fixed.
    func traceTransform(_ world: simd_float4x4, _ dents: [Dent]) -> simd_float4x4 {
        if kind == .scooter { return world }
        let spec = Spec.all[kind]!
        var lo = V2.zero, hi = V2.zero
        for d in dents {
            let dir = V2(d.inward.x, d.inward.z)
            let push = dir * (d.depth * 1.12)
            lo = simd_max(lo, push)
            hi = simd_max(hi, -push)
        }
        let scale = 1 - (lo + hi) / V2(spec.W, spec.L)
        var m = world
        m.columns.3 = world * V4(v3((lo - hi) * 0.5, 0), 1)
        m.columns.0 *= scale.x
        m.columns.2 *= scale.y
        return m
    }

    // See dentRoom in 29_dents.metal. The largest separating distance is safe in every direction.
    func room(_ p: V3) -> Float {
        let x = abs(p.x)
        let cabin = max(x - core.x, core.y - p.z, p.z - core.z)
        let dz = min(abs(p.z - tyre.z), abs(p.z - tyre.w))
        // Include the full suspension stroke from Chassis.step.
        let dy = p.y - tyre.y
        let wheel = max(tyre.x - x, len(V2(dy - clampf(dy, -0.11, 0.15), dz)) - core.w)
        return max(0, min(cabin, wheel) - 0.004)
    }

    func broken(_ d: Dent) -> Int {
        if kind == .scooter || d.depth < 0.032 { return 0 }
        var bits = 0
        for i in 0..<4 {
            var p = i < 2 ? front : rear
            if i & 1 == 0 { p.x = -p.x }
            if simd_distance(p, d.at) < d.radius * 0.91 { bits |= 1 << i }
        }
        return bits
    }
}

final class Damage {
    static let header = 12, rowsPerDent = 10
    static let capacity = 1 + 256 * (header + 16 * rowsPerDent)
    let space: Clearance
    var dents: [Dent] = [], lamps = 0, steam: Float = 0
    private var shown: [Dent] = [], frame = -1, offset = 0
    weak var car: Vehicle?

    private var random: RNG

    init(_ v: Vehicle) {
        random = RNG(UInt64(v.shell.seed.bitPattern))
        car = v
        space = v.models.clearances[v.kind]!
    }

    func press(_ h: Blow, _ paint: V3) {
        let depth = Dent.crush(h.speed)
        if depth == 0 { return }
        let p = v3(h.at, space.height), dir = v3(h.inward, 0)
        let width = min(1.22, 0.24 + h.speed * 0.057 + min(0.15, abs(h.slide) * 0.012))
        var d = Dent(at: p, radius: width, inward: dir, depth: depth, transfer: paint, slide: h.slide)
        if dir.z < -0.70 && p.z > space.tyre.z { d.lipSeed = UInt32(truncatingIfNeeded: random.next()) }
        let nearest = dents.indices.filter { simd_dot(dents[$0].inward, dir) > 0.60 }.min {
            simd_distance_squared(dents[$0].at, p) < simd_distance_squared(dents[$1].at, p)
        }
        if let i = nearest, simd_distance(dents[i].at, p) < 0.42 * max(width, dents[i].radius) {
            let old = dents[i]
            d.at = mix3(old.at, p, depth / (depth + old.depth))
            d.depth = min(0.30, old.depth + depth)
            d.radius = min(1.22, max(old.radius, width, 0.24 + 0.057 * sqrt(d.depth / 0.00091)))
            if old.depth > depth { d.inward = old.inward }
            if abs(old.slide) > abs(h.slide) {
                d.slide = old.slide
                d.transfer = old.transfer
            }
            dents[i] = d
        } else if dents.count < 8 {
            dents.append(d)
        } else if let i = dents.indices.min(by: { dents[$0].depth < dents[$1].depth }) {
            dents[i] = d
        }
        lamps |= space.broken(d)
        if depth >= 0.20 && dir.z < -0.7 && space.kind != .scooter && space.kind != .bus { steam = 7 }
        car?.shell.unpark()
    }

    // Rec.ids.w stores the vehicle row and the distance in millimetres for panelStart in 41_filters.
    static func rayTag(_ row: UInt32, _ dents: [Dent]) -> UInt32 {
        let depth = dents.reduce(Float(0)) { min(0.30, $0 + $1.depth) }
        return row | UInt32(ceil(depth * 1000) + 60) << 16
    }

    func traceTransform(_ world: simd_float4x4) -> simd_float4x4 {
        space.traceTransform(world, dents)
    }

    /// One record per vehicle per picture. Old dents are needed for velocity only on the picture of a change.
    func write(_ node: Node, _ f: Int, _ rows: UnsafeMutablePointer<V4>, _ next: inout Int) -> UInt32 {
        if f != frame {
            let old = dents == shown ? -1 : shown.count
            let size = Self.header + Self.rowsPerDent * (dents.count + max(0, old))
            guard next + size <= Damage.capacity else { return 0 }
            offset = next
            frame = f
            let mode: Float = space.kind == .scooter ? 2 : space.kind == .bus ? 1 : 0
            // Pack the strongest loose clip with the lamp bits. The fragment shader need not scan strikes.
            var clip: Float = 0
            if mode == 0 {
                for d in dents where d.inward.z < -0.70 && d.at.z > space.tyre.z {
                    let k = clampf((d.depth / (d.inward.z * d.inward.z) - 0.030) / 0.217, 0, 1)
                    if k > abs(clip) { clip = d.at.x < 0 ? -k : k }
                }
            }
            let flags = Float(lamps) + (clip == 0 ? 0 : 0.5 + 0.25 * clip)
            rows[next] = V4(Float(dents.count), Float(old), mode, flags)
            rows[next + 1] = space.core
            rows[next + 2] = space.tyre
            rows[next + 3] = V4(space.front, space.height)
            rows[next + 4] = V4(space.rear, Spec.all[space.kind]!.L * 0.5)
            let clear = Float(Self.rayTag(0, dents) >> 16) * 0.001
            rows[next + 5] = V4(car?.swing?.cut.hinge ?? .zero, clear)
            rows[next + 6] = Panels.nose(space.kind)
            rows[next + 7] = space.mounts
            for i in space.edge.indices { rows[next + 8 + i] = space.edge[i] }
            next += Self.header
            func put(_ d: Dent) {
                rows[next] = V4(d.at, d.radius)
                rows[next + 1] = V4(d.inward, d.depth)
                rows[next + 2] = V4(d.transfer, d.slide)
                let folds = d.folds
                rows[next + 3] = V4(Float(folds.count), space.screen, space.plates.x, space.plates.y)
                for i in folds.indices { rows[next + 4 + i] = folds[i] }
                rows[next + 9] = d.buckles(space.kind)
                next += Self.rowsPerDent
            }
            for d in dents { put(d) }
            if old > 0 { for d in shown { put(d) } }
            shown = dents
        }
        let role: Int
        if space.kind == .scooter {
            role = node === car?.fork ? 2 : node === car?.legs ? 3 : 0
        } else {
            role = node.lodSource != nil && node === car?.swing?.node ? 1 : 0
        }
        return UInt32((offset << 3) | (role << 1))
    }
}

extension Vehicle {
    func fitDamage(_ d: Damage?) {
        for n in [shell, lampNode, brakeNode, fork, legs, load, swing?.node] + turnNodes + beacons {
            n?.damage = d
            n?.unpark()
        }
    }

    /// The remaining half of a pair shines from the surviving lens.
    func surviving(_ light: GLight, back: Bool) -> GLight? {
        guard let damage = shell.damage else { return light }
        let mask = (damage.lamps >> (back ? 2 : 0)) & 3
        if mask == 0 { return light }
        if mask == 3 { return nil }
        var l = light
        l.pos += V4(v3(perp(fwd) * (mask == 1 ? -l.ext.z : l.ext.z), 0), 0)
        l.col.x *= 0.5
        l.col.y *= 0.5
        l.col.z *= 0.5
        l.ext.w = -1
        return l
    }
}

/// Keep these out of scene.parts. Its length gates random draws for other effects.
final class Fragments {
    private var rng = RNG(349823)
    private var hot: [Damage] = []
    static let limit = 60

    func scatter(_ s: Scene, _ p: V3, _ d: Damage, _ h: Blow, _ paint: V3, glass: Bool) {
        if d.steam > 0 && !hot.contains(where: { $0 === d }) { hot.append(d) }
        let count = min(16, Int(h.speed * 0.88))
        for i in 0..<count {
            let mirror = glass && i == 0 && rng.chance(0.22)
            let type = mirror ? 5 : i == 1 ? 0 : 4
            let c = type == 0 ? V3(0.48, 0.44, 0.38) : glass && i % 2 == 0 ? V3(0.56, 0.72, 0.77) : paint
            let speed = min(5, h.speed * 0.32)
            let v = V3(rng.r(-1, 1), rng.r(0.2, 1), rng.r(-1, 1)) * speed
            let size: Float = mirror ? 0.084 : type == 0 ? 0.14 : rng.r(0.009, 0.036)
            let q = Particle(
                p: p, v: v, col: c, alpha: type == 0 ? 0.27 : 1, size: size, grow: type == 0 ? 3 : 0,
                life: type == 0 ? 0.64 : rng.r(17, 21), type: type, g: type == 0 ? 0 : 9.8, drag: 1, seed: rng.r(0, 512))
            if s.splinters.count == Self.limit {
                s.splinters[rng.i(Self.limit)] = q
            } else {
                s.splinters.append(q)
            }
        }
    }

    func step(_ g: Game, _ dt: Float) {
        let s = g.scene
        if hot.isEmpty && s.splinters.isEmpty { return }
        hot.removeAll { d in
            guard let v = d.car, !v.dead, v.shell.damage === d else { return true }
            let emit = Int(d.steam * 9) != Int((d.steam - dt) * 9)
            d.steam -= dt
            if emit && s.splinters.count < Self.limit && dist(v.pos, g.player.pos) < 75 {
                let p = v3(v.pos + v.fwd * (v.hl - 0.46), v.y + d.space.height + 0.27)
                let q = Particle(
                    p: p, v: V3(rng.r(-0.25, 0.25), 1.4, 0.12), col: V3(0.84, 0.90, 0.94), alpha: 0.26,
                    size: 0.12, grow: 3.1, life: 1.4, type: 0, g: -0.28, drag: 0.5, seed: rng.r(0, 512))
                s.splinters.append(q)
            }
            return d.steam <= 0
        }
        for i in s.splinters.indices.reversed() {
            var q = s.splinters[i]
            q.age += dt
            if q.age >= q.life || simd_distance_squared(q.p, g.camPos) > 85 * 85 {
                s.splinters.remove(at: i)
                continue
            }
            if q.drag >= 0 {
                q.v.y -= q.g * dt
                q.v *= exp(-q.drag * dt)
                q.p += q.v * dt
                if q.type >= 4 {
                    let y = City.ground(V2(q.p.x, q.p.z)) + 0.007
                    if q.p.y < y {
                        q.p.y = y
                        q.v = .zero
                        q.drag = -1
                    }
                }
            }
            s.splinters[i] = q
        }
    }
}

extension Game {
    func dent(_ v: Vehicle, _ other: Vehicle?) {
        guard showDamage, !v.dead, v.bike < 0, let h = v.c.near.blow else { return }
        let d = v.shell.damage ?? Damage(v)
        if v.shell.damage == nil { v.fitDamage(d) }
        let before = d.lamps
        d.press(h, other?.shell.tint ?? V3(0.43, 0.41, 0.37))
        if dist(h.world, player.pos) > 80 { return }
        let glass = d.lamps != before || (v.kind != .scooter && h.speed > 11)
        fragments.scatter(scene, v3(h.world, v.y + d.space.height), d, h, v.shell.tint, glass: glass)
    }
}

/// The old game saves the player on foot. Keep the last damaged vehicle beside the saved place.
struct SavedCar: Codable {
    var kind: Int, paint: Int, trim: Int, seed: Float, pos: V2, heading: Float, dents: [Dent], lamps: Int
    var health: Float?
    init?(_ v: Vehicle?, repaired: Vehicle? = nil) {
        guard let v, !v.dead, !v.gone, !v.mission, v.bike < 0 else { return nil }
        let d = v.shell.damage
        let town = City.town != nil && v.kind != .scooter
        guard d != nil || town && (v === repaired || v.health < 100) else { return nil }
        health = town ? v.health : nil
        kind = v.kind.rawValue
        paint = v.color
        trim = v.trim
        seed = v.shell.seed
        pos = v.pos
        heading = v.heading
        dents = d?.dents ?? []
        lamps = d?.lamps ?? 0
    }

    func restore(_ g: Game) {
        guard let k = Kind(rawValue: kind), (Spec.paints.indices.contains(paint) || k == .police || k == .bus),
            (0..<12).contains(trim), ((1...8).contains(dents.count) || dents.isEmpty && health != nil), dist(pos, g.player.pos) < 180,
            !g.vehicles.contains(where: { dist($0.pos, pos) < $0.hl + 1 })
        else { return }
        let v = g.spawnCar(k, paint, pos, heading)
        if g.city.hits(v.c).contains(where: { $0.deep > City.skin }) {
            g.removeCar(v)
            return
        }
        if v.contains(g.player.pos, 0.38) {
            guard
                let q = [Float(1), -1].map({ pos + perp(v.fwd) * ($0 * (v.hw + 0.75)) }).first(where: {
                    !g.city.insideBuilding($0) && g.city.resolve($0, 0.34, y: v.y) == nil
                })
            else {
                g.removeCar(v)
                return
            }
            g.player.pos = q
        }
        v.restyle(trim)
        v.shell.seed = seed
        if let health { v.health = clampf(health, 1, 100) }
        if !dents.isEmpty {
            let d = Damage(v)
            d.dents = dents
            d.lamps = lamps & 15
            v.fitDamage(d)
        } else {
            g.errands?.repaired = v
        }
        g.lastDriven = v
    }
}

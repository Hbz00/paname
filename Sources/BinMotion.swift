import Foundation
import simd

/// Height under the bin, and the way out of masonry. An open edge is a
/// barrier even when the adjoining square has yet to install its parapet.
protocol BinGround {
    func floorOfBin(_ p: V2) -> Float?
    func wallAtBin(_ p: V2, _ r: Float, _ y: Float) -> V2?
}

extension Town: BinGround {
    func floorOfBin(_ p: V2) -> Float? {
        guard let (l, q) = lay(p), let t = l.top.find(q) else { return nil }
        switch l.top.kind[t] {
        case .water, .open, .none, .house: return nil
        default: return l.surface(l.top, t, q)
        }
    }
    func wallAtBin(_ p: V2, _ r: Float, _ y: Float) -> V2? {
        push(p, r, y: y)?.0
    }
}

/// Centre of a wheeled bin. It pitches onto the front or either flank,
/// independently of its spin about the vertical.
final class StreetBin {
    static let half: Float = 0.5125
    let id: Int
    var node: Node?
    var p: V2, safe: V2, y: Float, heading: Float
    var v = V2.zero, up: Float = 0, spin: Float = 0, tilt: Float = 0, roll: Float = 0
    var rocking = false, axle = V3.zero, awake = false, moved = false
    var lastCar = -1, wait: Float = 0, sound: Float = 0
    private(set) var rotation: simd_quatf
    private(set) var f: V2, width: Float = 0.265, depth: Float = 0.305, height = StreetBin.half
    // The tub tapers. At rest its lid and either a wheel or the foot
    // of the front panel meet the ground together.
    var flat: Float { axle.x != 0 ? atan2(0.885, 0.0968) : atan2(0.94, 0.0425) }
    var down: Bool { axle != .zero }
    var radius: Float { sqrt(width * width + depth * depth) }

    init(_ id: Int, _ place: BinPlan.Place, _ foot: Float) {
        self.id = id
        p = place.p
        safe = p
        y = foot + Self.half
        heading = place.heading
        f = headingVec(heading)
        rotation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
    }

    func show() {
        node?.simdOrientation = rotation
        node?.simdPosition = v3(p, y) - rotation.act(V3(0, Self.half, 0))
    }

    func wake() {
        if !awake { node?.unpark() }
        awake = true
        moved = true
    }

    func tip(_ d: V2, _ speed: Float) {
        wake()
        if !down {
            let side = simd_dot(d, perp(f))
            axle = simd_dot(d, f) > abs(side) ? V3(1, 0, 0) : V3(0, 0, side < 0 ? -1 : 1)
        }
        roll = min(12, 3.3 + speed * 0.44)
        spin = (simd_dot(d, perp(f)) < 0 ? -1 : 1) * min(9, 0.65 + speed * 0.38)
        sound = max(sound, speed)
    }

    func throwBin(_ d: V2, _ speed: Float, _ lift: Float) {
        tip(d, speed)
        v = d * speed
        up = lift
    }

    /// The projection of the box stays rectangular throughout the turn.
    private func turn(_ dt: Float) {
        heading += spin * dt
        f = headingVec(heading)
        let yaw = simd_quatf(angle: heading, axis: V3(0, 1, 0))
        let flat = self.flat
        if !rocking {
            roll += sin(tilt) * 13 * dt
            tilt += roll * dt
            if tilt >= flat {
                tilt = flat
                rocking = true
                roll *= 0.32
                sound = max(sound, abs(roll))
            }
        } else {
            // Rock across the face a few times. Damping takes out the last bounce.
            roll += (150 * (flat - tilt) - 14 * roll) * dt
            tilt += roll * dt
            if abs(tilt - flat) < 0.003 && abs(roll) < 0.1 {
                tilt = flat
                roll = 0
            }
        }
        rotation = yaw * simd_quatf(angle: tilt, axis: axle)
        let a = abs(sin(tilt)), b = abs(cos(tilt)), front = axle.x != 0
        let reach: Float = front ? 0.305 : 0.265
        if tilt <= .pi / 2 {
            let wheel = Self.half * b + (front ? 0.184 : 0.2225) * a
            let low = (Self.half - 0.055) * b + (front ? 0.2072 : 0.192) * a
            let lid = (front ? 0.304 : 0.265) * a - (0.94 - Self.half) * b
            height = max(wheel, low, lid)
        } else {
            height = Self.half * b + reach * a
        }
        let along = Self.half * a + reach * b
        if front { depth = along } else { width = along }
    }

    func advance(_ dt: Float) {
        wait = max(0, wait - dt)
        if down { turn(dt) }
        v *= 1 - dt * 0.35
        up -= dt * 9.81
        p += v * dt
        y += up * dt
    }

    /// All eight corners, plus the middle and edge midpoints for a kerb
    /// passing underneath. Return the least centre height that clears them.
    func support(_ ground: BinGround) -> Float? {
        guard var h = ground.floorOfBin(p) else { return nil }
        h += height
        let x = rotation.act(V3(0.265, 0, 0)), z = rotation.act(V3(0, 0, 0.305))
        let a = rotation.act(V3(0, Self.half, 0))
        for i in 0..<8 {
            let d = (i & 1 == 0 ? x : -x) + (i & 2 == 0 ? z : -z) + (i & 4 == 0 ? a : -a)
            guard let foot = ground.floorOfBin(p + V2(d.x, d.z)) else { return nil }
            h = max(h, foot + min(height, -d.y))
        }
        for i in 0..<4 {
            let d = i < 2 ? f * depth : perp(f) * width
            guard let foot = ground.floorOfBin(p + (i & 1 == 0 ? d : -d)) else { return nil }
            h = max(h, foot + height)
        }
        return h
    }

    func bounce(_ n: V2) {
        let into = -simd_dot(v, n)
        if into <= 0 { return }
        v += n * (1.24 * into)
        spin *= -0.48
        if into > 1.5 { sound = max(sound, into) }
    }

    func land(_ h: Float, _ dt: Float) {
        if y > h + 0.001 || up > 0 {
            y = max(y, h)
            return
        }
        y = h
        if up < -1.6 { sound = max(sound, -up) }
        up = up < -1.2 ? -up * 0.23 : 0
        let speed = len(v)
        v *= max(0, 1 - dt * (down ? 5.6 : 3.6) / max(0.001, speed))
        spin *= max(0, 1 - dt * 4)
        if speed < 0.04 && abs(spin) < 0.06 && up == 0 && (!down || tilt == flat && roll == 0) {
            v = .zero
            spin = 0
            wait = 0
            awake = false
        }
    }

    func span(_ n: V2) -> Float { abs(simd_dot(n, f)) * depth + abs(cross2(n, f)) * width }

    /// Minimum separation on either box's axes.
    func meet(_ b: StreetBin) -> V2? {
        let d = p - b.p
        if simd_length_squared(d) > 2 || abs(y - b.y) > height + b.height { return nil }
        var least = Float.infinity, out = V2.zero
        for i in 0..<4 {
            let u = i < 2 ? f : b.f, n = i & 1 == 0 ? u : perp(u), s = simd_dot(d, n)
            let overlap = span(n) + b.span(n) - abs(s)
            if overlap <= 0 { return nil }
            if overlap < least {
                least = overlap
                out = s < 0 ? -n : n
            }
        }
        return out * (least + 0.001)
    }

    func separate(_ b: StreetBin, _ shift: V2) {
        wake()
        b.wake()
        p += shift * 0.5
        b.p -= shift * 0.5
        let n = norm(shift), into = simd_dot(b.v - v, n)
        if into <= 0 { return }
        v += n * (0.61 * into)
        b.v -= n * (0.61 * into)
        if into > 1.25 {
            if !down { tip(n, into) }
            if !b.down { b.tip(-n, into) }
        }
    }

    /// Use the bumper polygon without changing the chassis contact cache.
    func overlap(_ car: Vehicle) -> V2? {
        let d = p - car.pos, hull = car.c.of.shape, r = hull.R + 0.71
        if simd_length_squared(d) > r * r || y - height > car.top || y + height < car.y + 0.1 { return nil }
        let forward = car.fwd, right = perp(forward)
        var least = Float.infinity, out = V2.zero
        for i in hull.m.indices {
            let u = hull.m[i], n = right * u.x + forward * u.y
            let overlap = hull.d[i] + span(n) - simd_dot(n, d)
            if overlap <= 0 { return nil }
            if overlap < least {
                least = overlap
                out = n
            }
        }
        for i in 0..<2 {
            let u = i == 0 ? f : perp(f), n = simd_dot(d, u) < 0 ? -u : u
            let axis = V2(simd_dot(n, right), simd_dot(n, forward))
            var reach = -Float.infinity
            for q in hull.p { reach = max(reach, simd_dot(q, axis)) }
            let overlap = reach + span(n) - simd_dot(d, n)
            if overlap <= 0 { return nil }
            if overlap < least {
                least = overlap
                out = n
            }
        }
        return out * (least + 0.002)
    }

    /// One impulse per blow, even while the bumper is still carrying it.
    func hit(_ car: Vehicle, _ shift: V2, _ g: Game) {
        let n = norm(shift), a = p - car.pos, before = car.vel
        // Find the entering face first. At a fast glancing contact the
        // shortest exit may already be sideways, past the front corner.
        let relative = before - perp(a) * car.yaw - v
        var normal = n
        if simd_dot(relative, n) < 1 && simd_length_squared(relative) > 4 {
            let end = p
            for i in 1...4 {
                p = end + relative * (Chassis.h * Float(i) / 4)
                guard let q = overlap(car) else { break }
                normal = norm(q)
            }
            p = end
        }
        let into = simd_dot(relative, normal)
        p += shift
        wake()
        if into <= 0 { return }
        if wait > 0 && lastCar == car.id {
            // While carried, drift off the nearer corner of the bumper.
            wait = 1.15
            v += normal * into
            if down && len(before) > 0.1 {
                let across = perp(norm(before)) * (cross2(before, a) < 0 ? -1 : 1)
                v += across * max(0, min(1.35, len(before) * 0.48) - simd_dot(v, across))
            }
            return
        }
        let side = perp(normal) * (cross2(normal, a) < 0 ? -1 : 1)
        let ratio = Loose.mass[2] / car.spec.mass
        let j = (normal + side * 0.27) * (1.09 * into / (1 + ratio))
        v += j
        if car.awake { car.vel -= j * ratio }
        lastCar = car.id
        wait = 1.15
        if into < 1.1 { return }
        tip(norm(j), into)
        up = max(up, min(4.4, 0.6 + 0.18 * into))
        if car.kind == .scooter && !car.fallen {
            if len(before) * 3.6 > 40 {
                if car === g.player.vehicle {
                    g.thrown(car, before, out: -n)
                } else if car.rider != nil {
                    g.life.riders.fall(car, before, out: -n)
                }
                if !car.fallen { car.c.topple() }
            } else {
                car.c.jarred(min(2.4, into * 0.3), -n)
            }
        }
    }
}

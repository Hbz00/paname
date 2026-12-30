import Foundation
import simd

/// Project the finished pose onto the ground. Momentum belongs to Tumble.
final class FallSurface {
    static weak var city: City?
    static weak var audit: FallAudit?
    private let skin: FallSkin
    // Read the approach in the body's frame before the trail dies away.
    private var travel = V3.zero
    private var fallSide: Float = 0
    private var fallBack = false
    private var spread = V2.zero, fold = V2.zero
    private var look: Float = 0
    private var thigh = V2.zero, knee = V2.zero, ankle = V2.zero
    private var roll: Float = 0, twist: Float = 0
    private var canRoll = false

    private func approach(_ b: Body, _ dt: Float, _ flying: Bool) {
        if !fresh && dt > 0 {
            let p = back.columns.3
            let v = V3(-p.x, -p.z, back.columns.2.x) / dt
            if len(V2(v.x, v.y)) > len(V2(travel.x, travel.y)) { travel = v }
            if abs(v.z) > abs(travel.z) { travel.z = v.z }
        }
        if flying {
            let roll = b.rig.palette[b.rig.chest].columns.0.y
            if abs(roll) > abs(fallSide) { fallSide = roll }
            return
        }
        if elapsed < (b.bed.thrown ? 0.07 : rough || near ? 0.34 : 0.28) || look != 0 { return }
        fallBack = b.rig.palette[0].columns.1.z < 0
        // Keep the last roll as well as the direction of the blow. Sample once,
        // before a tread can change which joint carries the body's weight.
        let g = b.rig, side = g.palette[g.chest].columns.0.y
        let seed = UInt64(truncatingIfNeeded: b.seatSeed &* 1009 &+ Gait.number(b.who))
        var rng = RNG(seed ^ UInt64(travel.y.bitPattern))
        let bias = clampf(travel.x * 0.43 + travel.z * 0.12 + fallSide * 0.32 + side * 0.58, -1, 1)
        let speed = min(1, len(V2(travel.x, travel.y)) / 4)
        let lead: Float = bias + rng.r(-0.87, 0.87) < 0 ? -1 : 1
        let reach: Float = bias + rng.r(-1.15, 1.15) < 0 ? -1 : 1
        let face: Float = bias + rng.r(-0.78, 0.78) < 0 ? -1 : 1
        // A shoulder can roll on a continuous slope. On steps, check the
        // sweep of the knee separately, from below the hip to the heel.
        let m = b.node.place
        func height(_ x: Float, _ z: Float) -> Float {
            let p = m * V4(x, 0, fallBack ? -z : z, 1)
            return floor.high(V2(p.x, p.z))
        }
        let h = height(0, 0)
        func even(_ x: Float, _ z: Float) -> Bool {
            let a = height(x, z), b = height(-x, -z)
            return abs(a - b) < 0.20 && abs(a + b - 2 * h) < 0.052
        }
        canRoll = !near && (!rough || (even(0.85, 0) && even(0, 0.92) && even(0.62, 0.62) && even(0.62, -0.62)))
        if canRoll {
            look = face * (fallBack ? rng.r(0.09, 0.51) : rng.r(0.42, 0.56))
            let bank = smooth(0.5, 0.96, abs(side))
            let shoulder: Float = (side < 0) != fallBack ? -1 : 1
            // As the shoulders reach the floor the lower one arrests the roll.
            let rest = face * ((fallBack ? 0.04 : 0.16) + rng.r(0.02, 0.16))
            roll = mix(rest, shoulder * (fallBack ? 0.32 : 0.45), bank)
            twist = roll * 0.44 + lead * rng.r(0.04, 0.10)
        } else {
            // Keep the shorter reach beside a wall or the edge of a tread.
            var gait = RNG(UInt64(Gait.number(b.who)) &+ 177)
            let swing = clampf(travel.x * 0.55 + travel.z * 0.12 + fallSide * 0.6 + gait.r(-0.72, 0.72), -1, 1)
            look = (swing < 0 ? -1 : 1) * (fallBack ? gait.r(0.08, 0.54) : gait.r(0.23, 0.51))
            for k in 0..<2 {
                let out: Float = k == 0 ? 1 : -1
                spread[k] = gait.r(0.65, 1.25) + 0.42 * out * swing + 0.32 * speed
                fold[k] = gait.r(0.26, 0.76) + (fallBack ? 0 : 0.38) + 0.24 * speed
            }
        }
        for k in 0..<2 {
            let out: Float = k == 0 ? 1 : -1
            let drawn = lead == out, high = reach == out
            let leg = V3(rng.f(), rng.f(), rng.f())
            if canRoll {
                knee[k] = drawn ? mix(0.62, 1.24, leg.x) + speed * 0.14 : mix(0.03, 0.22, leg.x)
                thigh[k] = knee[k] * 0.59 + mix(0.04, 0.24, leg.y)
                ankle[k] = mix(0.12, 0.48, leg.z)
                spread[k] = high ? rng.r(1.35, 2.08) : rng.r(drawn ? 0.48 : 0.16, 1.21)
                fold[k] = high ? rng.r(1.18, 1.77) : rng.r(0.16, 0.64)
            } else {
                let a = height(out * 0.18, -0.25), b = height(out * 0.45, -0.33)
                let c = height(out * 0.24, -0.77)
                guard max(a, b, c) - min(a, b, c) <= 0.055 else { continue }
                let bend = drawn ? mix(0.66, 1.21, leg.x) + speed * 0.13 : mix(0.04, 0.21, leg.x)
                knee[k] = min(bend, 0.98)
                thigh[k] = 0.5 * knee[k] + 0.14
            }
        }
    }

    // Rotate a complete branch, including any fingers and face bones.
    private func swing(_ g: Rig, _ j: Int, _ q: simd_quatf, _ p: V3) {
        var r = simd_float4x4(q)
        r.columns.3 = V4(p - q.act(p), 1)
        for i in skin.bones[j] {
            g.palette[i] = r * g.palette[i]
            g.globals[i] = r * g.globals[i]
        }
    }

    private func relax(_ b: Body, _ m: simd_float4x4, _ size: Float, _ weight: Float) -> Float {
        let g = b.rig, sign: Float = fallBack ? -1 : 1
        let hip = g.spot(0)
        func terrain(_ z: Float) -> Float {
            let p = m * V4(hip + V3(0, 0, sign * z), 1)
            return (floor.high(V2(p.x, p.z)) - m.columns.3.y) / size
        }
        let low = terrain(0), high = terrain(0.46)
        // On a flight, measure the grade across several treads. A single riser gives
        // a different spine angle for every small shift of the hips.
        let grade = rough ? (terrain(0.72) - terrain(-0.72)) / 1.44 : 0
        let steep = abs(grade) > 0.4
        let slope = steep ? atan(grade) : clampf((high - low) / 0.46, -0.56, 0.56)
        let below = clampf((low - terrain(-0.42)) / 0.42, -0.56, 0.56)
        let curve =
            steep
            ? (fallBack ? -0.04 : 0.03) + curl * 0.3
            : clampf((slope - below) * 0.32 + (rough && fallBack ? -0.086 : 0.03) + curl, -0.19, 0.184)
        let axis = V3(-sign, 0, 0)
        func turn(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: axis) }
        let first = g.parent[b.spine[0]], neck = g.parent[g.head]
        let bent = turn(slope - 1.5 * curve - .pi / 2)
        func bank(_ angle: Float) -> simd_quatf { simd_quatf(angle: angle, axis: V3(0, 1, 0)) }
        // Keep the attachment in parent space, even during recovery from a roll.
        let previousTurn = g.plain(0)
        let wanted = simd_slerp(previousTurn, bent * bank(twist), weight)
        for i in g.parent.indices {
            origins[i] = g.globals[i]
            keep[i] = g.palette[i]
        }
        g.set(0, wanted, hip)
        for i in g.parent.indices.dropFirst() {
            let j = g.parent[i]
            guard j >= 0 else { continue }
            let relative = keep[j].transpose * (origins[i].columns.3 - origins[j].columns.3) * V4(1, 1, 1, 0)
            let point = g.globals[j].columns.3 + g.palette[j] * relative
            let p = V3(point.x, point.y, point.z)
            let q: simd_quatf
            if i == first || i == b.spine[0] || i == g.chest {
                let fraction: Float = i == first ? 1 : i == g.chest ? 3 : 2
                q = simd_slerp(g.plain(i), turn(fraction * curve) * bent * bank(mix(twist, roll, fraction / 3)), weight)
            } else if i == neck || j == neck && i != g.head {
                q = simd_slerp(g.plain(i), g.plain(g.chest) * bank(canRoll ? look * 0.32 : 0), weight)
            } else if i == g.head {
                let yaw = simd_quatf(angle: look, axis: V3(0, 1, 0))
                q = simd_slerp(g.plain(i), g.plain(g.chest) * yaw, weight)
            } else {
                q = g.plain(j) * simd_normalize(simd_quatf(keep[j])).inverse * g.plain(i)
            }
            g.set(i, q, p)
        }
        for _ in 0..<5 {
            var a = depth(skin.sections[0], g, m)
            var c: Float = -10
            let palette = g.palette
            for v in skin.sections[1] {
                if v.p.y > g.pivot[0].y + 0.32 {
                    c = max(c, contact(m * v.at(palette), c))
                } else {
                    a = max(a, contact(m * v.at(palette), a))
                }
            }
            let d = clampf((c - a) / size * 2.55, -0.16, 0.16) * weight
            if abs(d) < 0.004 { break }
            rotate(g, turn(d), hip)
        }
        if lean != 0 { rotate(g, turn(lean), hip) }
        var body = max(surface(0, g, m), surface(1, g, m)) / size + supportOffset
        var nod: Float = 0
        var face = depth(skin.detail[2], g, m) / size
        for _ in 0..<5 {
            let next = clampf(nod + (face - body - 0.001) * 5.4, -0.695, 0.695)
            if abs(next - nod) < 0.005 { break }
            let q = turn((next - nod) * weight), p = g.spot(neck)
            g.set(neck, q * g.plain(neck), p)
            swing(g, 2, q, p)
            face = depth(skin.detail[2], g, m) / size
            nod = next
        }
        for pass in 0..<2 {
            if weight < (pass == 0 ? 0.8 : 1) || abs(body - face) <= 0.008 { break }
            let tilt = clampf((face - body) * (pass == 0 ? 3.2 : 2.35), -0.38, 0.16)
            rotate(g, turn(tilt * weight), hip)
            body = max(surface(0, g, m), surface(1, g, m)) / size + supportOffset
            face = depth(skin.detail[2], g, m) / size
        }
        if weight == 1 && face - body > 0.008 {
            let turnUp = clampf((face - body) * 6, 0, 0.695 - nod)
            let q = turn(turnUp), p = g.spot(neck)
            g.set(neck, q * g.plain(neck), p)
            swing(g, 2, q, p)
            face = depth(skin.detail[2], g, m) / size
        }
        // The chin can pass the lip of a step during the last tilt. Follow the lower tread.
        if weight == 1 && body - face > 0.013 {
            var step: Float = 0.14
            for _ in 0..<8 {
                let d = max(-step, (face - body) * 4)
                rotate(g, turn(d), hip)
                let torso = max(surface(0, g, m), surface(1, g, m)) / size + supportOffset
                let head = depth(skin.detail[2], g, m) / size
                if head > torso + 0.002 || abs(head - torso) >= body - face {
                    rotate(g, turn(-d), hip)
                    step = -d * 0.5
                    continue
                }
                body = torso
                face = head
                if body - face < 0.009 { break }
            }
        }
        attachArms(b)
        for k in 0..<2 where shoulderLift[k] > 0 {
            let arm = b.limbs!.arms[k], c = arm.clav
            let pin = g.spot(c), d = g.spot(arm.upper) - pin
            let axis = simd_normalize(V3(-d.z, 0, d.x))
            let q = simd_quatf(angle: shoulderLift[k], axis: axis)
            g.set(c, q * g.plain(c), pin)
            for j in stride(from: k + 5, through: k + 13, by: 4) { slide(g, j, q.act(d) - d) }
        }
        let move = max(body, face) - 0.004
        g.slide(V3(0, move, 0))
        return max(body, face) - move
    }

    // A nod moves the clavicles too. Keep each shoulder on its socket.
    private func attachArms(_ b: Body) {
        let g = b.rig, neck = g.parent[g.head]
        for k in 0..<2 {
            let c = b.limbs!.arms[k].clav
            let d = g.at(neck, g.pivot[c]) - g.spot(c)
            g.set(c, g.plain(c), g.spot(c) + d)
            for j in stride(from: 5 + k, through: 13 + k, by: 4) { slide(g, j, d) }
        }
    }

    // Preserve the two lengths. Set the bend and the end down independently.
    private var shoulderLift = V2.zero
    private var bearing = SIMD4<Float>.zero
    private var option = SIMD4<Int32>.zero
    private func drape(_ b: Body, _ m: simd_float4x4, _ k: Int, _ size: Float, _ w: Float, _ test: Float? = nil) -> Float {
        let swerve = test ?? bearing[k]
        let g = b.rig, l = b.limbs!, side = k % 2, arm = k >= 2
        let a = skin.pivots[3 + k], mid = skin.pivots[7 + k], tip = skin.pivots[11 + k]
        let s = g.spot(a), e = g.spot(mid), p = g.spot(tip)
        let u = simd_distance(g.pivot[mid], g.pivot[a]), v = simd_distance(g.pivot[tip], g.pivot[mid])
        let sign: Float = fallBack ? -1 : 1, out: Float = side == 0 ? 1 : -1
        func direction(_ angle: Float) -> V3 { V3(out * sin(angle), 0, -sign * cos(angle)) }
        var angle: Float, fore: Float
        if arm {
            angle = swerve == 0 ? spread[side] : swerve
            fore = min(angle + fold[side], canRoll ? 3.57 : 3.12)
        } else if knee[side] > 0 && swerve == 0 && (canRoll || !sliding) {
            angle = thigh[side]
            fore = angle - knee[side]
        } else if swerve > 1 {
            // A folded knee can leave the shoe on the same tread.
            angle = swerve - 1
            fore = angle - 0.96
        } else {
            angle = swerve == 0 ? 0.19 + 0.12 * fold[side] : swerve
            fore = max(-0.09, angle - 0.32) + (swerve > 0.34 ? (swerve > 0.6 ? 0.34 : -0.32) : 0)
        }
        // Draw an arm in along the ribs or open a leg around a post.
        if sliding && (near || rough), let city = Self.city {
            let end = m * V4(s + direction(angle) * u + direction(fore) * (v + 0.16), 1)
            let point = V2(end.x, end.z)
            // Keep the arm on the same level at the edge of a bridge.
            let elbow = m * V4(s + direction(angle) * u, 1)
            let h = floor.high(V2(m.columns.3.x, m.columns.3.z))
            if arm && (abs(floor.high(point) - h) > 3 || abs(floor.high(V2(elbow.x, elbow.z)) - h) > 3) {
                angle = 0.03
                fore = -0.34
            } else if near && city.resolve(point, 0.18, y: m.columns.3.y) != nil {
                if arm {
                    angle = 0.23
                    fore = 0.48
                } else {
                    let facade = contacts.facade(V2(m.columns.3.x, m.columns.3.z), m.columns.3.y)
                    let against = facade.map { simd_dot(point - $0.0, $0.1) >= -0.18 } ?? false
                    if !against {
                        angle = 0.62
                        fore = 0.34
                    }
                }
            }
        }
        let upper = direction(angle), lower = direction(fore)
        let up = V3(0, 1, 0), hand = l.arms[side]
        let end: simd_quatf
        if arm {
            end = Limbs.basis(lower, V3(0, -sign, 0)) * hand.ih
        } else {
            let flat = simd_quatf(angle: sign * Float.pi / 2, axis: V3(1, 0, 0))
            let roll = simd_quatf(angle: out * (fallBack ? 1.46 : 1.56) - l.legs[side].turn, axis: up)
            // Let the instep trail the shin while the outside edge carries the shoe.
            end = canRoll ? simd_quatf(angle: out * sign * (fore + ankle[side]), axis: up) * flat * roll : flat * roll
        }
        let now = g.plain(tip)
        swing(g, 11 + k, simd_slerp(now, end, w) * now.inverse, p)
        tipDown(g, k, (arm ? -0.07 : swerve > 0.4 ? -0.31 : -0.08) * w)
        if arm { l.close(g, side, canRoll ? .rest : .flat, w) }
        let qa = g.plain(a), qb = g.plain(mid)
        let axis = simd_normalize(simd_cross(upper, lower))
        let leg = l.legs[side]
        let forward = end.act(V3(0, 0, 1))
        let ua = arm ? Limbs.basis(upper, axis) * hand.iu : Limbs.basis(upper, forward) * leg.iu
        let ub = arm ? Limbs.basis(lower, axis) * hand.iF : Limbs.basis(lower, forward) * leg.ic
        let first = simd_slerp(qa, ua, w)
        let second = simd_slerp(qb, ub, w)
        let d = first.act(g.pivot[mid] - g.pivot[a]), f = second.act(g.pivot[tip] - g.pivot[mid])
        let dx = norm(V2(d.x, d.z)), fx = norm(V2(f.x, f.z))
        func ground(_ p: V3) -> Float {
            let x = m * V4(p, 1)
            return (floor.high(V2(x.x, x.z)) - m.columns.3.y) / size
        }
        let bound: Float
        if canRoll {
            // Intersect the thigh's vertical plane with the hip extension limit.
            let normal = g.plain(g.parent[a]).act(V3(0, -sin(0.342), cos(0.342)))
            let along = simd_dot(V2(normal.x, normal.z), dx)
            bound = s.y + sign * u * along / max(0.001, hypot(normal.y, along))
        } else {
            let local = g.plain(g.parent[a]).act(V3(0, 1, 0))
            let slope = atan2(local.y, abs(local.z))
            let hinge = clampf(sign * 0.342 - slope, -1.53, 1.53)
            bound = s.y + u * sin(hinge) * abs(dx.y) / max(0.001, hypot(cos(hinge), sin(hinge) * dx.y))
        }
        let base = s + upper * u
        var y = mix(e.y, ground(base) + (arm ? 0.046 : 0.06), w)
        var z = mix(p.y, ground(base + lower * v) + (arm ? 0.038 : 0.082), w)
        var need: Float = 0, gap: Float = 0
        for pass in 0..<8 {
            if !arm && w > 0.12 { y = mix(y, fallBack ? max(y, bound) : min(y, bound), smooth(0.12, 0.74, w)) }
            y = clampf(y, s.y - u, s.y + u)
            z = clampf(z, y - v, y + v)
            if arm && w == 1 {
                let center = (s.y + z) * 0.5, radius = min(u, v) * 0.81
                y = clampf(y, center - radius, center + radius)
            }
            let h = y - s.y, t = z - y
            let A = v3(dx * sqrt(max(0, u * u - h * h)), h), B = v3(fx * sqrt(max(0, v * v - t * t)), t)
            let x = s + A, finish = x + B
            g.set(a, simd_quatf(from: d / u, to: A / u) * first, s)
            g.set(mid, simd_quatf(from: f / v, to: B / v) * second, x)
            slide(g, k + 11, finish - g.spot(tip))
            func depthAt(_ j: Int) -> Float {
                depth(pass < 2 ? skin.sections[j] : skin.detail[j], g, m) / size
            }
            let top = depthAt(k + 3), bottom = depthAt(k + 7), toe = depthAt(k + 11)
            need = max(top, bottom, toe)
            gap = -min(bottom, toe)
            if pass == 2 && w == 1 && arm && bottom < -0.012 && abs(toe) < 0.008 { tipDown(g, k, -0.17) }
            if pass == 4 && w == 1 && arm && bottom < -0.011 && abs(toe) < 0.008 { tipDown(g, k, -0.22) }
            if pass > 1 && need < 0.007 && (w < 1 || (toe > -0.007 && bottom > -0.006)) { break }
            let dy = max((top - 0.004) * 1.5, bottom) - 0.003
            y += max(-w * 0.16, clampf(dy * (dy > 0 ? 1.22 : 0.87), -0.056, 0.13))
            z += max(-w * 0.16, clampf(toe - 0.0045, -0.066, 0.16))
        }
        // At a riser, try one alternative each tick and retain the better bearing.
        func score(_ h: Float, _ gap: Float) -> Float {
            let high = max(excess(g, k + 11), g.spot(mid).y - cap[mid])
            let fold = simd_dot(g.spot(mid) - s, g.spot(tip) - g.spot(mid)) / (u * v)
            let limit: Float = arm ? -0.80 : -0.76
            return max(0, limit - fold) * 0.6 + max(0, h - 0.006) * 4 + max(0, gap - 0.009) + max(0, high - 0.003) * 0.9
        }
        let penalty = score(need, gap)
        // Keep the bend through a push until a limb actually catches or loses support.
        let caught = need > 0.009 || gap > 0.02
        if w > 0.87 && test == nil && penalty > 0.002 && (!canRoll || near || sliding && caught) {
            for j in stride(from: k + 3, through: k + 11, by: 4) { remember(g, j) }
            let angles: SIMD8<Float> =
                arm ? SIMD8(1.48, 0.57, 1.98, 1.09, 0.32, 1.75, 0.81, 1.29) : SIMD8(0.09, 0.49, 0.67, 0.19, 0.37, 0.81, 0.54, 0.13)
            let bent: SIMD8<Float> = SIMD8(1.64, 1.42, 1.8, 1.28, 1.55, 1.75, 1.36, 1.5)
            let candidate = (arm || option[k] % 16 < 6 ? angles : bent)[Int(option[k]) % 8]
            option[k] += 1
            let other = drape(b, m, k, size, w, candidate)
            let air = -min(depth(skin.detail[k + 7], g, m), depth(skin.detail[k + 11], g, m)) / size
            if score(other, air) + 0.001 < penalty {
                bearing[k] = candidate
                return other
            }
            for j in stride(from: k + 3, through: k + 11, by: 4) { revert(g, j) }
        }
        return need
    }

    private func relaxed(_ g: Rig, _ k: Int) -> Bool {
        let a = skin.pivots[k + 3], mid = g.spot(skin.pivots[k + 7]), end = g.spot(skin.pivots[k + 11])
        let d = mid - g.spot(a)
        if simd_dot(simd_normalize(d), simd_normalize(end - mid)) < (k < 2 ? -0.76 : -0.81) { return false }
        if k >= 2 { return true }
        let local = g.plain(g.parent[a]).inverse.act(d)
        return (-0.348...1.91).contains(atan2(local.z, -local.y))
    }

    // Lower the two contacts independently. At a riser, pivot about the socket and
    // try the other side of the bend before giving up the original bearing.
    private func unweight(_ g: Rig, _ m: simd_float4x4, _ k: Int, _ size: Float) {
        let a = k + 3, j = k + 7, end = k + 11
        let h = depth(skin.detail[j], g, m), d = depth(skin.detail[end], g, m)
        let top = depth(skin.detail[a], g, m)
        if max(top, h, d) < 0.009 && relaxed(g, k) {
            if min(h, d) > -0.013 || h > -0.013 && pitchTip(g, m, k, 0.008) { return }
        }
        let mid = skin.pivots[j], tip = skin.pivots[end]
        let socket = g.spot(skin.pivots[a]), from = g.spot(tip)
        for link in [a, j, end] { remember(g, link) }
        for pass in 0..<8 {
            let sign: Float = pass % 2 == 0 ? 1 : -1
            let angle = Float(pass / 2) * sign * 0.1
            let turn = simd_quatf(angle: angle, axis: V3(0, 1, 0))
            let pivot = g.spot(mid)
            let fold = k >= 2 && pass >= 6
            let center = fold ? pivot : socket
            var target = center + turn.act(from - center)
            if pass > 1 {
                let axis = simd_normalize(from - pivot)
                swing(g, j, simd_quatf(angle: sign * 0.45, axis: axis), pivot)
                if !fold { target += (socket - target) * (k < 2 ? Float(pass / 2) * 0.09 : 0.06) }
            }
            // If the upper arm already bears weight, lower the wrist by pitching the fingers up.
            if h < -0.013 && d > -0.013 && pass < 6 { tipDown(g, k, -0.24) }
            var ankle = depth(skin.detail[end], g, m), knee = pass >= 6 ? 0 : h
            var upper = top, low = -Float.infinity, high = cap[mid]
            // Bracket the elbow between sleeve contact and forearm support. A full
            // correction can jump back and forth across the edge indefinitely.
            for attempt in 0..<4 {
                target.y = min(g.spot(tip).y + (ankle - 0.004) / size, g.spot(tip).y - excess(g, end))
                let height = g.spot(mid).y
                let wanted = height + (upper > 0.009 ? upper : knee) / size
                let y = low.isFinite ? (low + high) * 0.5 : min(high, wanted)
                bend(g, k, target, y, other: attempt == 0 && pass == 1)
                knee = depth(skin.detail[j], g, m)
                ankle = depth(skin.detail[end], g, m)
                upper = depth(skin.detail[a], g, m)
                if max(upper, knee) > 0.009 { low = g.spot(mid).y } else { high = g.spot(mid).y }
                if min(knee, ankle) > -0.0147 && max(knee, ankle) < 0.009 && relaxed(g, k)
                    && excess(g, j) < 0.0001 && excess(g, end) < 0.0001 && upper < 0.009
                    && depth(skin.detail[k < 2 ? 0 : 1], g, m) < 0.009
                {
                    return
                }
            }
            for link in [a, j, end] { revert(g, link) }
        }
    }

    private let floor = FallGround(), contacts = FallContacts()
    private var world = matrix_identity_float4x4, back = matrix_identity_float4x4
    private var previous: [simd_float4x4], joints: [simd_float4x4]
    // Reuse the same buffers for alternative bends and for the target pose.
    private var keep: [simd_float4x4], origins: [simd_float4x4]
    // Heights before and after correction are in world space. The ceiling is relative to the rig.
    private var raw: [Float], cap: [Float], last: [Float]
    private var sockets: [V4]
    private var canHold = false
    private var bounds = [Float](repeating: 0, count: 256)
    private var patch = V2(repeating: 1e9)
    private var rough = false
    private var fresh = true, near = false
    private var away = V2.zero
    private var complete = false, supportOffset: Float = 0, curl: Float = 0, lean: Float = 0
    private var drift = V3.zero
    private var elapsed: Float = 0, pitch: Float = 0
    private var pins = [V2](repeating: .zero, count: 4)
    private var toes = [V2](repeating: .zero, count: 2)
    private var fine = false
    private var locked = SIMD4<Int32>.zero
    private var riseLimit: Float = 0
    private(set) var kick: Float = 0
    private(set) var standing: Float = 0
    private(set) var supported = false
    private(set) var supportingKnee = 1
    private var sliding = false, swivel: Float = 0
    private var lastCenter = V2.zero
    private var baseSpeed: Float = 0, impactSpeed: Float = 0

    init(_ skin: FallSkin) {
        self.skin = skin
        previous = Array(repeating: matrix_identity_float4x4, count: skin.links.count)
        joints = previous
        keep = previous
        origins = previous
        raw = Array(repeating: 0, count: skin.links.count)
        cap = raw
        last = raw
        sockets = Array(repeating: .zero, count: raw.count)
    }

    private func wall(_ g: Rig, _ m: simd_float4x4, _ initial: V2 = .zero, final: Bool = false) -> V2 {
        let mid = m * V4(g.spot(0), 1), at = V2(mid.x, mid.z)
        var move = initial
        if len(move) < 0.0005 { move = .zero }
        guard let city = Self.city, city.resolve(at, 1.4, y: m.columns.3.y) != nil else { return move }
        near = true
        contacts.prepare(at)
        let palette = g.palette
        // Posts still need a narrow phase, but the last pass always has to clear the facade.
        if let (origin, normal) = final ? contacts.facade(at, m.columns.3.y) : contacts.plane(at, m.columns.3.y) {
            var inset: Float = 0
            for j in skin.bones.indices {
                for v in final ? skin.full(j) : skin.sections[j] {
                    let p = m * v.at(palette)
                    inset = max(inset, simd_dot(V2(p.x, p.z) + move - origin, normal) + (final ? 0 : 0.021))
                }
            }
            return move - normal * inset
        }
        for link in skin.outline {
            for v in link {
                let p = m * v.at(palette), x = V2(p.x, p.z) + move
                if let back = contacts.out(x, m.columns.3.y) {
                    move += back
                } else if let hit = contacts.resolve(city, x, 0.01, m.columns.3.y, p.y - m.columns.3.y) {
                    move += hit.0 - x
                }
            }
        }
        return move
    }

    // Skip a height query for vertices well above the nearby treads.
    private func prepareBounds(_ center: V2) {
        // A narrow strip beside a wall can fall between the height samples.
        if sliding && near && rough {
            patch = V2(repeating: 1e9)
            return
        }
        let origin = V2(center.x.rounded(), center.y.rounded()) - 2
        if origin == patch { return }
        patch = origin
        for i in bounds.indices { bounds[i] = -1000 }
        for z in 0...16 {
            for x in 0...16 {
                let p = patch + V2(Float(x), Float(z)) * 0.25
                let high = floor.high(p) + 0.025
                let i = z * 16 + x
                if x < 16 && z < 16 { bounds[i] = max(bounds[i], high) }
                if x > 0 && z < 16 { bounds[i - 1] = max(bounds[i - 1], high) }
                if x < 16 && z > 0 { bounds[i - 16] = max(bounds[i - 16], high) }
                if x > 0 && z > 0 { bounds[i - 17] = max(bounds[i - 17], high) }
                if z > 1 && x < 16 { bounds[i - 32] = max(bounds[i - 32], high) }
                if z < 15 && x > 0 { bounds[i + 15] = max(bounds[i + 15], high) }
                if x > 1 && z > 0 { bounds[i - 18] = max(bounds[i - 18], high) }
                if x < 15 && z < 16 { bounds[i + 1] = max(bounds[i + 1], high) }
            }
        }
    }

    @inline(__always) private func contact(_ p: V4, _ best: Float) -> Float {
        let x = V2(p.x, p.z)
        let at = (x - patch) * 4
        if at.x >= 0 && at.y >= 0 && at.x < 16 && at.y < 16 && p.y + best > bounds[Int(at.x) + Int(at.y) * 16] { return -10 }
        return floor.high(x) - p.y
    }

    private func depth(_ points: [FallSkin.Point], _ g: Rig, _ m: simd_float4x4, _ seed: Float = -10) -> Float {
        floor.depth(points, g.palette, m, patch, bounds, seed)
    }

    private func surface(_ j: Int, _ g: Rig, _ m: simd_float4x4, rejectAbove: Float = .infinity) -> Float {
        let a = depth(skin.outline[j], g, m)
        if a > rejectAbove || a < (rough ? -0.24 : -0.12) { return a }
        if j == 2 && fine { return depth(skin.head, g, m, a) }
        if rough || j < 3 || j >= 11 { return depth(skin.detail[j], g, m, a) }
        return depth(skin.sections[j], g, m, a) + 0.004
    }

    private func slide(_ g: Rig, _ j: Int, _ d: V3) {
        for i in skin.bones[j] {
            g.globals[i].columns.3 += V4(d, 0)
            g.palette[i].columns.3 += V4(d, 0)
        }
    }

    private func rotate(_ g: Rig, _ q: simd_quatf, _ p: V3) {
        var r = simd_float4x4(q)
        r.columns.3 = V4(p - q.act(p), 1)
        for i in skin.links.indices {
            g.globals[i] = r * g.globals[i]
            g.palette[i] = r * g.palette[i]
        }
    }

    // The elbow or knee lies on a circle about the line joining the two ends.
    private func bend(_ g: Rig, _ k: Int, _ target: V3, _ y: Float, other: Bool = false) {
        let a = skin.pivots[k + 3], b = skin.pivots[k + 7], c = skin.pivots[k + 11]
        let s = g.spot(a), e = g.spot(b), t = g.spot(c)
        let u = simd_distance(g.pivot[b], g.pivot[a]), v = simd_distance(g.pivot[c], g.pivot[b])
        // At fixed height each joint moves on a horizontal circle.
        var endY = clampf(target.y, s.y - u - v, s.y + u + v)
        let flat = V2(target.x - s.x, target.z - s.z), dist = len(flat)
        if locked[k] != 0 {
            let drop = sqrt(max(0, (u + v) * (u + v) - dist * dist))
            endY = max(endY, s.y - drop)
        }
        let axis = dist > 1e-5 ? flat / dist : V2(0, 1)
        let r = min(len(V2(dist, endY - s.y)), u + v)
        let along = (r * r + u * u - v * v) / (2 * max(r, 0.001))
        let center = s.y + along * (endY - s.y) / max(r, 0.001)
        let radius = sqrt(max(0, u * u - along * along)) * min(1, dist / max(r, 0.001))
        let h = clampf(y, min(cap[b], center - radius), center + radius)
        let midY = clampf(h, max(s.y - u, endY - v), min(s.y + u, endY + v))
        let f = sqrt(max(0, u * u - (midY - s.y) * (midY - s.y)))
        let l = sqrt(max(0, v * v - (midY - endY) * (midY - endY)))
        let reach = clampf(dist, abs(f - l), f + l)
        let d = reach > 0.00001 ? (f * f - l * l + reach * reach) / (2 * reach) : 0
        // A planted wrist can pass directly under its shoulder. Choose the elbow
        // nearest the one on screen as the two solutions trade sides.
        var pole = V2(e.x - s.x, e.z - s.z)
        if k >= 2 && locked[k] != 0 && canRoll {
            let last = back * joints[b].columns.3
            pole = V2(last.x - s.x, last.z - s.z)
        }
        let sign: Float = (simd_dot(pole, perp(axis)) < 0) != other ? -1 : 1
        let x = s + v3(axis * d + perp(axis) * sign * sqrt(max(0, f * f - d * d)), midY - s.y)
        let end = s + v3(axis * reach, endY - s.y)
        func orient(_ i: Int, _ j: Int, _ start: V3, _ end: V3) {
            let q = g.turn(i), from = q.act(g.pivot[j] - g.pivot[i])
            g.set(i, simd_quatf(from: simd_normalize(from), to: simd_normalize(end - start)) * q, start)
        }
        orient(a, b, s, x)
        orient(b, c, x, end)
        slide(g, k + 11, end - t)
    }

    // Trial bends share one scratch pose. Keep it separate from the last displayed frame.
    private func remember(_ g: Rig, _ j: Int) {
        for i in skin.bones[j] {
            keep[i] = g.palette[i]
            origins[i] = g.globals[i]
        }
    }

    private func revert(_ g: Rig, _ j: Int) {
        for i in skin.bones[j] {
            g.palette[i] = keep[i]
            g.globals[i] = origins[i]
        }
    }

    private func restore(_ g: Rig, _ j: Int) {
        for i in skin.bones[j] {
            g.palette[i] = back * previous[i]
            g.globals[i] = back * joints[i]
        }
    }

    private func excess(_ g: Rig, _ j: Int) -> Float {
        var d: Float = -10
        for i in skin.bones[j] { d = max(d, g.spot(i).y - cap[i]) }
        return d
    }

    // The ankle and wrist carry the foot and fingers. The two adjacent bones turn to meet them.
    private func fitLimb(_ g: Rig, _ m: simd_float4x4, _ k: Int, _ size: Float, _ plant: Bool, _ settle: Float, tuck: Float = 0) -> Float {
        let a = 3 + k, b = 7 + k, c = 11 + k
        let s = g.spot(skin.pivots[a]), mid = skin.pivots[b], tip = skin.pivots[c]
        let pressed = plant && locked[k] != 0
        if pressed { restore(g, c) }
        var target = g.spot(tip)
        if plant && !pressed && k >= 2 && !fallBack && !canRoll {
            // Put the palm nearer the shoulder before loading the arm.
            let d = s - target
            slide(g, c, V3(d.x, 0, d.z) * 0.52)
            target = g.spot(tip)
        }
        var y = min(g.spot(mid).y, cap[mid])
        var low = surface(c, g, m) / size
        var maxY = target.y - excess(g, c)
        if low > maxY - target.y + 0.005 && !fresh && !pressed {
            restore(g, c)
            if plant && k == 3 {
                let d = target - g.spot(tip)
                slide(g, c, V3(d.x, 0, d.z))
            }
            target = g.spot(tip)
            maxY = target.y - excess(g, c)
            low = depth(skin.outline[c], g, m) / size
        }
        let seat = plant || (k < 2 && settle > 0)
        target.y = min(maxY, target.y + max(plant ? -2 : (k < 2 ? -0.4 * settle : 0), low))
        if tuck > 0 {
            let d = s - target
            target += V3(d.x, 0, d.z) * (0.18 * tuck)
            y = min(cap[mid], y + 0.15 * tuck)
            target.y = min(maxY, target.y + 0.075 * tuck)
        }
        let u = simd_distance(g.pivot[skin.pivots[a]], g.pivot[mid])
        let v = simd_distance(g.pivot[mid], g.pivot[tip])
        let length = u + v
        if pressed {
            let d = target - s
            let r = simd_length(d)
            let base = (r * r + u * u - v * v) / (2 * max(r, 0.001))
            let h = sqrt(max(0, u * u - base * base)) * len(V2(d.x, d.z)) / max(r, 0.001)
            y = clampf(y, s.y + d.y * base / max(r, 0.001) - h, s.y + d.y * base / max(r, 0.001) + h)
        }
        var need: Float = 0
        for pass in 0..<4 {
            // Draw an unplanted end in to make room for the bend.
            if !pressed {
                target.y = min(maxY, target.y, cap[mid] + v)
                let flat = V2(target.x - s.x, target.z - s.z)
                let reach = sqrt(max(0, length * length - (target.y - s.y) * (target.y - s.y)))
                if len(flat) > reach { target = s + v3(norm(flat) * reach, target.y - s.y) }
            }
            bend(g, k, target, y)
            let full = pass > 0
            func check(_ j: Int) -> Float { (full ? surface(j, g, m) : depth(skin.outline[j], g, m)) / size }
            let upper = check(a), lower = check(b), end = check(c)
            need = max(upper, lower, end)
            if full && need < 0.004 && (!seat || end > -0.003) { break }
            if pass == 3 { break }
            if !fresh && pass == 1 && !plant && need > 0.006 {
                restore(g, c)
                target = g.spot(tip)
                maxY = target.y - excess(g, c)
                target.y = min(maxY, target.y + (seat ? surface(c, g, m) / size : riseLimit))
                restore(g, b)
                y = min(cap[mid], g.spot(mid).y + riseLimit)
                continue
            }
            let lift = max(0, upper, lower)
            if lift > 0.001 {
                y = min(cap[mid], g.spot(mid).y + 1.6 * lift)
                if !pressed && pass > 0 {
                    let d = s - target
                    target += V3(d.x, 0, d.z) * min(0.18, lift * 1.5)
                }
            }
            target.y = min(maxY, g.spot(tip).y + (seat ? end : max(0, end)))
        }
        if plant && k >= 2 {
            // A straight arm can still put the fingers down by turning the wrist.
            for _ in 0..<3 {
                let drop = -depth(skin.detail[c], g, m) / size
                if drop < 0.006 { break }
                tipDown(g, k, min(0.42, (drop - 0.003) / 0.17))
            }
            need = max(need, depth(skin.detail[c], g, m) / size)
        }
        return need
    }

    // Match the slope with a single rotation about the pelvis.
    private func trunk(_ g: Rig, _ m: simd_float4x4, _ b: Body, _ weight: Float, _ rise: Float, _ size: Float, _ dt: Float) -> Float {
        let hip = g.spot(0), d = g.spot(g.chest) - hip
        let run = len(V2(d.x, d.z))
        if run > 0.05 {
            let axis = simd_normalize(V3(-d.z, 0, d.x))
            if pitch != 0 { rotate(g, simd_quatf(angle: pitch, axis: axis), hip) }
            var angle: Float = 0
            if weight > 0 {
                let hips = surface(0, g, m)
                var body: Float = -10
                let palette = g.palette
                for v in skin.detail[1] where v.p.y > g.pivot[0].y + 0.18 {
                    let p = m * v.at(palette)
                    body = max(body, contact(p, body))
                }
                var head = surface(2, g, m)
                if head > body - 0.015 && head > hips - 0.05 {
                    // Let the neck take a little of the slope.
                    let theta = weight * clampf((head - body + 0.025) * 9, 0, 0.47)
                    let neck = g.parent[g.head]
                    let pin = g.spot(neck)
                    var r = simd_float4x4(simd_quatf(angle: theta, axis: axis))
                    r.columns.3 = V4(pin, 1) - r * V4(pin, 0)
                    for i in skin.bones[2] {
                        g.globals[i] = r * g.globals[i]
                        g.palette[i] = r * g.palette[i]
                    }
                    g.globals[neck] = r * g.globals[neck]
                    g.palette[neck] = r * g.palette[neck]
                    head = surface(2, g, m)
                }
                let delta = max((body - hips - 0.012) / run, (head - hips - 0.004) / max(run, 0.65))
                angle = clampf(pitch + delta / size, -0.68, 0.68) * weight
            }
            let speed: Float = weight > 0.98 && b.bed.thrown && !b.lays ? 4 : 1.8
            let step = clampf(angle - pitch, -dt * speed, dt * speed)
            pitch += step
            if step != 0 { rotate(g, simd_quatf(angle: step, axis: axis), hip) }
        }
        var low: Float = -10
        var lift: Float = 0
        // Tilt away from a loaded shoulder, keeping the trunk in one piece.
        for attempt in 0..<4 {
            var toe = hip
            low = -10
            for j in 0..<3 {
                let probe = depth(skin.outline[j], g, m) / size
                if probe < (rough ? -0.26 : -0.06) && weight == 0 && rise < 0 { continue }
                let palette = g.palette
                for v in skin.detail[j] {
                    let p = v.at(palette), q = m * p
                    let h = contact(q, low * size) / size
                    if h > low {
                        low = h
                        toe = V3(p.x, p.y, p.z)
                    }
                }
            }
            supported = low > 0.004 || away != .zero
            var top: Float = -10, at = hip
            func limit(_ i: Int, _ ceiling: Float) {
                let d = g.spot(i).y - ceiling
                if d > top {
                    top = d
                    at = g.spot(i)
                }
            }
            for i in cap.indices where skin.links[i] < 3 { limit(i, cap[i]) }
            for k in 0..<4 {
                let a = skin.pivots[k + 3], c = skin.pivots[k + 11], mid = skin.pivots[k + 7]
                let u = simd_distance(g.pivot[a], g.pivot[mid]), v = simd_distance(g.pivot[mid], g.pivot[c])
                limit(a, min(cap[a], u + min(cap[mid], cap[c] + v)))
                if k == 1 && b.bed.on == mid && rise >= 0 {
                    let p = m * V4(g.spot(a) + V3(0, 0, -0.09), 1)
                    let h =
                        (min(floor.high(V2(p.x, p.z)), floor.high(V2(p.x, p.z) + V2(m.columns.2.x, m.columns.2.z) * 0.11)) - m.columns.3.y)
                        / size
                    limit(a, h + u + 0.014)
                }
                if rise >= 0 && locked[k] != 0 && (k < 2 ? b.bed.toe[k] : b.bed.hand[k - 2]) != nil {
                    let p = back * joints[c].columns.3
                    let d = g.spot(a) - V3(p.x, p.y, p.z)
                    let flat = len(V2(d.x, d.z)), r = u + v - 0.001
                    let h = sqrt(max(0, r * r - flat * flat))
                    var ceiling = p.y + h
                    if cap[mid] < p.y + h * v / r {
                        let lower = sqrt(max(0, v * v - (cap[mid] - p.y) * (cap[mid] - p.y)))
                        let side = max(0, flat - lower)
                        ceiling = min(ceiling, cap[mid] + sqrt(max(0, u * u - side * side)))
                    }
                    limit(a, ceiling)
                }
            }
            lift = max(low - 0.004, min(-top, max(-weight * 0.4, low)))
            let miss = low + top
            guard miss > 0.002 && attempt < 3 else { break }
            let d = toe - at
            let r = len(V2(d.x, d.z))
            guard r > 0.02 else { break }
            let q = simd_quatf(angle: min(0.16, miss / r), axis: V3(-d.z, 0, d.x) / r)
            rotate(g, q, hip)
        }
        g.slide(V3(0, lift, 0))
        return low - lift
    }

    func fit(_ b: Body, _ n: Node, _ dt: Float, flying: Bool, down: Bool, rise: Float) {
        let g = b.rig, m = b.node.place, size = max(b.node.simdScale.x, 0.1)
        Self.audit?.capture(g)
        // Ped.knock keeps the lying pose in flight. Measure the base each tick
        // so the tail of the first slide cannot look like a new push.
        let center = V2(m.columns.3.x, m.columns.3.z)
        let stop: Float = b.bed.thrown ? Tumble.pause : 0.8
        let pace = dt > 0 ? dist(center, lastCenter) / dt : 0
        lastCenter = center
        if !down || rise >= 0 {
            sliding = false
        } else if !b.lays && elapsed >= stop - 0.001 && (flying || pace > baseSpeed + 0.1) {
            sliding = true
            away = .zero
            swivel = 0
            impactSpeed = pace
            drift = .zero
            supportOffset = 0
            curl = 0
            lean = 0
            shoulderLift = .zero
        }
        baseSpeed = pace
        let lying = down && (!flying || sliding) && rise < 0
        if lying { elapsed += dt }
        if sliding && (flying || pace > 0.02) {
            complete = false
            elapsed = stop - 0.5
        }

        standing = down ? 0 : standing + dt
        riseLimit = dt * 0.58 / size
        // Subtract world positions before inverting to keep small movements precise.
        var base = m
        var local = world
        local.columns.3 -= m.columns.3
        local.columns.3.w = 1
        base.columns.3 = V4(0, 0, 0, 1)
        back = base.inverse * local
        // Both the initial fit and any correction after planting share one attachment allowance.
        canHold = !fresh
        for i in raw.indices {
            let j = g.parent[i]
            if j >= 0 && skin.links[i] < 7 {
                let v = g.palette[j].transpose * (g.globals[i].columns.3 - g.globals[j].columns.3)
                sockets[i] = v * V4(1, 1, 1, 0)
                let d = previous[j].transpose * (joints[i].columns.3 - joints[j].columns.3) - v
                if simd_length(V3(d.x, d.y, d.z)) * size > 0.009 { canHold = false }
            }
            let h = g.spot(i).y * size + m.columns.3.y
            cap[i] = fresh ? 100 : (last[i] - m.columns.3.y + max(0, h - raw[i])) / size + riseLimit
            raw[i] = h
        }
        floor.prepare(center)
        if !sliding { prepareBounds(center) }
        let level = floor.high(center)
        rough = false
        for j in 0..<8 {
            let a = Float(j) * Float.pi / 4
            let d = V2(cos(a), sin(a))
            if abs(floor.high(center + d) - level) > 0.055 {
                rough = true
                break
            }
        }
        if sliding {
            near = Self.city?.resolve(center, 1.4, y: m.columns.3.y) != nil
            if near { contacts.prepare(center) }
            prepareBounds(center)
            if !rough || baseSpeed > 0.02 || len(away) > 0.22 { away *= exp(-16 * dt) }
            if len(away) < 0.0005 { away = .zero }
        } else {
            near = false
            away = wall(g, m, away * exp(-16 * dt))
        }
        if away != .zero { g.slide(n.simdOrientation.inverse.act(v3(away, 0)) / size) }
        // Keep the final contact points still while the horizontal trail dies away.
        if lying || flying { approach(b, dt, flying) }
        if lying
            && (complete && canHold
                || !b.lays && elapsed > stop + (sliding ? 0.29 : 0.001))
        {
            let same = simd_equal(world, m)
            if same { back = matrix_identity_float4x4 }
            for j in skin.bones.indices { restore(g, j) }
            if rough && !same { keepContacts(g, m) }
            return
        }
        // A second push restarts the settling time with all the lying weights in place.
        let age = sliding ? stop : elapsed
        // Recovery follows the incoming motion. Start the reach for the first
        // plant from the joints that actually came to rest.
        if rise >= 0 && rise < 0.19 && dt > 0 && !fresh {
            for j in skin.bones.indices { remember(g, j) }
            blend(g, size, min(1, dt / max(dt, 0.19 - rise)) * smooth(0, 0.052, rise))
        }
        let weight = lying ? smooth(0.30, 0.57, age) : 0
        // Leave the arms time to come around the chest on a forward fall.
        let early = !b.bed.thrown && !fallBack
        let soft = lying ? smooth(b.bed.thrown ? 0.08 : canRoll ? 0.29 : 0.345, stop - (early ? 0.27 : 0.215), age) : 0
        let loose = lying ? smooth(b.bed.thrown ? 0.09 : canRoll ? 0.29 : 0.345, stop - (early ? 0.26 : 0.20), age) : 0
        if lying && rough && !b.bed.thrown && !sliding && elapsed > 0.51 {
            let shift = back * joints[0].columns.3
            let p = g.spot(0)
            g.slide(V3(shift.x - p.x, 0, shift.z - p.z))
        }
        if loose == 1 && rough && (!near || sliding) {
            g.slide(drift)
            if !b.bed.thrown && !sliding { drift = .zero }
        }
        var target = m
        let turn = simd_quatf(angle: swivel, axis: V3(0, 1, 0))
        if sliding && swivel != 0 {
            var r = simd_float4x4(turn)
            let hip = g.spot(0)
            r.columns.3 = V4(hip - turn.act(hip), 1)
            target = m * r
        }
        var need = soft > 0 ? relax(b, target, size, soft) : trunk(g, m, b, weight, rise, size, dt)
        for k in 0..<4 {
            if loose > 0 {
                var load = drape(b, target, k, size, loose)
                if k >= 2 && loose > 0.9 && load > 0.009 {
                    let h = depth(skin.detail[k + 3], g, target) / size
                    if h > 0.008 { shoulderLift[k - 2] = min(0.46, shoulderLift[k - 2] + min(0.065, h * 5)) }
                }
                if load > 0.008 && loose < 0.85 {
                    restore(g, k + 11)
                    load = fitLimb(g, m, k, size, false, weight)
                }
                need = max(need, load)
                continue
            }
            // Gather the pressing palm before its pin takes the weight.
            if k == 3 && !fallBack && rise >= 0 && locked[k] == 0 && rise < 0.1 && dt > 0 {
                let a = b.limbs!.arms[1], w = g.spot(a.hand)
                let d = g.spot(a.upper) + V3(-0.022, 0, -0.048) - w
                let share = min(1, dt / max(dt, 0.08 - rise + dt)) * smooth(0, 0.019, rise)
                let q = Limbs.basis(V3(-0.2, 0, 1), V3(0, -1, 0)) * a.ih
                let now = g.plain(a.hand)
                swing(g, 14, simd_slerp(now, q, share) * now.inverse, w)
                slide(g, 14, V3(d.x, 0, d.z) * share)
            }
            if k == 3 && locked[k] == 0 && !fallBack && !canRoll, let pin = b.bed.hand[1] {
                let p = m.inverse * V4(pin, 1)
                let a = b.limbs!.arms[1], w = g.spot(a.hand)
                let q = Limbs.basis(V3(-0.2, 0, 1), V3(0, -1, 0)) * a.ih
                swing(g, 14, q * g.plain(a.hand).inverse, w)
                b.limbs!.close(g, 1, .flat, 1)
                slide(g, 14, V3(p.x, p.y, p.z) - w)
            }
            let plant = down && rise >= 0 && (k < 2 ? b.bed.toe[k] : b.bed.hand[k - 2]) != nil
            if !plant { locked[k] = 0 }
            let tuck = rough && k < 2 && !plant && rise > 0 && rise < 0.28 && b.bed.on < 0
            need = max(need, fitLimb(g, m, k, size, plant, weight, tuck: tuck ? smooth(0, 0.12, rise) : 0))
        }
        if sliding && swivel != 0 { rotate(g, turn, g.spot(0)) }
        let press = max(surface(0, g, m), surface(1, g, m)) / size
        if loose == 1 {
            // The sleeves change which rib bears on the step. Feed that difference back to the neck fit.
            supportOffset = clampf(supportOffset + clampf(press - 0.004, -0.025, 0.025), -0.065, 0.09)
            if rough && elapsed < stop + 0.18 && surface(1, g, m) < (-0.012 * size) { curl = min(0.15, curl + 0.026) }
        }
        need = max(need, press)
        if near {
            let extra = wall(g, m)
            g.slide(n.simdOrientation.inverse.act(v3(extra, 0)) / size)
            away += extra
            if extra != .zero && !flying { for j in skin.detail.indices { need = max(need, surface(j, g, m) / size) } }
        }
        var ceiling: Float = 10
        for i in cap.indices { ceiling = min(ceiling, cap[i] - g.spot(i).y) }
        // Reserve enough travel to meet the lying depth limit on the next tick.
        let clearance: Float = (lying ? 0.007 : (flying ? 0.015 : 0.012)) / size
        if need - ceiling > clearance && !fresh && !sliding {
            g.slide(V3(0, need - clearance, 0))
            advance(g, m, size, clearance)
        } else {
            // Keep a little clearance for the next fast rotation in flight.
            let pad: Float = flying && !sliding ? 0.020 : (lying ? 0.013 * (1 - weight) - 0.0065 * weight : -0.004)
            let push = min(ceiling, max(0, need + pad))
            if push != 0 { g.slide(V3(0, push, 0)) }
        }

        let anchored = locked
        if down && rise >= 0 {
            plants(b, g, m, size)
            if b.bed.on == skin.pivots[8] {
                // The right knee leads. On a high step the other knee can take the load first.
                supportingKnee = 1
                if !kneel(g, m, size, 1) {
                    if kneel(g, m, size, 0) { supportingKnee = 0 } else { sitBack(g, m, size) }
                }
            }
        }
        if near {
            let extra = wall(g, m, final: true)
            if extra != .zero {
                g.slide(n.simdOrientation.inverse.act(v3(extra, 0)) / size)
                away += extra
                for k in 0..<4 where anchored[k] != 0 { plant(g, m, k, size) }
                // Reaching back to a pin can fold the knee through the same wall.
                if anchored != .zero && anchored == locked && canHold && len(wall(g, m, final: true)) > 0.001 {
                    for j in skin.bones.indices { restore(g, j) }
                }
            }
        }
        let resting = loose == 1 && elapsed >= stop - 0.105
        if resting && elapsed < stop - dt && rough && !near && depth(skin.detail[2], g, m) > -0.03 {
            for k in 0..<4 { unweight(g, m, k, size) }
        }
        finish(b, m, size, (resting ? 0.0095 : lying ? 0.009 : flying ? 0.016 : 0.0145) / size, resting)
        if loose == 1 {
            settle(b, m, dt, stop, free: need - ceiling <= clearance)
            if !complete && elapsed >= stop - dt { seat(b, m, size) }
        }
        if sliding {
            // Turn around the hips if clearing the wall would leave them too far from the base.
            if baseSpeed < 0.02 && len(away) > 0.22 {
                let push = n.simdOrientation.inverse.act(v3(away, 0))
                swivel = clampf(swivel + (push.x * push.z > 0 ? -1 : 1) * 2 * dt, -1, 1)
                complete = false
            }
            follow(g, m, size, dt)
        }
        if rise >= 0 && rise <= dt && dt > 0 && !fresh && locked == .zero {
            follow(g, m, size, dt)
        }
        // A new pin belongs to the displayed pose, after wall and ground correction.
        for k in 0..<4 where anchored[k] == 0 && locked[k] != 0 {
            let p = m * V4(g.spot(skin.pivots[k + 11]), 1)
            pins[k] = V2(p.x, p.z)
            if k < 2 {
                let tip = m * V4(g.spot(skin.pivots[k + 15]), 1)
                toes[k] = V2(tip.x, tip.z)
            }
        }
        save(g, m, size, dt)
    }

    // A single vertical translation preserves every attachment and plant. Intersect the
    // allowed depth, support and upward speed intervals on the pose that will be saved.
    private func finish(_ b: Body, _ m: simd_float4x4, _ size: Float, _ margin: Float, _ resting: Bool) {
        let g = b.rig
        var room: Float = 10, low: Float = resting ? -10 : 0, bearing: Float = 10
        for i in cap.indices { room = min(room, cap[i] - g.spot(i).y) }
        if room < -0.0001 { low = -10 }
        for j in skin.detail.indices {
            let seat = resting && (j == 2 || j >= 7) || j >= 11 && locked[j - 11] != 0
            if j == 2 && !seat && depth(skin.outline[j], g, m) < -0.24 { continue }
            let h = depth(skin.full(j), g, m, seat ? -10 : low)
            low = max(low, h)
            if seat { bearing = min(bearing, h) }
        }
        if b.bed.on == skin.pivots[8] && !resting { bearing = min(bearing, depth(skin.knee[supportingKnee], g, m)) }
        let gap = (bearing + (resting ? 0.0145 : 0.014)) / size
        let drop = resting && gap < low / size - margin ? 0 : min(0, gap)
        let lift = max(low / size - margin, min(room, drop))
        if abs(lift) > 0.0001 { g.slide(V3(0, lift, 0)) }
        if lift > room + 0.0002 && !fresh && !sliding {
            fine = true
            advance(g, m, size, margin)
            fine = false
        } else if resting {
            complete = bearing - lift * size >= -0.0145
        }
    }

    // A change of origin can round a planted point onto the other tread.
    private func keepContacts(_ g: Rig, _ m: simd_float4x4) {
        if seated(g, m) { return }
        for pass in 0..<8 {
            let angle = Float(pass) * .pi / 4
            let d = V3(cos(angle), 0, sin(angle)) * 0.0002
            g.slide(d)
            if seated(g, m) { return }
            g.slide(-d)
        }
    }

    private func seated(_ g: Rig, _ m: simd_float4x4) -> Bool {
        for j in skin.detail.indices {
            let h = depth(skin.full(j), g, m, -0.015)
            if locked == .zero {
                if h > 0.0095 || (j >= 7 || j == 2) && h < -0.0149 { return false }
            } else if h > 0.0145 || j >= 11 && locked[j - 11] != 0 && h < -0.0145 {
                return false
            }
        }
        return true
    }

    private func support(_ b: Body, _ m: simd_float4x4) -> FallBalance {
        var load = FallBalance(b, b.limbs!)
        let palette = b.rig.palette
        for j in [0, 1, 5, 6, 11, 12] {
            for v in skin.detail[j] {
                let p = m * v.at(palette)
                if contact(p, -0.014) >= -0.014 { load.touch(v, V2(p.x, p.z), b, b.limbs!, fallBack) }
            }
            if load.balanced { break }
        }
        return load
    }

    // A shin blocked by a riser mustn't hold the whole body in mid-air.
    // Lower the trunk to its bearing, then refit the limbs under their own ceilings.
    private func seat(_ b: Body, _ m: simd_float4x4, _ size: Float) {
        let g = b.rig, pose = g.palette, spots = g.globals
        func supported() -> Bool {
            seated(g, m) && (0..<4).allSatisfy({ relaxed(g, $0) }) && support(b, m).balanced
                && cap.indices.allSatisfy({ g.spot($0).y <= cap[$0] + 0.0001 })
                && (!near || len(wall(g, m, final: true)) < 0.001)
        }
        if !sliding {
            // Use any depth left under the whole body before rocking over a step.
            var room: Float = 0.035
            for j in skin.detail.indices {
                room = min(room, 0.0094 - depth(skin.full(j), g, m))
                if room <= 0 { break }
            }
            if room > 0 {
                g.slide(V3(0, -room / size, 0))
                if !seated(g, m) {
                    for k in 0..<4 { unweight(g, m, k, size) }
                }
                if supported() {
                    complete = true
                    return
                }
                g.palette = pose
                g.globals = spots
            }
        }
        let axis = V3(fallBack ? 1 : -1, 0, 0)
        let hip = g.spot(0)
        var body = max(depth(skin.detail[0], g, m), depth(skin.detail[1], g, m))
        var head = depth(skin.head, g, m)
        // With the neck at its limit, roll the trunk towards the unsupported end.
        for _ in 0..<3 {
            if abs(body - head) < 0.018 { break }
            let angle = clampf((head - body) * 2, -0.15, 0.15)
            rotate(g, simd_quatf(angle: angle, axis: axis), hip)
            body = max(depth(skin.detail[0], g, m), depth(skin.detail[1], g, m))
            head = depth(skin.head, g, m)
        }
        let drop = max(body, head) - 0.006
        g.slide(V3(0, drop / size, 0))
        for k in 0..<4 { unweight(g, m, k, size) }
        if supported() {
            complete = true
        } else {
            g.palette = pose
            g.globals = spots
        }
    }

    // Test the pose that survived the speed limit. The intended pose can be several frames ahead.
    private func settle(_ b: Body, _ m: simd_float4x4, _ dt: Float, _ stop: Float, free: Bool) {
        let g = b.rig
        var balanced = true
        if (rough || abs(roll) > 0.35) && elapsed >= stop - (sliding ? 0.34 : 0.14) {
            // A rib on a riser may carry behind the centre of mass. Lower the shoulders too.
            let load = support(b, m)
            balanced = load.balanced
            // Let a stranded shoulder slide back towards the base.
            if sliding && !balanced && elapsed >= stop - 0.105 { away *= exp(-16 * dt) }
            if !balanced && free {
                lean = clampf(lean + (load.hi < 0 ? -0.035 : 0.035), -0.21, 0.21)
                if lean < -0.07 && (sliding || surface(1, g, m) < -0.025) {
                    bearing[2] = 0.32
                    bearing[3] = 0.32
                }
            }
        }
        if complete { complete = balanced && (0..<4).allSatisfy { relaxed(g, $0) } }
        // A tread can block the thigh before the shin reaches the ground. Let the body
        // settle a little downhill while it still has time to move.
        if !complete && rough && elapsed < stop + 0.1 && free {
            if near && (!sliding || (0..<4).allSatisfy({ relaxed(g, $0) })) { return }
            if elapsed >= stop - 0.105 || (curl > 0.05 && surface(1, g, m) < -0.02) {
                let hip = g.spot(0)
                func height(_ x: Float, _ z: Float) -> Float {
                    let p = m * V4(hip + V3(x, 0, z), 1)
                    return floor.high(V2(p.x, p.z))
                }
                let d = V2(height(-0.45, 0) - height(0.45, 0), height(0, -0.45) - height(0, 0.45))
                if len(d) > 0.01 { drift += v3(norm(d), 0) * min(0.016, dt) }
            }
        }
    }

    // If both thighs catch on the kerb, transfer weight back while keeping the planted palm still.
    private func sitBack(_ g: Rig, _ m: simd_float4x4, _ size: Float) {
        let pose = g.palette, spots = g.globals
        let wrist = skin.pivots[14], p = g.spot(wrist)
        // Do not raise an already loaded knee while waiting for the palm to release.
        if locked[3] != 0 && canHold {
            for j in skin.bones.indices { restore(g, j) }
            for side in [1, 0] where abs(depth(skin.knee[side], g, m)) < 0.015 {
                if abs(surface(14, g, m)) < 0.015 && skin.detail.indices.allSatisfy({ depth(skin.full($0), g, m, 0) < 0.015 }) {
                    supportingKnee = side
                    return
                }
            }
            g.palette = pose
            g.globals = spots
        }
        guard rough && !near else { return }
        var room: Float = 0.16
        for j in 0..<14 { room = min(room, (0.009 - surface(j, g, m)) / size) }
        for dz: Float in [0, 0.045, 0.085, 0.12, -0.04, -0.09, -0.15] {
            if dz == 0 && room <= 0.001 { continue }
            g.slide(V3(0, dz == 0 ? -room : 0, -dz))
            let elbow = skin.pivots[10], height = g.spot(elbow).y
            bend(g, 3, p, dz == 0 ? min(cap[elbow], height) : height)
            if simd_distance(g.spot(wrist), p) < 0.001 && excess(g, 10) < 0.0001
                && skin.detail.indices.allSatisfy({ surface($0, g, m, rejectAbove: 0.013) < 0.013 })
            {
                for side in [1, 0] where kneel(g, m, size, side, short: true) {
                    supportingKnee = side
                    return
                }
            }
            g.palette = pose
            g.globals = spots
        }
    }

    // The knee carries on its front, above the part of the shin that can lie on a lower tread.
    private func kneel(_ g: Rig, _ m: simd_float4x4, _ size: Float, _ side: Int, short: Bool = false) -> Bool {
        let thigh = 3 + side, shin = 7 + side, shoe = 11 + side, sign: Float = side == 0 ? -1 : 1
        let k = skin.pivots[shin], ankle = skin.pivots[shoe]
        func load() -> Float {
            depth(skin.knee[side], g, m)
        }
        var gap = -load()
        if gap < 0.009 { return true }
        for j in [thigh, shin, shoe] { remember(g, j) }
        let foot = g.spot(ankle), s = g.spot(skin.pivots[thigh]), old = g.spot(k)
        let u = simd_distance(s, old), v = simd_distance(old, foot)
        var y = old.y
        let initial = gap
        let ankleLimit = foot.y - excess(g, shoe)
        let kneeBase = m * V4(old, 1), hipBase = m * V4(s, 1)
        for pass in 0..<(short ? 18 : rough ? 80 : 6) {
            // First keep the authored trail, then try either side of a step.
            let sweep = pass < 48 ? pass / 3 : 16 + (pass - 48) / 2
            let attempt = pass % 3
            if attempt == 0 && pass > 0 {
                y = old.y
                gap = sweep < 4 ? 0.012 : initial
            }
            if (8..<16).contains(sweep) && attempt == 0 {
                // A lower tread may be out of reach. Start again on the level below the hip.
                let theta = Float(sweep - 8) * 0.48 - 1.25
                let p = m * V4(s + V3(-sign * sin(theta) * 0.16, 0, -cos(theta) * 0.16), 1)
                y = (floor.high(V2(p.x, p.z)) - m.columns.3.y) / size + 0.058
                gap = 0.002
            }
            if pass >= 48 && pass % 2 == 0 {
                // A shin that crosses a step needs room on the lower tread.
                let sample = sweep % 2 == 0 ? kneeBase : hipBase
                y = (floor.high(V2(sample.x, sample.z)) - m.columns.3.y) / size + 0.06
                gap = 0.002
            }
            y = clampf(y - (gap - 0.002) * (sweep >= 4 && attempt != 0 ? 0.66 : 1) / size, s.y - u, min(cap[k], s.y + u))
            var t = foot
            if sweep == 0 {
                let angle = Float(0.08)
                let axis = V2(-sign * sin(angle), -cos(angle))
                let mid = s + v3(axis * sqrt(max(0, u * u - (s.y - y) * (s.y - y))), y - s.y)
                let trail = norm(V2(foot.x - mid.x, min(-0.08, foot.z - mid.z)))
                t = mid + v3(trail * sqrt(max(0, v * v - (foot.y - y) * (foot.y - y))), foot.y - y)
            }
            if sweep >= 2 {
                let angle =
                    sweep >= 16
                    ? Float((sweep - 16) / 2) * 0.32 - 0.86
                    : sweep >= 8 ? Float(sweep - 8) * 0.48 - 1.25 : SIMD8<Float>(0, 0, 0.34, 1.05, 0.11, 0.78, -0.38, 2.6)[sweep]
                let axis = V2(-sign * sin(angle), -cos(angle))
                let mid = s + v3(axis * sqrt(max(0, u * u - (s.y - y) * (s.y - y))), y - s.y)
                let lower =
                    sweep >= 16
                    ? -angle * 0.53 : sweep >= 8 ? angle * 0.65 : SIMD8<Float>(0, 0, -0.39, 0.53, -0.06, 0.96, -0.5, 0.38)[sweep]
                let endY = clampf(
                    min(ankleLimit, foot.y + (sweep >= 4 ? 0.16 : 0.02)), y - v, y + v)
                t = mid + v3(V2(-sign * sin(lower), -cos(lower)) * sqrt(max(0, v * v - (endY - y) * (endY - y))), endY - y)
                let a = skin.pivots[thigh]
                func aim(_ i: Int, _ j: Int, _ start: V3, _ end: V3) {
                    let q = simd_normalize(simd_quatf(keep[i]))
                    g.set(i, simd_quatf(from: simd_normalize(q.act(g.pivot[j] - g.pivot[i])), to: simd_normalize(end - start)) * q, start)
                }
                aim(a, k, s, mid)
                aim(k, ankle, mid, t)
                slide(g, shoe, t - g.spot(ankle))
            } else {
                bend(g, side, t, y, other: pass % 3 == 2)
            }
            if sweep < 4 {
                let lift = max(surface(shoe, g, m), surface(shin, g, m) * 1.7) / size
                if lift > 0.008 {
                    t.y = min(t.y - excess(g, shoe), t.y + lift)
                    bend(g, side, t, y)
                }
            }

            let contactGap = -load()
            gap = (4..<16).contains(sweep) && attempt != 2 ? min(contactGap, 0.008 - depth(skin.detail[shin], g, m)) : contactGap
            if abs(gap) < 0.0149 && contactGap < 0.0149 && excess(g, shin) < 0.0001 && excess(g, shoe) < 0.0001 {
                // Roll the thigh clear of the lip without moving the knee or ankle.
                if sweep >= 2 && depth(skin.detail[thigh], g, m, 0) > 0.0135 {
                    let axis = simd_normalize(g.spot(k) - s)
                    let roll = simd_quatf(angle: pass % 2 == 0 ? 0.48 : -0.48, axis: axis)
                    swing(g, thigh, roll, s)
                    if abs(load()) >= 0.0149 { continue }
                }
                if surface(thigh, g, m) >= 0.0135 || surface(shin, g, m) >= 0.0135 || surface(shoe, g, m) >= 0.0135
                    || surface(0, g, m) >= 0.0135
                {
                    continue
                }
                if near, let (origin, normal) = contacts.facade(V2(m.columns.3.x, m.columns.3.z), m.columns.3.y) {
                    var blocked = false
                    let palette = g.palette
                    for j in [thigh, shin, shoe] {
                        for v in skin.sections[j] {
                            let p = m * v.at(palette)
                            if simd_dot(V2(p.x, p.z) - origin, normal) > 0.004 {
                                blocked = true
                                break
                            }
                        }
                    }
                    if blocked { continue }
                }
                return true
            }
        }
        for j in [thigh, shin, shoe] { revert(g, j) }
        return false
    }

    private func plants(_ b: Body, _ g: Rig, _ m: simd_float4x4, _ size: Float) {
        var hold = false, newPlant = false
        for k in 0..<4 where (k < 2 ? b.bed.toe[k] : b.bed.hand[k - 2]) != nil {
            // Let the body follow a straight arm down before searching for its landing.
            if k >= 2 && locked[0] == 0 && locked[1] == 0 {
                var drop = -surface(k + 11, g, m)
                if drop > 0.013 {
                    for j in skin.detail.indices {
                        drop = min(drop, 0.01 - surface(j, g, m))
                        if drop <= 0 { break }
                    }
                    if drop > 0 { g.slide(V3(0, -drop / size, 0)) }
                }
            }
            plant(g, m, k, size)
            if locked[k] == 0 {
                newPlant = true
            } else {
                let p = m * V4(g.spot(skin.pivots[k + 11]), 1)
                let tip = m * V4(g.spot(skin.pivots[k + 15]), 1)
                if k < 2 && len(V2(tip.x, tip.z) - toes[k]) > 0.028 { hold = true }
                if len(V2(p.x, p.z) - pins[k]) > 0.028 || abs(surface(k + 11, g, m)) > 0.014 { hold = true }
            }
            locked[k] = 1
        }
        // Wait for the hand to unload if the next pose would pull it off the tread.
        if hold && !newPlant && canHold {
            for j in skin.bones.indices { restore(g, j) }
            if rough && (0..<4).contains(where: { locked[$0] != 0 && abs(surface($0 + 11, g, m)) > 0.014 }) { keepContacts(g, m) }
        }
    }

    private func tipDown(_ g: Rig, _ k: Int, _ angle: Float) {
        let c = k + 11
        let p = g.spot(skin.pivots[c])
        let d = g.spot(skin.pivots[15 + k]) - p
        let r = len(V2(d.x, d.z))
        guard r > 0.01 else { return }
        swing(g, c, simd_quatf(angle: angle, axis: V3(d.z, 0, -d.x) / r), p)
    }

    // Keep the bend where it bears and reach the lower step with fingers or toes.
    private func pitchTip(_ g: Rig, _ m: simd_float4x4, _ k: Int, _ limit: Float) -> Bool {
        let end = k + 11
        // The wrist itself stays fixed. Account for rounding on a joint already at its ceiling.
        let room = max(0, excess(g, end)) + Float.ulpOfOne
        remember(g, end)
        for yaw: Float in [0, 0.18, -0.18, 0.4, -0.4] {
            for pass in 1...10 {
                if yaw != 0 { swing(g, end, simd_quatf(angle: yaw, axis: V3(0, 1, 0)), g.spot(skin.pivots[end])) }
                tipDown(g, k, Float(pass) * 0.09)
                let d = surface(end, g, m)
                if d >= -0.012 && d < limit && excess(g, end) <= room && surface(k + 7, g, m) < limit { return true }
                revert(g, end)
                if d >= limit { break }
            }
        }
        return false
    }

    // Try six points for each foot or wrist angle. Keep the first reachable one.
    private func landing(_ pass: Int, hand: Bool, from p: V3, along d: V3) -> V3 {
        let i = pass % 6
        let ring = pass / 6
        if hand {
            if ring == 0 {
                let inward = SIMD8<Float>(0.68, 0.44, 0.21, 0.84, 0, -0.15, 0, 0)
                return p - V3(d.x, 0, d.z) * inward[i]
            }
            let angle = Float(i) * Float.pi / 3
            return p + V3(cos(angle), 0, sin(angle)) * (ring == 1 ? 0.145 : 0.23)
        }
        let ray = norm(V2(d.x, d.z))
        // Pull the heel in first, then look to either side of the riser.
        if ring < 4 {
            let inward = SIMD8<Float>(0.032, 0.075, 0, -0.012, 0.14, -0.025, 0, 0)
            var t = p - v3(ray, 0) * inward[i]
            if ring >= 2 { t += v3(perp(ray), 0) * (ring == 3 ? 0.13 : -0.13) }
            return t
        }
        let lateral = Float(i % 2 == 0 ? 1 : -1) * (ring == 4 ? 0.12 : 0.22)
        return p + v3(perp(ray) * lateral - ray * (0.025 + 0.02 * Float(i / 2)), 0)
    }

    // Search near the intended plant first. On an edge the foot may have to turn or land on the next tread.
    private func plant(_ g: Rig, _ m: simd_float4x4, _ k: Int, _ size: Float) {
        let a = k + 3, b = k + 7, c = k + 11
        let mid = skin.pivots[b], tip = skin.pivots[c]
        let p = g.spot(tip)
        let anchor = locked[k] != 0
        let prev = anchor ? m.inverse * V4(pins[k].x, m.columns.3.y, pins[k].y, 1) : V4(p, 1)
        let gap = surface(c, g, m) / size
        if gap > -0.010 && gap < 0.010 && (!anchor || len(V2(prev.x - p.x, prev.z - p.z)) * size < 0.025) { return }
        let limit: Float = 0.0138
        for j in stride(from: a, through: c, by: 4) { remember(g, j) }
        let socket = skin.pivots[a]
        let clavicle = g.parent[socket]
        var s = g.spot(socket)
        let base = g.spot(clavicle)
        let delta = s - base
        let axis = V3(delta.z, 0, -delta.x)
        let reach = simd_length(axis)
        let clav = g.plain(clavicle)
        if anchor { restore(g, c) }
        let q = g.spot(tip)
        let d = q - s
        let rings = anchor ? 1 : 12
        for pass in 0..<(rings * 6) {
            // The clavicle can follow a straight arm down a little farther.
            if k >= 2 && reach > 0.03 && pass == (anchor ? 3 : 6) {
                let q = simd_quatf(angle: min(0.18, 0.018 / reach), axis: axis / reach)
                s = base + q.act(delta)
                g.set(clavicle, q * clav, base)
                g.set(socket, g.plain(socket), s)
            }
            if anchor && k >= 2 && pass > 1 { tipDown(g, k, 0.18) }
            if anchor && k < 2 && pass > 2 { tipDown(g, k, 0.13) }

            // Probe both toe-down and heel-down landings without twisting the shin.
            if !anchor && pass > 0 && pass < 36 && pass % 6 == 0 {
                let angle = SIMD8<Float>(0, 0.30, 0.36, -1.10, 0.95, 0.35, 0, 0)
                tipDown(g, k, angle[pass / 6])
            }
            if pass == 36 {
                revert(g, c)
            }
            var t = q
            let y = g.spot(tip).y - excess(g, c)
            if anchor {
                let x = V2(prev.x, prev.z)
                let d = norm(V2(s.x, s.z) - x)
                let to = x + d * ((pass == 0 ? 0 : pass == 1 ? 0.010 : (k >= 2 && near ? 0.017 : 0.026)) / size)
                t = v3(to, t.y)
            } else if pass >= 36 {
                // The ankle may still be folded over the knee, far from the intended plant.
                let angle = Float(pass % 12) * .pi / 6
                let radius: Float = k < 2 ? 0.27 + Float((pass - 36) / 12) * 0.14 : 0.12 + Float((pass - 36) / 12) * 0.13
                t = V3(s.x + radius * cos(angle), q.y, s.z + radius * sin(angle))
            } else {
                t = landing(pass, hand: k >= 2, from: q, along: d)
            }
            slide(g, c, t - g.spot(tip))
            // Reject unreachable treads from the outline before probing every finger.
            t.y += surface(c, g, m, rejectAbove: (y + 0.008 - t.y) * size) / size
            if k < 2 && !anchor && pass >= 6 { t.y += 0.010 / size }
            if t.y > y + 0.007 { continue }
            t.y = min(y, t.y)
            bend(g, k, t, pass == 0 ? min(g.spot(mid).y, cap[mid]) : cap[mid])
            if excess(g, b) > 0.0001 || excess(g, c) > 0.0001 { continue }
            let adjust = surface(c, g, m) / size
            if abs(adjust) > 0.012 {
                t = g.spot(tip)
                t.y = min(y, t.y + adjust)
                bend(g, k, t, cap[mid])
                if excess(g, b) > 0.0001 || excess(g, c) > 0.0001 || abs(surface(c, g, m)) > 0.013 { continue }
            }
            if anchor && len(V2(g.spot(tip).x - prev.x, g.spot(tip).z - prev.z)) * size > 0.028 { continue }
            if excess(g, a) > 0.0001 || abs(surface(c, g, m)) > limit { continue }
            if surface(b, g, m) < limit && surface(a, g, m) < limit && surface(k < 2 ? 0 : 1, g, m) < limit { return }
            if !anchor {
                let e = g.spot(tip)
                let h = g.spot(mid).y
                bend(g, k, e, h, other: true)
                if surface(b, g, m) < limit && surface(a, g, m) < limit && surface(k < 2 ? 0 : 1, g, m) < limit
                    && abs(surface(c, g, m)) < limit
                    && excess(g, b) < 0.0001 && excess(g, c) < 0.0001
                {
                    return
                }
                bend(g, k, e, h, other: true)
            }
        }
        if k >= 2 { g.set(clavicle, clav, base) }
        for j in stride(from: a, through: c, by: 4) { revert(g, j) }
        if (!anchor || k >= 2) && gap < -0.012 { _ = pitchTip(g, m, k, limit) }
    }

    // Interpolate in parent space so the shoulder stays on the clavicle.
    private func blend(_ g: Rig, _ size: Float, _ fraction: Float) {
        for i in g.parent.indices {
            let j = g.parent[i]
            let q = simd_slerp(simd_normalize(simd_quatf(back * previous[i])), g.plain(i), fraction)
            let t = origins[i].columns.3
            var x: V4
            if j < 0 {
                let from = back * joints[i].columns.3
                x = from + (t - from) * fraction
            } else {
                var offset = keep[j].transpose * (t - origins[j].columns.3) * V4(1, 1, 1, 0)
                if fraction == 0 && (i == g.head || i == skin.pivots[5] || i == skin.pivots[6]) {
                    // Turning the neck moves the clavicles. Aim from their new positions.
                    let old = back * joints[i].columns.3 - g.globals[j].columns.3
                    let v = g.palette[j] * offset
                    let rot = simd_quatf(from: simd_normalize(V3(v.x, v.y, v.z)), to: simd_normalize(V3(old.x, old.y, old.z)))
                    g.set(j, rot * g.plain(j), g.spot(j))
                }
                if fraction == 0 && skin.links[i] < 7 {
                    let last = g.palette[j].transpose * (back * joints[i].columns.3 - g.globals[j].columns.3) * V4(1, 1, 1, 0)
                    let delta = last - sockets[i]
                    offset = sockets[i] + delta * min(1, 0.0095 / max(0.0001, simd_length(delta) * size))
                }
                x = g.globals[j].columns.3 + g.palette[j] * offset
            }
            g.set(i, q, V3(x.x, x.y, x.z))
        }
    }

    // Keep the previous lying pose within reach while crossing a riser.
    private func follow(_ g: Rig, _ m: simd_float4x4, _ size: Float, _ dt: Float) {
        let travel = g.globals[0].columns.3 - back * joints[0].columns.3
        let reach = 3.5 * dt / size
        let stride = max(3.5, impactSpeed) * dt / size
        let turn = min(12.4 * dt, 0.42), limit = cos(turn / 2)
        var fraction = min(1, stride / max(0.0001, simd_length(travel)))
        for i in cap.indices {
            let q = simd_normalize(simd_quatf(back * previous[i]))
            let dot = abs(simd_dot(q, g.plain(i)))
            if dot < limit { fraction = min(fraction, turn / (2 * acos(dot))) }
            let d = g.globals[i].columns.3 - back * joints[i].columns.3 - travel
            fraction = min(fraction, reach / max(0.0001, simd_length(d)))
            if g.spot(i).y > cap[i] + 0.0001 {
                let from = (last[i] - m.columns.3.y) / size
                fraction = min(fraction, (cap[i] - from) / (g.spot(i).y - from))
            }
        }
        if fraction >= 1 { return }
        complete = false
        for j in skin.bones.indices { remember(g, j) }
        blend(g, size, max(0, fraction * 0.72))
        if near {
            let extra = wall(g, m, final: true)
            if extra != .zero {
                var d = m.inverse * V4(extra.x, 0, extra.y, 0)
                let move = V2(travel.x, travel.z), push = V2(d.x, d.z)
                // Slide around a post that blocks the direct path.
                if len(push) > 0.01 && simd_dot(norm(push), norm(move)) < -0.65 {
                    let tangent = perp(norm(push))
                    let sign: Float = simd_dot(tangent, move) > 0 ? 1 : -1
                    d += V4(v3(tangent * sign * min(reach * 0.65, len(push)), 0), 0)
                }
                let old = back * joints[0].columns.3
                let step = g.globals[0].columns.3 - old + d
                let limit = max(0, stride * stride * 0.96 - step.y * step.y).squareRoot()
                let t = min(1, limit / max(0.00001, len(V2(step.x, step.z))))
                g.slide(V3(d.x + step.x * (t - 1), 0, d.z + step.z * (t - 1)))
            }
        }
        // After a fast push the hips can trail the base by several treads.
        if simd_length(travel) > 0.8 {
            let mid = m * V4(g.spot(0), 1), center = V2(mid.x, mid.z)
            floor.prepare(center)
            prepareBounds(center)
        }
        var room: Float = 10, lift: Float = 0
        for i in cap.indices { room = min(room, cap[i] - g.spot(i).y) }
        for j in skin.detail.indices {
            lift = max(lift, depth(skin.full(j), g, m) / size - 0.009 / size)
            if lift > room { break }
        }
        if lift > room {
            // Climb in place until the skin can clear the next tread.
            for j in skin.bones.indices { restore(g, j) }
            g.slide(V3(0, riseLimit, 0))
            // Rounding can put a restored point just over the edge.
            if skin.detail.indices.contains(where: { depth(skin.full($0), g, m, 0) > 0.0098 }) {
                g.slide(v3(norm(V2(travel.x, travel.z)) * -0.0003, 0))
            }
        } else if lift > 0 {
            g.slide(V3(0, lift, 0))
        }
    }

    // A sudden change of tread can put the desired pose beyond this frame's speed limit.
    private func advance(_ g: Rig, _ m: simd_float4x4, _ size: Float, _ margin: Float) {
        var fraction: Float = 1
        for i in cap.indices where g.spot(i).y > cap[i] {
            let y = (last[i] - m.columns.3.y) / size
            fraction = min(fraction, (cap[i] - y) / (g.spot(i).y - y))
        }
        fraction = max(0, fraction * 0.92)
        for i in cap.indices {
            origins[i] = g.globals[i]
            keep[i] = g.palette[i]
        }
        blend(g, size, fraction)
        var lift: Float = 0, ceiling: Float = 0
        func measure() {
            lift = -10
            ceiling = 10
            for i in cap.indices { ceiling = min(ceiling, cap[i] - g.spot(i).y) }
            for j in skin.bones.indices {
                lift = max(lift, surface(j, g, m) / size)
                if lift - ceiling > margin { break }
            }
        }
        measure()
        if lift - ceiling <= margin {
            g.slide(V3(0, min(ceiling, max(0, lift - margin)), 0))
        } else {
            if canHold {
                for j in skin.bones.indices { restore(g, j) }
                var lift: Float = 0
                if rough {
                    for j in skin.bones.indices {
                        lift = max(lift, surface(j, g, m) / size - margin)
                        if lift > riseLimit { break }
                    }
                }
                if lift <= riseLimit {
                    g.slide(V3(0, locked == .zero ? riseLimit : lift, 0))
                    return
                }
            }
            blend(g, size, 0)
            // Nod around the head joint before letting a fast tilt move planted feet.
            if locked != .zero {
                let pivot = g.spot(g.head)
                for i in skin.bones[2] where g.spot(i).y > cap[i] {
                    let d = g.spot(i) - pivot
                    let r = len(V2(d.x, d.z))
                    if r > 0.01 {
                        let angle = min(0.15, (g.spot(i).y - cap[i]) / r)
                        swing(g, 2, simd_quatf(angle: angle, axis: V3(d.z, 0, -d.x) / r), pivot)
                    }
                }
            }
            measure()
            if lift - ceiling > margin {
                if rough && locked == .zero {
                    // A small horizontal correction can keep a fast limb on its original tread.
                    var blocked = 0
                    for pass in 0..<24 {
                        let theta = Float(pass % 8) * .pi / 4
                        let d = V3(cos(theta), 0, sin(theta)) * (pass < 8 ? 0.012 : pass < 16 ? 0.045 : 0.095)
                        var shifted = m
                        shifted.columns.3 += m * V4(d, 0)
                        let limit = (margin + ceiling) * size
                        if surface(blocked, g, shifted, rejectAbove: limit) > limit { continue }
                        if let hit = skin.detail.indices.first(where: {
                            $0 != blocked && surface($0, g, shifted, rejectAbove: limit) > limit
                        }) {
                            blocked = hit
                        } else {
                            if len(wall(g, shifted, final: true)) > 0.0001 { continue }
                            g.slide(d + V3(0, ceiling, 0))
                            return
                        }
                    }
                }
                resolveConflict(g, m, size, margin)
            } else {
                g.slide(V3(0, locked == .zero ? ceiling : clampf(lift - 0.002, 0, max(0, ceiling)) + min(0, ceiling), 0))
            }
        }
    }

    // Keep the new joint offsets and try the other side of the bend before raising the pelvis.
    private func resolveConflict(_ g: Rig, _ m: simd_float4x4, _ size: Float, _ margin: Float) {
        // Use the old joint directions before moving a wrist across a riser.
        var shift: Float = 10
        for i in cap.indices where skin.links[i] < 7 { shift = min(shift, cap[i] - g.spot(i).y) }
        g.slide(V3(0, shift, 0))
        for k in 0..<4 {
            restore(g, k + 11)
            let tip = skin.pivots[k + 11], mid = skin.pivots[k + 7]
            let y = min(cap[mid], (back * joints[mid].columns.3).y)
            bend(g, k, g.spot(tip), y)
            let allowance = margin * size
            if surface(k + 3, g, m) > allowance || surface(k + 7, g, m) > allowance || surface(k + 11, g, m) > allowance {
                let need = fitLimb(g, m, k, size, false, 0)
                if need > margin {
                    let end = g.spot(tip), h = g.spot(mid).y
                    bend(g, k, end, h, other: true)
                    if max(surface(k + 3, g, m), surface(k + 7, g, m), surface(k + 11, g, m)) > need * size {
                        bend(g, k, end, h, other: true)
                    }
                }
            }
        }
        for pass in 0..<8 {
            var low: Float = -10, top: Float = -10
            var bottom = V3.zero, at = V3.zero
            for i in cap.indices {
                let d = g.spot(i).y - cap[i]
                if d > top {
                    top = d
                    at = g.spot(i)
                }
            }
            for j in skin.bones.indices {
                if depth(skin.outline[j], g, m) < low * size - 0.2 { continue }
                let palette = g.palette
                for v in (fine && j == 2 ? skin.head : skin.detail[j]) {
                    let p = v.at(palette), q = m * p
                    let h = contact(q, low * size) / size
                    if h > low {
                        low = h
                        bottom = V3(p.x, p.y, p.z)
                    }
                }
            }
            let miss = low + top - margin
            let d = bottom - at
            let r = len(V2(d.x, d.z))
            if miss < 0.0001 || pass == 7 || r < 0.005 {
                g.slide(V3(0, max(-top, low - margin), 0))
                return
            }
            rotate(g, simd_quatf(angle: min(0.05, miss / r), axis: V3(-d.z, 0, d.x) / r), at)
            // Tilting the trunk about one contact can lift the opposite foot or fingers.
            for k in 0..<4 where max(excess(g, k + 7), excess(g, k + 11)) > 0.001 {
                let tip = skin.pivots[k + 11], mid = skin.pivots[k + 7]
                let target = g.spot(tip) - V3(0, max(0, excess(g, k + 11)), 0)
                bend(g, k, target, min(cap[mid], g.spot(mid).y))
            }
        }
    }

    private func save(_ g: Rig, _ m: simd_float4x4, _ size: Float, _ dt: Float) {
        for i in raw.indices {
            if !fresh && dt > 0 { kick = max(kick, (g.spot(i).y - cap[i] + riseLimit) * size / dt) }
            last[i] = m.columns.3.y + g.spot(i).y * size
            previous[i] = g.palette[i]
            joints[i] = g.globals[i]
        }
        world = m
        fresh = false
    }
}

extension Body {
    func contact(_ base: Node, _ dt: Float, flying: Bool = false, down: Bool = true, rise: Float = -1, idle: Bool = false) {
        guard limbs != nil else { return }
        if surface == nil, let skin = FallSkin.of(self) { surface = FallSurface(skin) }
        surface?.fit(self, base, dt, flying: flying, down: down, rise: rise)
        // Keep a stationary shoe on the step until the standing pose can carry it.
        if let surface, surface.standing > 1.05 && !(idle && surface.supported) { self.surface = nil }
    }
}

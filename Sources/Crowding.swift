import Foundation
import simd

// People and vehicles never share a place: whoever is on foot is kept out of the outline of every vehicle, moving or not, and out of the walls at the same time.

extension Chassis.Outline {
    /// the shortest way out for something round of radius r at q (right, ahead of the middle); nil when it is clear
    func out(_ q: V2, _ r: Float) -> V2? {
        var s = -Float.infinity, k = 0
        for i in p.indices {
            let x = simd_dot(q, m[i]) - d[i]
            if x > s {
                s = x
                k = i
            }
        }
        if s >= r { return nil }
        if s > -0.02 {
            var b = Float.infinity, at = q
            for i in p.indices {
                let c = closestOnSeg(p[i], p[(i + 1) % p.count], q).0, e = dist(c, q)
                if e < b {
                    b = e
                    at = c
                }
            }
            if s > 0 { return b >= r ? nil : (q - at) / max(b, 1e-5) * (r - b) }
        }
        return m[k] * (r - s)
    }
}

extension City {
    /// how far a circle reaches into the walls, whichever is worst: 0 when it stands free
    func tight(_ p: V2, _ r: Float, y: Float? = nil) -> Float {
        if let t = City.town { return t.push(p, r, y: y).map { dist(p, $0.0) } ?? 0 }
        var w: Float = 0
        for i in colGrid[City.key(p, City.gs)] ?? [] {
            let c = cols[i]
            if c.kind > 0 {
                w = max(w, r + c.r - dist(c.kind == 1 ? c.a : closestOnSeg(c.a, c.b, p).0, p))
                continue
            }
            let q = polys[c.poly]
            var s = Float.infinity
            for k in 0..<q.count {
                s = min(s, simd_dot(perp(norm(q[(k + 1) % q.count] - q[k])), p - q[k]))
                if s < -r { break }
            }
            if s < -r { continue }
            if s >= 0 {
                w = max(w, s + r)
                continue
            }
            var b = Float.infinity
            for k in 0..<q.count { b = min(b, dist(closestOnSeg(q[k], q[(k + 1) % q.count], p).0, p)) }
            w = max(w, r - b)
        }
        return w
    }
}

extension Vehicle {
    /// the shift that takes a person of radius r at p out of this vehicle
    func out(_ p: V2, _ r: Float) -> V2? {
        let q = p - pos, f = fwd, s = perp(f), o = Chassis.Outline.room(c)
        let x = simd_dot(q, s), y = simd_dot(q, f)
        if abs(x) > o.x + r || abs(y) > o.y + r { return nil }
        return Chassis.Outline.now(c).out(V2(x, y), r).map { s * $0.x + f * $0.y }
    }
    /// height of its roof
    var top: Float { y + spec.H * (kind == .scooter ? 0.8 : 1) }
}

extension Game {
    /// how somebody lies, from the hips to both ends
    static func lying(_ h: Float) -> [V2] {
        let f = headingVec(h)
        return [f * 0.55, f * -0.55, V2(0, 0)]
    }
    @inline(__always) private func cell(_ x: Int, _ y: Int) -> Int { (x & 31) * 32 + (y & 31) }
    func lookRound() {
        around = vehicles
        reach.removeAll(keepingCapacity: true)
        carNext.removeAll(keepingCapacity: true)
        widest = 0
        for i in carHeads.indices { carHeads[i] = -1 }
        for (i, v) in vehicles.enumerated() {
            let p = v.pos, r = v.hl + 0.5, k = cell(Int(floor(p.x / 16)), Int(floor(p.y / 16)))
            widest = max(widest, r)
            reach.append(V3(p.x, p.y, r))
            carNext.append(carHeads[k])
            carHeads[k] = i
        }
    }
    /// Keep the order of vehicles: in a squeeze the first push decides the way out.
    func nearby(_ p: V2, _ r: Float) -> [Int] {
        carOrder.removeAll(keepingCapacity: true)
        let d = r + widest, a = (p - d) / 16, b = (p + d) / 16
        for x in Int(floor(a.x))...Int(floor(b.x)) {
            for y in Int(floor(a.y))...Int(floor(b.y)) {
                var i = carHeads[cell(x, y)]
                while i >= 0 {
                    let q = reach[i]
                    if abs(q.x - p.x) < q.z + r && abs(q.y - p.y) < q.z + r {
                        var j = carOrder.count
                        while j > 0 && carOrder[j - 1] > i { j -= 1 }
                        carOrder.insert(i, at: j)
                    }
                    i = carNext[i]
                }
            }
        }
        return carOrder
    }
    func beside(_ p: V2, _ y: Float, _ r: Float, _ except: Vehicle? = nil) -> [Vehicle] {
        carList.removeAll(keepingCapacity: true)
        for i in nearby(p, r) {
            let v = around[i]
            if v !== except && y < v.top - 0.25 && y > v.y - 2 { carList.append(v) }
        }
        return carList
    }
    /// Moves somebody out of walls and vehicles, one after the other until both agree, and says whether a vehicle was in the way. Where there is no room for both, the wall wins: they stay outside it, and the vehicle is held up and set back.
    func room(
        _ p0: V2, was: V2, _ y: Float, _ r: Float, wall: Float, body: [V2] = [V2(0, 0)], settled: Bool = false, except: Vehicle? = nil
    ) -> (V2, Vehicle?) {
        func once(_ p: V2) -> V2 {
            var p = p
            for b in body { if let q = city.resolve(p + b, wall, y: y) { p = q.0 - b } }
            return p
        }
        let near = beside(p0, y, r + (body.count > 1 ? 0.55 : 0), except)
        if near.isEmpty { return (settled ? p0 : once(p0), nil) }
        func walls(_ p: V2) -> V2 {
            var p = p
            for _ in 0..<5 {
                let q = once(p), d = dist(p, q)
                p = q
                if d < 0.001 { break }
            }
            return p
        }
        /// worst way out of a vehicle
        func out(_ v: Vehicle, _ p: V2) -> V2 {
            var w = V2(0, 0)
            for b in body { if let s = v.out(p + b, r), simd_length_squared(s) > simd_length_squared(w) { w = s } }
            return w
        }
        func deep(_ p: V2) -> Float { near.reduce(0) { max($0, len(out($1, p))) } }
        var p = walls(p0), by: Vehicle? = nil
        let far = 0.16 + dist(p0, was)  // nobody leaps to the other side of a car, or round the corner of a house
        for _ in 0..<8 {
            var any = false
            for v in near {
                let s = out(v, p)
                if len(s) > 0.002 {
                    p += s * 1.001
                    by = v
                    any = true
                }
            }
            if !any { break }
            p = walls(p)
        }
        func clear(_ p: V2) -> Bool { body.allSatisfy { city.tight(p + $0, wall, y: y) < 0.01 } }
        if by == nil && (clear(p) || !clear(was)) { return (p, nil) }
        if dist(p, p0) <= far && deep(p) < 0.004 && clear(p) { return (p, by) }
        // no room: the best place that is outside the walls, and the vehicle has to give way
        var best = was, least = deep(was)
        // On landing a head or a foot can reach further into a parked car than one step.
        if least > far && dist(p, was) > far {
            let q = was + norm(p - was) * far
            if clear(q) && deep(q) < least { return (q, by) }
        }
        for q in [walls(p0), p] where dist(q, was) <= far && clear(q) {
            let d = deep(q)
            if d < least - 0.002 {
                best = q
                least = d
            }
        }
        for v in near where v.awake {
            let s = out(v, best), l = len(s)
            if l < 0.002 { continue }
            let n = s / l, into = simd_dot(v.vel, n)
            if into > 0 { v.vel -= n * into }
            v.yaw *= 0.2
            let at = v.pos
            v.pos -= n * v.old.roomToPush(at, -n, min(l + 0.002, 0.06))
            if v.c.free(city, v.old, at) && dist(v.pos, at) > 0.12 { v.pos = at }
        }
        return (best, by)
    }

    /// a way round vehicles that stand: `d` is where somebody wants to go
    func detour(_ p: V2, _ d: V2, _ y: Float) -> V2 {
        var best: (Float, Vehicle)? = nil
        let ahead: Float = 2.4, wide: Float = 0.42
        for i in nearby(p, 2.9) {
            let v = around[i], q = p - v.pos
            if abs(v.y - y) > 1.5 || len(v.vel) > 1.5 { continue }
            let f = v.fwd, s = perp(f), a = V2(simd_dot(q, s), simd_dot(q, f)), e = V2(simd_dot(d, s), simd_dot(d, f)),
                h = V2(v.hw + wide, v.hl + wide)
            var t0: Float = 0, t1 = ahead
            for i in 0..<2 {
                if abs(e[i]) < 1e-4 {
                    if abs(a[i]) > h[i] { t1 = -1 }
                } else {
                    let u = (-h[i] - a[i]) / e[i], w = (h[i] - a[i]) / e[i]
                    t0 = max(t0, min(u, w))
                    t1 = min(t1, max(u, w))
                }
            }
            if t0 < t1 && t0 < best?.0 ?? 99 { best = (t0, v) }
        }
        guard let v = best?.1 else { return bins.detour(p, d, y) }
        let f = v.fwd, s = perp(f), q = p - v.pos, a = V2(simd_dot(q, s), simd_dot(q, f)),
            goal = a + V2(simd_dot(d, s), simd_dot(d, f)) * (v.hl * 2 + 3), h = V2(v.hw + wide, v.hl + wide) + 0.12
        var to: V2? = nil, least = Float.infinity
        // the corner that makes the shortest way, if one can walk there: along the side they are on, then past the end of it
        for c in [V2(-h.x, -h.y), V2(h.x, -h.y), V2(h.x, h.y), V2(-h.x, h.y)] {
            let L = dist(a, c)
            if L < 0.25 { continue }
            let e = (c - a) / L, m = a + e * L * 0.5
            if abs(m.x) < v.hw + 0.25 && abs(m.y) < v.hl + 0.25 { continue }
            let w = v.pos + s * c.x + f * c.y
            if city.resolve(w, 0.25, y: v.y) != nil { continue }
            let way = L + dist(c, goal)
            if way < least {
                least = way
                to = w
            }
        }
        return to.map { norm($0 - p) } ?? d
    }

    /// somebody flying through the air meets a vehicle: off its side, or down over its roof
    func tumble(_ p: inout V2, _ y: inout Float, _ vel: inout V2, _ vy: inout Float, _ dt: Float) {
        for v in vehicles
        where abs(v.pos.x - p.x) < v.hl + 1 && abs(v.pos.y - p.y) < v.hl + 1 && y < v.top + 0.05 && (City.town == nil || y > v.y - 2) {
            guard let s = v.out(p, 0.38) else { continue }
            let n = norm(s)
            if y > v.top - 0.35 {
                y = max(y, v.top)
                vy = max(vy, 0)
                let on = simd_dot(vel - v.vel, n)
                if on < 3 { vel += n * min(3 - on, 16 * dt) }
            } else {
                p += s
                let into = simd_dot(vel - v.vel, n)
                if into < 0 { vel -= n * into * 1.25 }
            }
        }
    }
}

import simd
import Foundation

/// How somebody sits in or on something, in its own space: metres, x to the left, z ahead.
struct Perch {
    // where the hip joints are; the trunk's lean; for each foot its ankle, how far it turns out and how far its toes point down; bar: the middle of each grip and which way it points
    var hip: V3, floor: Float, back: Float, feet: [(V3, Float, Float)]
    // roof: how high the lining is over a place; sink: how deep the seat gives way; stand: where the left foot goes down at a halt
    var rim: (hub: V3, tilt: Float, r: Float)? = nil, bar: [(V3, V3)]? = nil, belt: V3? = nil, chair: Float = 0, sink: Float = 0,
        roof: ((V3) -> Float)? = nil, stand = V2(0.335, 0.02)
    /// seats of every kind of vehicle that has a cabin. `side` 1 the driver, -1 the seat beside
    static func of(_ k: Kind, _ side: Float = 1) -> Perch? {
        // floor, lean, belt anchor. The two versions of the driver sit at the same wheel
        guard let seat = CarDriver.seats[k] else { return nil }
        let q: (Float, Float, V3)
        switch k {
        case .hatch: q = (0.265, 0.20, V3(0.600, 1.160, -0.575))
        case .van: q = (0.500, 0.12, V3(0.780, 1.800, 0.200))
        case .sport: q = (0.160, 0.34, V3(0.600, 0.930, -0.640))
        case .bus: q = (0.520, 0.08, V3(0.900, 1.700, 4.000))
        default: q = (0.255, k == .police ? 0.22 : 0.24, V3(0.620, 1.130, -0.480))
        }
        let s = V3(side, 1, 1), hip = seat * s + V3(0, 0.085, 0.075), wheel = CarDriver.wheel(CarDriver.place(k)), hub = seat + wheel.0,
            toe = hub.z + 0.36
        var p = Perch(
            hip: hip, floor: q.0, back: q.1,
            feet: side > 0
                ? [(V3(hip.x + 0.150, q.0 + 0.115, toe - 0.02), 0.22, -0.55), (V3(hip.x - 0.085, q.0 + 0.110, toe), 0.10, -0.62)]
                : [(V3(hip.x + 0.120, q.0 + 0.095, toe - 0.05), 0.12, -0.22), (V3(hip.x - 0.110, q.0 + 0.092, toe - 0.12), 0.16, -0.10)],
            belt: q.2 * s)
        p.roof = Headroom.roof(k)
        p.sink = 0.13
        if side > 0 { p.rim = (hub, wheel.1, wheel.2) }
        return p
    }
    /// the scooter: both feet on the board, or one on the ground while it stands
    /// a bicycle whose cranks have turned by `a`; `down` 0 in the saddle, 1 standing over the frame with a foot on the ground. The ball of the foot stays on the pedal, the heel drops at the top of the turn
    static func bicycle(_ a: Float, racer: Bool, down: Float, _ S: Float) -> Perch {
        let B = Cyclists.bottom, seat = Cyclists.saddle + V3(0, 0.085, 0.020)
        func foot(_ x: Float, _ a: Float) -> (V3, Float, Float) {
            let y = sin(-a), up = 0.20 - 0.16 * y + 0.06 * cos(a), pedal = B + V3(x * 0.105, y * 0.168 + 0.012, cos(a) * 0.168)
            return (pedal + V3(0, 0.085 * cos(up) + 0.105 * sin(up), 0.085 * sin(up) - 0.105 * cos(up)) * S, 0.06, up)
        }
        var p = Perch(
            hip: mix3(seat, V3(0.055, 0.905 * S, -0.045), down), floor: 0, back: mix(racer ? -0.74 : -0.36, racer ? -0.45 : -0.12, down),
            feet: [foot(1, a), foot(-1, a + .pi)],
            bar: [Float(1), -1].map { x in
                racer
                    ? (V3(x * 0.200, 0.885, 0.430), simd_normalize(V3(x * 0.72, 0, -0.69)))
                    : (V3(x * 0.268, 0.930, 0.220), simd_normalize(V3(x * 0.80, -0.03, -0.60)))
            })
        p.stand = V2(0.235, -0.01)
        return p
    }
    static let scooter: Perch = Perch.scooter(0)
    static func scooter(_ bars: Float) -> Perch {
        Perch(
            hip: Astride.seat, floor: Astride.board, back: -0.02,
            feet: [(V3(0.105, 0.415, 0.115), 0.16, 0), (V3(-0.105, 0.415, 0.115), 0.16, 0)],
            bar: [Scooter.grip(1, bars), Scooter.grip(-1, bars)])
    }
}

extension Body {
    /// what one person sitting in a vehicle remembers between pictures
    struct Saddle {
        var turn: Float = 0, held: [Float] = [0, 0], from: [Float] = [0, 0], move: [Float] = [1, 1], head = V2(0, 0), lean: Float = 0,
            clock: Float = 0, foot: Float = 0, glance: Float = 5, to = V2(0, 0), fresh = true, brake: Float = 0, tip: Float = 0,
            down: Float = 0, side: Float = 0
    }
    /// how the trunk leans; lying further back the chest comes up again a little, and the neck brings the head level
    private func recline(_ p: Perch, _ q: Saddle, _ crouch: Float, _ b: Float) {
        func tilt(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
        let X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1)
        rig.extra[1] = tilt(-p.back - q.tip + crouch * 0.4, X) * tilt(q.lean, Z)
        rig.extra[spine[0]] = tilt(q.side, Z) * tilt(p.back * 0.10 + crouch - 0.004 * b + q.brake * 0.05, X)
        rig.extra[spine[1]] = tilt(-0.006 * b, X) * tilt(clampf(-q.turn * 0.030, -0.10, 0.10), Y)
        rig.extra[spine[2]] = tilt(p.back * 0.55 + q.tip * 0.45 - crouch * 0.6 - q.brake * 0.03, X) * tilt(-q.lean * 0.8, Z)
    }
    /// sits down as `p` says. `steer` is the angle of the front wheels, to the right positive; `eyes` what to look at, in the vehicle's own space
    func ride(
        _ p: Perch, _ q: inout Saddle, steer: Float, speed: Float, slow: Float = 0, lean: Float = 0, eyes: V3? = nil, task: Int = 0,
        fitting: Bool = false, near: Bool, change: Change? = nil, _ dt: Float
    ) {
        let S = max(node.simdScale.x, 0.1), at = node.simdPosition
        func own(_ v: V3) -> V3 { (v - at) / S }
        func tilt(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
        let X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1), first = q.fresh
        q.fresh = false
        q.clock += dt
        func soft(_ r: Float) -> Float { first ? 1 : 1 - exp(-r * dt) }
        if first && p.bar != nil {
            telephone(false)
            hand.isHidden = false
        }
        q.turn += (steer * 13 - q.turn) * soft(14)
        q.brake += (slow - q.brake) * soft(5)
        // into the bend: the trunk gives way outwards in a car, a rider leans with the machine and keeps the head level
        let bend = clampf(speed * speed * tan(steer) / 26, -1, 1)
        q.lean += ((p.bar == nil ? bend * 0.055 : lean * 0.12) - q.lean) * soft(5)
        let seed = fitting ? 0 : seatSeed
        if let c = seatClip { rig.play(c, fade: 0.3, from: Float(seed * 37 % 100) / 100 * c.length) }
        rig.bent = false
        rig.extra.removeAll(keepingCapacity: true)
        let b = sin(q.clock * 1.5 + Float(seed)), crouch: Float = p.bar == nil ? 0 : 0.10 + 0.10 * smooth(5, 25, speed)
        recline(p, q, crouch, b)
        // the head: ahead, into the turn before the wheels go there, now and then a mirror
        q.glance -= dt
        if q.glance < 0 {
            let k = seatSeed &+ Int(q.clock * 7)
            if q.to != V2(0, 0) {
                q.to = V2(0, 0)
                q.glance = 3 + Float(k % 7)
            } else {
                let m: [V2] =
                    p.rim != nil
                    ? [V2(-0.52, 0.16), V2(0.62, -0.10), V2(-0.75, -0.06), V2(0.30, 0)]
                    : (p.bar != nil ? [V2(0.38, -0.12), V2(-0.38, -0.12)] : [V2(0.75, 0), V2(-0.95, 0.02), V2(0.10, -0.55), V2(-0.55, 0)])
                q.to = m[k % m.count]
                q.glance = p.rim == nil && p.bar == nil ? 1.6 + Float(k % 5) : 0.65
            }
        }
        var go = V2(clampf(p.bar == nil ? -steer * 1.5 : lean * 0.75 - steer * 0.5, -0.95, 0.95), 0.02 - 0.02 * abs(steer))
        if abs(steer) < 0.12 || p.rim == nil && p.bar == nil { go += q.to }
        if task == 1 && p.rim == nil { go = V2(-0.10, -0.62) }
        let eye = p.hip + V3(0, 0.70 * S, -0.10)
        if let e = eyes {
            let d = e - eye
            let a = atan2(d.x, d.z)
            if abs(a) < 1.35 { go = V2(a, clampf(atan2(d.y, simd_length(V2(d.x, d.z))), -0.4, 0.3)) }
        }
        q.head += (go - q.head) * soft(first ? 1 : 6)
        let dir = V3(sin(q.head.x) * cos(q.head.y), sin(q.head.y), cos(q.head.x) * cos(q.head.y))
        if near, let f = face {
            f.update(rig, look: own(eye) + dir * 6, talk: false, listen: false, walking: false, still: 1, dt)
        } else {
            face?.rest(rig)
            rig.look = V4(q.head.x * 0.9, q.head.y, 0.8, 0)
        }
        guard let L = limbs else { return }
        func sit(_ d: Float) {
            rig.pose(d)
            rig.solve()
            rig.slide(own(p.hip) - V3(0, q.down / S, 0) - rig.spot(1))
            // short arms pull the seat forward, long ones push it back
            if let r = p.rim {
                let away = simd_distance(rig.spot(L.arms[0].upper), own(r.hub + V3(r.r, 0, 0))) * S,
                    short = clampf(away - L.reach * S * 0.86, -0.05, 0.16)
                rig.slide(V3(0, 0.12 * max(short, 0), short) / S)
            }
        }
        sit(dt)
        // whoever drives sits straight, whatever the seated idle movement does
        if p.rim != nil || p.bar != nil {
            let h = rig.spot(headBone) - rig.spot(1), off = atan2(h.x, h.y) + q.lean
            q.side = clampf(q.side + (abs(off) > 0.025 ? off : 0) * soft(first ? 1 : 3), -0.40, 0.40)
        }
        // on a bicycle whoever has short arms bends further forward until the palms reach the grips
        if let r = p.bar {
            var far: Float = -1
            for i in 0..<2 { far = max(far, simd_distance(rig.spot(L.arms[i].upper), own(r[i].0)) * S - 0.055 - L.reach * S * 0.96) }
            if far > 0 { q.tip = max(-0.55, q.tip - far * 1.1) } else if far < -0.05 { q.tip = min(0, q.tip + dt * 0.1) }
        }
        // nobody goes through the roof with head, hair or hat: first deeper into the seat, then lying further back
        if let R = p.roof, let c = stand?.out.crown, !c.isEmpty {
            func over() -> Float {
                var m: Float = -1
                for x in c {
                    let w = rig.at(headBone, x) * S + at
                    m = max(m, w.y + 0.020 - R(w))
                }
                return m
            }
            var o = over()
            if first {
                for _ in 0..<14 where o > 0.001 || q.tip > 0 && o < -0.012 {
                    if o > 0, q.down < p.sink { q.down = min(p.sink, q.down + o) } else { q.tip = clampf(q.tip + o * 1.6, 0, 0.50) }
                    recline(p, q, crouch, b)
                    sit(0)
                    o = over()
                }
            } else if o > 0.001 || o < -0.015 && q.tip > 0 {
                q.tip = clampf(q.tip + (o > 0 ? o * 6 : -0.06) * dt * 4, 0, 0.50)
            }
            if o > 0.012 { rig.slide(V3(0, (0.012 - o) / S, 0)) }
        }
        if fitting { return }
        // legs
        let stop = p.bar == nil ? 0 : 1 - smooth(0.6, 2.2, abs(speed))
        q.foot += (stop - q.foot) * soft(6)
        for i in 0..<2 {
            var (a, out, up) = p.feet[i]
            if p.bar != nil && i == 0 && q.foot > 0.01 {
                let u = q.foot * q.foot * (3 - 2 * q.foot)
                a = mix3(a, V3(p.stand.x, 0.095 * S, p.stand.y), u) + V3(0.05, 0.05, 0) * sin(u * .pi)
                out = mix(out, 0.30, u)
            }
            if p.rim != nil && i == 1 {
                a += V3(0.03, 0.01, 0) * q.brake
                up += 0.10 * q.brake
            }
            L.leg(rig, i, own(a), yaw: (i == 0 ? 1 : -1) * out, up: up, knee: (i == 0 ? 1 : -1) * (p.bar == nil ? 0.10 : 0.06))
        }
        // hands
        if let r = p.rim {
            let ax = V3(0, -sin(r.tilt), cos(r.tilt)), up = V3(0, cos(r.tilt), sin(r.tilt))
            for i in 0..<2 {
                let a = L.arms[i], base: Float = i == 0 ? 0.24 : .pi - 0.24, low: Float = i == 0 ? -0.95 : -1.25,
                    high: Float = i == 0 ? 1.25 : 0.95
                if first {
                    q.held[i] = q.turn
                    q.move[i] = 1
                }
                // a hand goes round with the wheel as far as it can, then lets go and takes the wheel further back, one at a time
                var g = q.turn - q.held[i]
                if q.move[i] >= 1 && (g > high || g < low) && q.move[1 - i] > 0.6 {
                    q.from[i] = clampf(g, low - 0.4, high + 0.4)
                    q.move[i] = 0
                    q.held[i] = q.turn + (g > 0 ? 0.75 : -0.75)
                }
                var off: Float = 0
                if q.move[i] < 1 {
                    q.move[i] = min(1, q.move[i] + dt / 0.30)
                    let u = q.move[i], e = u * u * (3 - 2 * u)
                    g = mix(q.from[i], q.turn - q.held[i], e)
                    off = sin(u * .pi)
                }
                g = clampf(g, low - 0.5, high + 0.5)
                let f = base + g, rad = V3(cos(f), 0, 0) + up * sin(f), P = r.hub + rad * (r.r + off * 0.03) - ax * (off * 0.045),
                    n = -simd_normalize(rad + ax * -0.35), along = simd_normalize(ax * 0.86 - rad * 0.10 + up * 0.42),
                    w = along - n * simd_dot(along, n), fd = simd_normalize(w), W = P - fd * (a.wide * 0.80 * S) - n * (0.034 * S)
                L.arm(
                    rig, i, Limbs.Put(p: own(W), q: Limbs.basis(fd, n) * a.ih, e: simd_normalize(V3(a.s * 0.62, -0.78, -0.12)), g: .wheel),
                    1)
                L.close(rig, i, Grip.mix(.wheel, .loose, off), 1)
            }
        } else if let r = p.bar {  // a cyclist or a scooter in traffic
            for i in 0..<2 {
                let a = L.arms[i], (P, ax) = r[i], up = simd_normalize(V3(0, 1, 0) - ax * ax.y),
                    fwd = simd_cross(up, ax) * (simd_cross(up, ax).z > 0 ? 1 : -1), along = simd_normalize(fwd * 0.90 - up * 0.42),
                    n = simd_normalize(-up * 0.90 - fwd * 0.42), W = P - along * (a.wide * 0.80 * S) - n * (0.031 * S)
                L.arm(
                    rig, i, Limbs.Put(p: own(W), q: Limbs.basis(along, n) * a.ih, e: simd_normalize(V3(a.s * 0.80, -0.55, -0.25)), g: .rod),
                    1)
                L.close(rig, i, .rod, 1)
            }
        } else {
            let knee = p.hip.y - 0.02 + 0.075
            for i in 0..<2 {
                let a = L.arms[i], phone = task == 1 && i == 1,
                    P =
                        phone
                        ? V3(p.hip.x - 0.06, knee + 0.16, p.hip.z + 0.26)
                        : (task == 2
                            ? V3(p.hip.x + a.s * 0.035, knee + (i == 0 ? 0.035 : 0.015), p.hip.z + 0.20)
                            : V3(p.hip.x + a.s * 0.125, knee + 0.02, p.hip.z + 0.24))
                let f = simd_normalize(phone ? V3(0.30, 0.55, 0.78) : V3(-a.s * (task == 2 ? 0.85 : 0.28), -0.06, 1)),
                    n = simd_normalize(phone ? V3(0.25, 0.50, -0.8) : V3(0, -1, 0.05))
                L.arm(
                    rig, i,
                    Limbs.Put(
                        p: own(P), q: Limbs.basis(f, n) * a.ih, e: simd_normalize(V3(a.s * 0.8, -0.35, -0.5)), g: phone ? .phone : .rest), 1
                )
                L.close(rig, i, phone ? .phone : .rest, 1)
            }
        }
        if let c = change { rig.change(c, L, simd_quatf(angle: 0, axis: Y), p.bar == nil ? at : node.parent?.simdPosition ?? at, S) }
        if let w = swing {
            w.seat = (p.floor + p.chair - at.y) / S
            w.run(rig, at: nil, scale: 1, dt, far: near ? 5 : 40)
        }
        cling()
        follow()
    }

    /// a belt from the pillar over the shoulder to the buckle, lying on the clothes as this body sits now
    func strap(_ p: Perch, _ o: Outline) -> Geo? {
        let layers = rig.layers
        rig.layers = []
        var fit = Saddle()
        ride(p, &fit, steer: 0, speed: 0, fitting: true, near: false, 0)
        rig.layers = layers
        guard let from = p.belt else { return nil }
        let S = max(node.simdScale.x, 0.1), side: Float = from.x > p.hip.x ? 1 : -1, C = rig.chest
        var line: [(V3, V3)] = []
        let y0 = o.neck - 0.045, y1 = o.hip + 0.015, n = 18
        for i in 0...n {
            let t = Float(i) / Float(n), y = mix(y0, y1, t), x = side * mix(0.105, -0.150, t), q = o.front(x, y, 0.010),
                e = o.front(x + 0.01, y, 0.010), u = simd_normalize(simd_cross(V3(0, 1, 0), e - q)), w = smooth(0.35, 0.95, t),
                a = rig.at(C, q), b = rig.at(1, q), d = simd_normalize(rig.turn(C).act(u.z > 0 ? u : -u))
            line.append((mix3(a, b, w), d))
        }
        let top = (from - node.simdPosition) / S, first = line[0].0, over = first + V3(side * 0.012, 0.035, -0.055)
        line.insert((over, simd_normalize(V3(0, 1, 0.25))), at: 0)
        line.insert((top, simd_normalize(V3(-side * 0.3, 1, 0.2))), at: 0)
        let m = Mesh()
        var rows: [[V3]] = []
        for i in line.indices {
            let a = line[max(i - 1, 0)].0, b = line[min(i + 1, line.count - 1)].0,
                x = simd_normalize(simd_cross(simd_normalize(b - a), line[i].1)) * 0.0235
            rows.append([line[i].0 - x, line[i].0 + x])
        }
        for i in 1..<rows.count {
            let nn = simd_normalize(line[i].1 + line[i - 1].1)
            m.quad(rows[i - 1][0], rows[i - 1][1], rows[i][1], rows[i][0], .seat, V3(0.020, 0.020, 0.021), n: nn)
            m.quad(rows[i - 1][1], rows[i - 1][0], rows[i][0], rows[i][1], .seat, V3(0.010, 0.010, 0.010), n: -nn)
        }
        beltRest = (rig.turn(C), rig.spot(C))
        return m.geo()
    }
    /// things that hang on hand, head and chest go where those are now
    func follow() {
        func rot(_ m: simd_float4x4) -> simd_quatf { simd_normalize(simd_quatf(m)) }
        let h = rig.spot(handBone), t = rig.spot(headBone)
        hand.simdOrientation = rot(rig.globals[foreBone]) * foreRest.inverse
        hand.simdPosition = h
        top.simdOrientation = rot(rig.globals[headBone]) * headRest.inverse
        top.simdPosition = t
        if let b = belt {
            let q = rig.turn(rig.chest) * beltRest.0.inverse
            b.simdOrientation = q
            b.simdPosition = rig.spot(rig.chest) - q.act(beltRest.1)
        }
    }
}

extension Perch {
    /// the same place, seen from a node that stands at `at`
    func from(_ at: V3) -> Perch {
        var p = self
        p.hip -= at
        p.floor -= at.y
        p.feet = feet.map { ($0.0 - at, $0.1, $0.2) }
        p.bar = bar.map { $0.map { ($0.0 - at, $0.1) } }
        p.stand -= V2(at.x, at.z)
        return p
    }
}

/// Everybody who sits in vehicles near the camera. Far away the simple figure made for that stays; close by a real person takes its place.
final class Riders {
    static let near: Float = 17, gone: Float = 21, most = 14
    private final class Rider {
        let body: Body, perch: Perch, name: String, task: Int
        var q = Body.Saddle(), skip: Float = 0
        init(_ b: Body, _ p: Perch, _ n: String, _ t: Int) {
            body = b
            perch = p
            name = n
            task = t
        }
    }
    private var inside: [Int: (v: Vehicle, who: [Rider])] = [:]
    private var spare: [String: [Body]] = [:]
    private var helmets: [String: Persona] = [:]
    /// who may drive: nobody with a coat, a rucksack or a skirt; those would need a wardrobe attendant
    static let drivers: [Persona] = Crowd.everyone.filter { w in
        !w.outfit.contains { [.coat, .skirt, .pack, .tote, .cross, .puffer].contains($0.kind) }
    }
    /// the lower the car, the shorter whoever sits in it, and in the sports car nobody wears anything on the head
    static func drivers(_ k: Kind) -> [Persona] {
        guard let most = [Kind.sport: Float(0.892), .hatch: 0.965, .sedan: 0.985, .taxi: 0.985][k] else { return drivers }
        let l = drivers.filter { w in
            !(k == .sport && w.outfit.contains { $0.hat || $0.kind == .phones }) && (Cast.shared?.outline(w).rise ?? 0.9) * w.tall < most
        }
        return l.isEmpty ? drivers : l
    }
    var count: Int { inside.values.reduce(0) { $0 + $1.who.count } }
    /// everybody who sits at a wheel now, for tests
    func driver(_ v: Vehicle) -> Body? { inside[v.id]?.who.first { $0.perch.rim != nil }?.body }

    private func body(_ w: Persona) -> Body? {
        if let b = spare[w.name]?.popLast() { return b }
        guard let b = Body(w) else { return nil }
        b.node.simdScale = V3(1, 1, 1) * w.tall
        b.node.castsShadow = false
        b.node.shelter = 1
        b.node.lods = zip([Float(4.2), 11], b.node.lods).map { ($0, $1.1) }
        return b
    }
    /// who belongs to a vehicle, the driver first: the same people from far away, close by, and when they stand beside it
    private var crews: [Int: [Persona]] = [:]
    private var alone: Set<Int> = []
    // the driver is on the pavement: an officer, or somebody who delivers
    private func out(_ v: Vehicle) -> Bool { v.away || alone.contains(v.id) }
    func crew(_ v: Vehicle) -> [Persona] {
        if CarDriver.seats[v.kind] == nil { return [] }
        if let c = crews[v.id] { return c }
        let luck = (v.id * 29 + v.trim * 11 + v.color) % 10
        if v.kind == .police {
            crews[v.id] = [Crowd.cop, Crowd.cop]
            return crews[v.id]!
        }
        if v.kind == .bus {
            let w = Crowd.bus[v.trim % 2]
            crews[v.id] = [w]
            return [w]
        }
        let D = Riders.drivers(v.kind), s = v.trim * 7 + v.color * 13 + v.id * 5
        var used = Set(inside.values.flatMap { $0.who.map(\.name) }), c: [Persona] = []
        for seat in 0..<(luck < 4 && v.kind != .bus && v.kind != .taxi ? 2 : 1) {
            let k = s + seat * 17,
                w = (0..<D.count).lazy.map { D[(k + $0 * 5) % D.count] }.first { !used.contains($0.name) } ?? D[k % D.count]
            used.insert(w.name)
            c.append(w)
        }
        crews[v.id] = c
        return c
    }
    /// everybody leaves this vehicle: who that was. Nobody belongs to it afterwards
    func empty(_ v: Vehicle) -> [Persona] {
        let c = out(v) ? Array(crew(v).dropFirst()) : (v.driver == nil ? [] : crew(v))
        crews[v.id] = nil
        alone.remove(v.id)
        if inside[v.id] != nil { leave(v.id) }
        return c
    }
    /// only the driver gets out, whoever sits beside stays (or with `false`: the driver is back)
    func wait(_ v: Vehicle, _ yes: Bool) { if yes { alone.insert(v.id) } else { alone.remove(v.id) } }
    private struct Seat: Hashable { let name: String, kind: Kind, driver: Bool }
    private var belts: [Seat: (Geo, (simd_quatf, V3))] = [:]
    /// for the memory test: so many belts have been made, one for each person, kind of vehicle and seat, and kept
    var straps: Int { belts.count }
    private func board(_ v: Vehicle, _ mine: Bool) {
        guard let p = Perch.of(v.kind) else { return }
        let off = out(v), c = mine ? [] : crew(v)
        var who: [Rider] = []
        func seat(_ w: Persona, _ p: Perch, _ t: Int) {
            guard let b = body(w) else { return }
            b.node.simdPosition = V3(p.hip.x, p.floor, p.hip.z)
            b.node.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0))
            v.shell.addChildNode(b.node)
            b.belt?.removeFromParentNode()
            b.belt = nil
            let r = Rider(b, p, w.name, t)
            b.telephone(t == 1 && p.rim == nil)
            if v.kind != .bus {
                let key = Seat(name: w.name, kind: v.kind, driver: p.rim != nil)
                if belts[key] == nil, let o = Cast.shared?.outline(w), let geo = b.strap(p, o) { belts[key] = (geo, b.beltRest) }
                if let (geo, rest) = belts[key] {
                    let n = Node(geometry: geo)
                    n.castsShadow = false
                    b.beltRest = rest
                    b.node.addChildNode(n)
                    b.belt = n
                }
            }
            b.ride(p, &r.q, steer: v.steer, speed: v.speed, task: t, near: false, 1 / 60)
            who.append(r)
        }
        if !off { seat(mine ? (Look.zelie.persona ?? Riders.drivers[0]) : c[0], p, 0) }
        if c.count > 1, let s = Perch.of(v.kind, -1) { seat(c[1], s, v.kind == .police ? 0 : (v.id * 29 + v.trim * 11 + v.color) % 10 % 3) }
        if !who.isEmpty || off { inside[v.id] = (v, who) }
    }
    private func leave(_ id: Int) {
        guard let q = inside.removeValue(forKey: id) else { return }
        for r in q.who {
            r.body.node.removeFromParentNode()
            r.body.belt?.removeFromParentNode()
            r.body.belt = nil
            r.body.telephone(false)
            if (spare[r.name]?.count ?? 0) < 2 { spare[r.name, default: []].append(r.body) }
        }
    }

    /// once a picture, after the vehicles have moved
    func step(_ g: Game, _ dt: Float) {
        let eye = g.camPos
        func far(_ v: Vehicle) -> Float { simd_distance(eye, v3(v.pos, v.y + 1)) }
        let live = Dictionary(g.vehicles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if crews.count > 300 {
            crews = crews.filter { live[$0.key] != nil }
            alone = alone.filter { live[$0] != nil }
        }
        for (id, q) in inside {
            let v = q.v, mine = v === g.player.vehicle, left = out(v),
                wrong = (q.who.first?.name == "zelie") != mine || (q.who.first?.perch.rim == nil) != left
            if live[id] == nil || v.dead || !v.awake || !(v.driver != nil || mine || left) || wrong || (!mine && far(v) > Riders.gone) {
                leave(id)
                v.body?.isHidden = v.dead || !(v.driver != nil && !v.away || mine)
            }
        }
        // at most one gets in per picture, the nearest first
        let wait =
            Cast.shared == nil
            ? nil
            : g.vehicles.filter { v in
                v.awake && !v.dead && inside[v.id] == nil && CarDriver.seats[v.kind] != nil
                    && (v === g.player.vehicle || ((v.driver != nil || alone.contains(v.id)) && far(v) < Riders.near))
            }.min { $0 === g.player.vehicle || $1 !== g.player.vehicle && far($0) < far($1) }
        if let v = wait, count < Riders.most || v === g.player.vehicle { board(v, v === g.player.vehicle) }
        func gettingIn(_ rate: Float) -> Change? {
            guard var c = g.player.mount else { return nil }
            c.t += dt * rate
            g.player.mount = c.over ? nil : c
            return g.player.mount
        }
        for q in inside.values {
            let v = q.v, d = far(v), close = d < 9
            v.body?.isHidden = true
            var see: V3? = nil
            // somebody crossing in front of a slow car is looked at
            if v !== g.player.vehicle, abs(v.speed) < 5,
                let p = g.peds.first(where: {
                    let r = $0.pos - v.pos, a = simd_dot(r, v.fwd)
                    return a > v.hl && a < v.hl + 6 && abs(simd_dot(r, perp(v.fwd))) < 2.8
                })
            {
                let r = p.pos - v.pos
                see = V3(-simd_dot(r, perp(v.fwd)), 1.35, simd_dot(r, v.fwd))
            }
            for r in q.who {
                let into = v === g.player.vehicle ? gettingIn(abs(v.speed) > 2 ? 2.5 : 1) : nil
                r.body.belt?.isHidden = into != nil
                r.skip += dt
                if !close && into == nil && r.skip < 1 / 31 { continue }
                let t = min(r.skip, 0.1)
                r.skip = 0
                r.body.face?.cue = g.player.going?.v === v || v.driver?.mode == .flee ? .afraid : nil
                r.body.ride(
                    r.perch, &r.q, steer: v.steer, speed: v.speed, slow: v.throttle < -0.1 && v.speed > 0.5 ? 1 : 0, eyes: see,
                    task: r.task, near: close, change: into, t)
                v.rim?.simdOrientation = BusCab.turn(r.q.turn)
            }
        }
        // the player on the scooter
        if let v = g.player.vehicle, v.kind == .scooter, let b = g.player.fig.scan {
            if !scooting {
                scooting = true
                saddle = Body.Saddle()
                b.dress(helmet: true)
                b.node.simdPosition = V3(0, 0, 0)
            }
            g.player.fig.node.simdPosition = V3(0, 0.10, -0.33)
            let into = gettingIn(abs(v.throttle) > 0.1 || len(v.vel) > 1.5 ? 1.5 : 1)
            if !g.saddle(dt, into) {
                b.ride(
                    Perch.scooter(v.shownBars).from(g.player.fig.node.simdPosition), &saddle, steer: v.steer, speed: v.speed,
                    slow: v.throttle < 0 && v.speed > 1 ? 1 : 0, lean: v.lean, near: true, change: into, dt)
            }
            if g.player.mount.map({ $0.u > 0.55 }) ?? true { b.crowning(dt, hurry: len(v.vel) > 1.5) }
        } else if scooting {
            scooting = false
            g.player.fig.scan?.dress(helmet: false)
        }
    }
    private var saddle = Body.Saddle(), scooting = false
}

/// Passengers of the bus, as you see them through its windows: five who sit and four who stand. Hips at the origin, facing +z, the left hand on the +x side; jackets take the tint of their node.
enum Rider {
    enum Hold { case lap, knee, phone, bag, pole, strap, down }
    enum Gear { case none, pack, bag, phones }
    struct Look {
        var stand = false, w: Float = 1
        var skin: V3, hair: V3
        var cut = 0
        var legs: V3, shoe: V3
        var sole = V3(0.03, 0.03, 0.03), collar: V3? = nil, turn = V2(0, 0), coat: Float = 0.10, left = Hold.lap, right = Hold.lap,
            bust: Float = 0, beard: Float = 0, spread: Float = 0.125, gear = Gear.none, stuff = V3(0.02, 0.02, 0.022)
    }
    private static let light = V3(0.50, 0.315, 0.230), tan = V3(0.36, 0.205, 0.130), brown = V3(0.150, 0.075, 0.045),
        rubber = V3(0.42, 0.41, 0.39)
    /// cut of the hair: 0 short, 1 long, 2 bob, 3 tied back, 4 knitted cap, 5 thin and grey
    static let looks: [Look] = [
        Look(
            skin: light, hair: V3(0.030, 0.020, 0.014), legs: V3(0.026, 0.036, 0.062), shoe: V3(0.34, 0.335, 0.32), sole: rubber,
            turn: V2(0.10, 0.10), beard: 0.55),
        Look(
            w: 0.88, skin: light * 1.06, hair: V3(0.080, 0.044, 0.022), cut: 1, legs: V3(0.016, 0.016, 0.018),
            shoe: V3(0.060, 0.030, 0.016), collar: V3(0.30, 0.10, 0.045), turn: V2(-0.06, 0.34), left: .lap, right: .phone, bust: 1,
            spread: 0.080),
        Look(
            w: 1.04, skin: brown, hair: V3(0.010, 0.009, 0.009), legs: V3(0.045, 0.045, 0.048), shoe: V3(0.018, 0.018, 0.019), sole: rubber,
            turn: V2(0.62, 0.02), left: .knee, right: .knee, spread: 0.150, gear: .phones),
        Look(
            w: 0.93, skin: light * V3(1.04, 0.98, 0.95), hair: V3(0.34, 0.33, 0.315), cut: 2, legs: V3(0.105, 0.085, 0.062),
            shoe: V3(0.022, 0.018, 0.016), collar: V3(0.10, 0.16, 0.24), turn: V2(-0.20, 0.06), left: .bag, right: .bag, bust: 0.7,
            spread: 0.085, gear: .bag, stuff: V3(0.105, 0.035, 0.018)),
        Look(
            w: 0.95, skin: tan, hair: V3(0.014, 0.011, 0.010), cut: 4, legs: V3(0.075, 0.090, 0.110), shoe: V3(0.30, 0.055, 0.040),
            sole: rubber, turn: V2(-0.48, 0.12), left: .knee, right: .lap, spread: 0.120, stuff: V3(0.115, 0.095, 0.030)),
        Look(
            stand: true, skin: tan, hair: V3(0.012, 0.010, 0.010), legs: V3(0.016, 0.018, 0.024), shoe: V3(0.024, 0.016, 0.012),
            turn: V2(0.30, 0.05), left: .down, right: .pole, beard: 0.75, gear: .pack, stuff: V3(0.020, 0.028, 0.040)),
        Look(
            stand: true, w: 0.88, skin: light, hair: V3(0.030, 0.017, 0.010), cut: 3, legs: V3(0.032, 0.044, 0.075),
            shoe: V3(0.36, 0.355, 0.34), sole: rubber, turn: V2(0.05, 0.38), coat: 0.13, left: .phone, right: .strap, bust: 1),
        Look(
            stand: true, w: 0.90, skin: light * 1.04, hair: V3(0.160, 0.085, 0.034), cut: 1, legs: V3(0.018, 0.018, 0.020),
            shoe: V3(0.018, 0.016, 0.015), collar: V3(0.26, 0.24, 0.20), turn: V2(-0.38, 0.02), coat: 0.44, left: .pole, right: .down,
            bust: 0.9),
        Look(
            stand: true, w: 1.03, skin: light * V3(1.02, 0.94, 0.90), hair: V3(0.22, 0.215, 0.205), cut: 5, legs: V3(0.052, 0.050, 0.046),
            shoe: V3(0.030, 0.018, 0.012), collar: V3(0.30, 0.31, 0.33), turn: V2(-0.12, 0.03), coat: 0.17, left: .down, right: .pole)
    ]
    static let cloth: [V3] = [
        V3(0.014, 0.014, 0.016), V3(0.018, 0.026, 0.050), V3(0.060, 0.062, 0.066), V3(0.088, 0.050, 0.024), V3(0.055, 0.062, 0.034),
        V3(0.115, 0.018, 0.022), V3(0.190, 0.215, 0.260), V3(0.030, 0.070, 0.120), V3(0.020, 0.021, 0.023), V3(0.150, 0.155, 0.160),
        V3(0.040, 0.085, 0.075), V3(0.260, 0.170, 0.030)
    ]

    /// where the hand of a standing figure closes: x and z from its hips; the height over the floor is 1.175 at a pole and 1.435 in a strap
    static let drop: Float = 0.905, atPole = V3(0.150, 0.270, 0.330), atStrap = V3(0.120, 0.530, 0.170)

    static func build(_ n: Int, _ lod: Int) -> Mesh {
        let L = looks[n], m = Mesh(), q = min(lod, 2), g = [16, 9, 5][q], sit = !L.stand, one = CarParts.one, w = L.w,
            back: Float = sit ? -0.115 : -0.015
        func pick(_ a: Int, _ b: Int, _ c: Int) -> Int { [a, b, c][q] }
        /// the line through the body, which leans on the seat
        func lean(_ y: Float) -> Float { back * clampf(y / 0.455, -0.2, 1.25) }
        func tube(_ p: [V3], _ mt: M, _ c: V3, _ seg: Int, e: Float = 2, side: V3? = nil, _ r: (Float) -> V2) {
            let i0 = m.v.count, k = r(0.5)
            m.bar(p, mt, c, e: e, seg: seg, side: side, r)
            for i in i0..<m.v.count { m.v[i].u *= 5 * 2 * .pi * (k.x + k.y) / 2 }
        }
        /// a limb of two straight parts and a rounded joint
        func limb(_ a: V3, _ j: V3, _ b: V3, _ r: Float) -> [V3] {
            let u = simd_normalize(a - j), v = simd_normalize(b - j), s = j + u * r, e = j + v * r, k = pick(5, 3, 1)
            var o: [V3] = []
            for i in 0..<pick(7, 3, 1) { o.append(mix3(a, s, Float(i) / Float(pick(7, 3, 1)))) }
            for i in 0...k {
                let t = Float(i) / Float(k)
                o.append(mix3(mix3(s, j, t), mix3(j, e, t), t))
            }
            for i in 1...pick(7, 3, 1) { o.append(mix3(e, b, Float(i) / Float(pick(7, 3, 1)))) }
            return o
        }

        // ---- jacket: chest, belly and shoulders in one, closed at the hem
        func trunk(_ p: V3) -> Float {
            let x = abs(p.x), y = p.y, z = p.z - lean(y) - 0.030
            let a = Solid.egg(V3(x, y - 0.30, z), V3(0.172 * w, 0.225, 0.112), 2.5),
                b = Solid.rod(V3(x, y, p.z), V3(0, 0.443, back), V3(0.150 * w, 0.425, back + 0.005), 0.062),
                c = Solid.egg(V3(x, y - 0.075, z), V3(0.166 * w, 0.120, 0.120), 2.4)
            var d = CarForm.smin(CarForm.smin(a, b, 0.07), c, 0.09)
            if L.bust > 0 {
                d = CarForm.smin(d, Solid.egg(V3(x - 0.066, y - 0.275, z - 0.080), V3(0.060, 0.064, 0.030 + 0.018 * L.bust), 2), 0.05)
            }
            // creases, more of them towards the waist
            d += 0.0032 * sin(y * 47 + p.x * 21 + z * 13) * smooth(0.36, 0.20, y) + 0.0022 * sin(y * 83 - p.x * 34) * smooth(0.30, 0.12, y)
            if sit { return CarForm.smax(d, 0.016 + 0.62 * max(p.z - 0.02, 0) - y, 0.012) }
            let k = 1 + 0.42 * max(-y - 0.05, 0), r = V2(x / (0.182 * w * k), (p.z - 0.008) / (0.132 * k)),
                s = max((len(r) - 1) * 0.135, y - 0.17) + 0.0045 * sin(atan2(p.x, p.z) * 9) * smooth(-0.10, -0.40, y)
            return CarForm.smax(CarForm.smin(d, s, 0.06), -L.coat - y, 0.010)
        }
        m.tint = 1
        let low = sit ? V3(0, 0.10, 0.015) : V3(0, 0.12 - L.coat, 0.008)
        m.lay(
            Solid.pod(low, V3(0, 0.40, back * 0.8), [(11, 12, 44), (5, 6, 20), (2, 2, 9)][q], reach: 0.36, trunk), .canvas, one, uv: 2,
            sides: [1]
        ) { p, n in (one * (1 - 0.35 * smooth(0.02, -0.02, p.y - 0.42) * smooth(0.11, 0.15, abs(p.x)) * (n.y < 0 ? 1 : 0)), 1) }
        func front(_ x: Float, _ y: Float) -> V3 {
            var a: Float = 0, b: Float = 0.34
            for _ in 0..<16 {
                let k = (a + b) / 2
                if trunk(V3(x, y, k)) < 0 { a = k } else { b = k }
            }
            return V3(x, y, a)
        }
        // front edge of the jacket, and what shows at the neck
        if q < 2 {
            let hem = sit ? Float(0.105) : -L.coat + 0.012
            tube(
                (0...pick(16, 6, 1)).map { front(0.004, mix(0.455, hem, Float($0) / Float(pick(16, 6, 1)))) + V3(0, 0, 0.0005) }, .canvas,
                one * 0.55, pick(6, 4, 3), e: 4, side: V3(1, 0, 0)
            ) { _ in V2(0.0065, 0.0028) }
        }
        m.tint = L.collar == nil ? 1 : 0
        let cr: Float = L.collar == nil ? 0.0135 : 0.024, cn = pick(22, 12, 7)
        m.bar(
            (0...cn).map {
                let a = Float($0) / Float(cn) * 2 * .pi
                return V3(sin(a) * (0.060 * w + cr * 0.4), 0.503 - 0.020 * cos(a) + cr * 0.5, back + 0.014 + cos(a) * (0.057 + cr * 0.4))
            }, .canvas, L.collar ?? one * 0.85, e: 2.2, seg: pick(9, 6, 4), side: V3(0, 1, 0)
        ) { _ in V2(cr * 1.35, cr) }
        m.tint = 0

        // ---- legs and shoes. The hips carry the trousers, so that nothing shows under the hem
        m.pill(
            V3(0, sit ? 0.062 : -0.035, sit ? 0.025 : 0.004), sit ? V3(0.168 * w, 0.098, 0.130) : V3(0.160 * w, 0.115, 0.112), .canvas,
            L.legs, n: 2.5, seg: g)
        for s in [Float(1), -1] {
            let sp = L.spread, h: V3, k: V3, a: V3, yaw: Float, y0: Float = sit ? -0.475 : -Rider.drop
            if sit {
                h = V3(s * 0.088, 0.062, 0.030)
                k = V3(s * sp, 0.072, 0.445 - (s > 0 ? 0 : 0.012))
                a = V3(s * (sp + 0.006), y0 + 0.070, 0.425 + (s > 0 ? 0.030 : -0.055))
                yaw = s * 0.14
            } else {
                h = V3(s * 0.084, -0.02, 0.004)
                k = V3(s * 0.096, -0.440, s > 0 ? 0.020 : 0.055)
                a = V3(s * 0.108, y0 + 0.070, s > 0 ? -0.030 : 0.035)
                yaw = s * 0.20
            }
            tube(limb(h, k, a, sit ? 0.085 : 0.12), .canvas, L.legs, g) { t in
                let r = mix(0.087, 0.066, smooth(0, 0.52, t)) - 0.014 * smooth(0.5, 0.95, t),
                    c = 1 + (q == 0 ? 0.030 : 0) * sin(t * 74 + s) * (smooth(0.36, 0.48, t) * smooth(0.62, 0.52, t) + smooth(0.86, 0.96, t))
                return V2(r * c, r * c * (sit && t < 0.4 ? 0.92 : 1))
            }
            // shoe: sole, upper, and the sock between it and the hem
            let f = V3(sin(yaw), 0, cos(yaw)), o = V3(a.x, y0, a.z), x = V3(f.z, 0, -f.x), ns = pick(9, 5, 2)
            func foot(_ t: Float) -> Float { mix(0.031, 0.046, smooth(0, 0.62, t)) * (1 - 0.30 * smooth(0.80, 1, t)) }
            func high(_ t: Float) -> Float { mix(0.046, 0.026, smooth(0.25, 0.85, t)) }
            m.bar(
                (0...ns).map {
                    let t = Float($0) / Float(ns)
                    return o + f * mix(-0.060, 0.182, t) + V3(0, 0.013 + high(t), 0)
                }, .trim, L.shoe, e: 2.7, seg: pick(12, 8, 5), side: x
            ) { t in V2(foot(t), high(t)) }
            if q < 2 {
                m.bar(
                    (0...ns).map { o + f * mix(-0.064, 0.188, Float($0) / Float(ns)) + V3(0, 0.0105, 0) }, .flat, L.sole, e: 6,
                    seg: pick(12, 8, 5), side: x
                ) { t in V2(foot(t) + 0.0035, 0.0105) }
                m.bar(
                    [o + V3(0, 0.055, 0), a + V3(0, 0.030, 0)], .canvas, L.sole == rubber ? V3(0.30, 0.30, 0.29) : V3(0.012, 0.012, 0.013),
                    e: 2, seg: pick(10, 6, 4)
                ) { _ in V2(0.036, 0.040) }
                if q == 0 && L.sole == rubber {
                    for i in 0..<4 {
                        let t: Float = 0.42 + Float(i) * 0.075, c = o + f * mix(-0.060, 0.182, t) + V3(0, 0.013 + 2 * high(t) + 0.0005, 0)
                        m.bar([c - x * 0.020, c + x * 0.020], .flat, L.shoe * 0.55, e: 3, seg: 5, side: f) { _ in V2(0.0032, 0.0020) }
                    }
                }
            }
        }

        // ---- arms and hands
        func hand(_ W: V3, _ D: V3, _ N: V3, _ T: V3, curl: Float) {
            if q == 2 {
                m.pill(W + D * 0.075, simd_abs(D) * 0.080 + simd_abs(T) * 0.040 + simd_abs(N) * 0.018, .flat, L.skin, n: 2.3, seg: 5)
                return
            }
            let K = W + D * 0.088
            m.bar([W - D * 0.004, W + D * 0.030, W + D * 0.066, K], .flat, L.skin, e: 2.8, seg: pick(12, 7, 4), side: T) { t in
                V2(mix(0.027, 0.0405, smooth(0, 0.55, t)), mix(0.0185, 0.0135, t))
            }
            let one = q == 1
            for j in 0..<(one ? 1 : 4) {
                let b = K + T * (one ? 0 : 0.0305 - Float(j) * 0.0203), l: Float = one ? 1 : [0.94, 1.04, 1, 0.80][j]
                func d(_ a: Float) -> V3 { D * cos(a) - N * sin(a) }
                let p1 = b + d(curl * 0.5) * 0.036 * l, p2 = p1 + d(curl * 1.25) * 0.026 * l, p3 = p2 + d(curl * 1.9) * 0.018 * l
                m.bar([b - D * 0.008, b, p1, p2, p3], .flat, L.skin, e: 2, seg: pick(7, 7, 4), side: T) { t in
                    one ? V2(0.0385 - 0.006 * t, 0.0088) : V2(0.0098 - 0.0022 * t, 0.0094 - 0.0022 * t)
                }
            }
            let u = simd_normalize(D * 0.80 + T * 0.60 - N * 0.25), v = simd_normalize(D + T * 0.12 - N * 0.30),
                c = W + D * 0.018 + T * 0.022
            m.bar([c, c + u * 0.034, c + u * 0.034 + v * 0.030, c + u * 0.034 + v * 0.050], .flat, L.skin, e: 2, seg: pick(8, 5, 3)) { t in
                let r = 0.0142 - 0.0042 * t
                return V2(r, r)
            }
        }
        /// a fist round a bar. G: middle of the bar, A: along it, D: from the wrist to it, N: the back of the hand
        func fist(_ G: V3, _ A: V3, _ D: V3, _ N: V3) {
            if q == 2 {
                m.pill(G - D * 0.02, V3(0.040, 0.045, 0.042), .flat, L.skin, n: 2.4, seg: 5)
                return
            }
            func at(_ b: Float, _ deg: Float, _ r: Float) -> V3 {
                let a = deg * .pi / 180
                return G + A * b + (N * cos(a) + D * sin(a)) * r
            }
            let W = G - D * 0.082 + N * 0.006
            m.bar(
                [W - D * 0.004, W + D * 0.030 + N * 0.004, G - D * 0.024 + N * 0.017, G + N * 0.0265], .flat, L.skin, e: 2.8,
                seg: pick(12, 7, 4), side: A
            ) { t in V2(mix(0.027, 0.041, smooth(0, 0.6, t)), mix(0.0185, 0.0110, t)) }
            let one = q == 1
            for j in 0..<(one ? 1 : 4) {
                let b: Float = one ? 0 : 0.0310 - Float(j) * 0.0207
                m.bar([Float(-8), 38, 82, 128, 172, 208].map { at(b, $0, 0.0275) }, .flat, L.skin, e: 2, seg: pick(7, 6, 4), side: A) { t in
                    one ? V2(0.0395, 0.0090) : V2(0.0102 - 0.0018 * t, 0.0096 - 0.0018 * t)
                }
            }
            m.bar(
                [W + D * 0.030 + A * 0.026, at(0.040, 236, 0.034), at(0.036, 196, 0.031), at(0.034, 158, 0.030)], .flat, L.skin, e: 2,
                seg: pick(8, 5, 3)
            ) { t in
                let r = 0.0145 - 0.0040 * t
                return V2(r, r)
            }
        }
        for s in [Float(1), -1] {
            let hold = s > 0 ? L.left : L.right, S = V3(s * 0.170 * w, 0.424, back + 0.008)
            var W = V3.zero, D = V3.zero, hint = V3(s * 0.55, -1, -0.45)
            func way(_ x: Float, _ y: Float, _ z: Float) -> V3 { simd_normalize(V3(x * s, y, z)) }
            switch hold {
            case .lap:
                W = V3(s * 0.088, 0.182, 0.200)
                D = way(-0.62, -0.10, 0.78)
                hint = V3(s * 0.12, -1, -0.45)
                hand(
                    W, D, simd_normalize(V3(0, 1, 0.12) - D * simd_dot(D, V3(0, 1, 0.12))), simd_normalize(simd_cross(D, V3(0, 1, 0))) * s,
                    curl: 0.42)
            case .knee:
                W = V3(s * (L.spread + 0.012), 0.186, 0.268)
                D = way(-0.10, -0.16, 0.98)
                hint = V3(s * 0.05, -1, -0.45)
                hand(W, D, simd_normalize(V3(0, 1, 0) - D * D.y), simd_normalize(simd_cross(D, V3(0, 1, 0))) * s, curl: 0.50)
            case .bag:
                W = V3(s * 0.105, 0.318, 0.190)
                D = way(-0.55, -0.12, 0.82)
                hint = V3(s * 0.15, -1, -0.35)
                hand(W, D, simd_normalize(V3(0, 1, 0) - D * D.y), simd_normalize(simd_cross(D, V3(0, 1, 0))) * s, curl: 0.62)
            case .down:
                W = V3(s * 0.248 * w, -0.088, 0.028)
                D = way(0.02, -0.985, 0.17)
                hint = V3(s * 0.25, 0, -1)
                hand(W, D, simd_normalize(V3(s, 0, 0) - D * (D.x * s)), simd_normalize(simd_cross(D, V3(s, 0, 0))) * s, curl: 0.55)
            case .phone:
                let h: Float = sit ? 0.262 : 0.290
                W = V3(s * 0.062, h, back + 0.355)
                D = way(-0.12, 0.800, 0.588)
                hint = V3(s * (sit ? 0.15 : 0.75), -1, 0.10)
                let N = simd_normalize(V3(0, -0.592, 0.806)), T = simd_normalize(simd_cross(D, N)) * s
                hand(W, D, N, T, curl: 0.72)
                if q < 2 {
                    let c = W + D * 0.112 - N * 0.021, X = simd_cross(D, -N)
                    let b = Mesh()
                    b.slab(.zero, 0.0365, 0.076, 0.008, 0.009, .lens, V3(0.012, 0.014, 0.020), seg: 3)
                    m.append(b, simd_float4x4(columns: (V4(X, 0), V4(D, 0), V4(-N, 0), V4(c, 1))))
                }
            case .pole:
                let G = V3(s * atPole.x, atPole.y, atPole.z)
                D = way(-0.05, 0.10, 0.99)
                let A = simd_normalize(V3(0, 1, 0) - D * D.y)
                fist(G, A, D, V3(s, 0, 0))
                W = G - D * 0.082 + V3(s * 0.006, 0, 0)
                hint = V3(s * 0.65, -1, -0.1)
            case .strap:
                let G = V3(s * atStrap.x, atStrap.y, atStrap.z)
                D = way(-0.04, 0.88, 0.47)
                let A = V3(1, 0, 0), N = simd_normalize(simd_cross(D, A))
                fist(G, A, D, N)
                W = G - D * 0.082 + N * 0.006
                hint = V3(s * 0.9, -0.5, 0.25)
            }
            // the elbow goes where the length of both parts allows
            let a: Float = 0.285, b: Float = 0.255, v = W - S, l = min(simd_length(v), a + b - 0.004), u = simd_normalize(v),
                k = (a * a - b * b + l * l) / (2 * l), e = simd_normalize(hint - u * simd_dot(hint, u)),
                E = S + u * k + e * max(a * a - k * k, 0).squareRoot(), cuff = W - simd_normalize(W - E) * 0.016
            m.tint = 1
            tube(limb(S - V3(s * 0.030, -0.004, 0), E, cuff, 0.060), .canvas, one, pick(14, 8, 5)) { t in
                let r = mix(0.058, 0.0465, smooth(0, 0.52, t)) - 0.0105 * smooth(0.5, 0.96, t),
                    c = 1 + (q == 0 ? 0.040 : 0) * sin(t * 66 + s * 2) * smooth(0.28, 0.46, t) * smooth(0.80, 0.56, t)
                return V2(r * c, r * c)
            }
            m.tint = 0
            if q < 2 {
                let d = simd_normalize(W - E)
                m.bar([W - d * 0.040, W + d * 0.006], .flat, L.skin, e: 2, seg: pick(12, 7, 4)) { _ in V2(0.0265, 0.0225) }
            }
        }

        // ---- head, turned on the neck
        let c = V3(0, 0.672, back + 0.053), H = Mesh(), skin = L.skin
        func skull(_ p: V3) -> Float {
            let k = V3(abs(p.x), p.y, p.z), jaw: Float = 1 - (L.bust > 0 ? 0.30 : 0.24) * smooth(0, -0.10, k.y)
            let s = Solid.egg(V3(k.x / jaw, k.y, k.z - 0.010 * smooth(0, -0.1, k.y)), V3(0.0755, 0.112, 0.094), 2.15),
                nose = Solid.rod(k, V3(0, 0.014, 0.085), V3(0, -0.022, 0.1045), 0.0088),
                neck = Solid.rod(k, V3(0, -0.06, -0.020), V3(0, -0.20, -0.040), 0.050 * w + 0.002)
            var d = CarForm.smin(CarForm.smin(s, nose, 0.016), neck, 0.032)
            if q < 2 {
                d = CarForm.smin(d, Solid.egg(k - V3(0.0775, -0.004, -0.008), V3(0.009, 0.030, 0.017), 2), 0.006)
                d +=
                    0.0070 * exp(-(pow((k.x - 0.031) / 0.017, 2) + pow((k.y - 0.015) / 0.011, 2))) * smooth(0, 0.05, k.z) - 0.0030
                    * exp(-(pow(k.x / 0.021, 2) + pow((k.y + 0.052) / 0.011, 2))) * smooth(0, 0.05, k.z)
                d -= 0.0035 * exp(-(pow((k.x - 0.040) / 0.016, 2) + pow((k.y + 0.016) / 0.016, 2))) * smooth(0, 0.05, k.z)
            }
            return d
        }
        H.lay(
            Solid.pod(V3(0, -0.13, -0.020), V3(0, 0.012, 0), [(14, 9, 48), (7, 5, 24), (2, 2, 9)][q], reach: 0.17, skull), .flat, skin,
            sides: [1]
        ) { p, n in
            let x = abs(p.x)
            var k = skin
            if p.z > 0.02 {
                let warm =
                    exp(-(pow((x - 0.042) / 0.018, 2) + pow((p.y + 0.018) / 0.018, 2))) + 0.8
                    * exp(-(pow(x / 0.012, 2) + pow((p.y + 0.020) / 0.012, 2)))
                k *= mix3(V3(1, 1, 1), V3(1.08, 0.84, 0.80), min(warm, 1))
            }
            if L.beard > 0 {
                let b =
                    smooth(-0.022, -0.042, p.y - 0.35 * max(x - 0.045, 0)) * smooth(-0.030, 0.012, p.z) * smooth(-0.125, -0.108, p.y)
                    * (1 - smooth(0.018, 0.010, x) * smooth(0.010, 0.006, abs(p.y + 0.053)))
                k = mix3(k, L.hair * 1.4, b * L.beard)
            }
            return (k, p.y < -0.105 ? 0.62 : 1)
        }
        if q < 2 {
            func face(_ x: Float, _ y: Float) -> V3 {
                var a: Float = 0, b: Float = 0.16
                for _ in 0..<14 {
                    let k = (a + b) / 2
                    if skull(V3(x, y, k)) < 0 { a = k } else { b = k }
                }
                return V3(x, y, a)
            }
            let f = q == 0
            for s in [Float(1), -1] {
                let e = face(s * 0.0310, 0.0150)
                H.pill(e - V3(0, 0, 0.0012), V3(0.0128, 0.0058, 0.0046), .flat, V3(0.46, 0.44, 0.42), n: 2.2, seg: f ? 12 : 6)
                H.pill(e + V3(0, 0.0004, 0.0021), V3(0.0056, 0.0054, 0.0022), .lens, V3(0.014, 0.009, 0.007), n: 2, seg: f ? 10 : 5)
                H.bar(
                    (0...4).map {
                        let t = Float($0) / 4, x = mix(0.0165, 0.0465, t)
                        return face(s * x, 0.0195 + 0.0030 * sin(t * .pi)) + V3(0, 0, 0.0008)
                    }, .flat, simd_min(skin * 0.30, L.hair * 1.5 + 0.004), e: 2, seg: f ? 6 : 4
                ) { _ in V2(0.0014, 0.0014) }
                H.bar(
                    (0...4).map {
                        let t = Float($0) / 4, x = mix(0.0150, 0.0510, t)
                        return face(s * x, 0.0352 + 0.0034 * sin(t * 2.7) - 0.0036 * t) + V3(0, 0, 0.0002)
                    }, .flat, mix3(L.hair, skin, 0.18), e: 2, seg: f ? 6 : 4, side: V3(0, 1, 0)
                ) { t in V2(0.0034 - 0.0014 * t, 0.0016) }
            }
            H.bar(
                (0...6).map {
                    let x = mix(-0.0235, 0.0235, Float($0) / 6)
                    return face(x, -0.0520 + 0.0016 * cos(x * 130)) + V3(0, 0, -0.0014)
                }, .flat, skin * V3(0.88, 0.64, 0.62), e: 2, seg: f ? 8 : 4, side: V3(0, 1, 0)
            ) { t in V2(0.0054 * (0.35 + 0.65 * sin(t * .pi)), 0.0030) }
            H.bar(
                (0...6).map {
                    let x = mix(-0.0225, 0.0225, Float($0) / 6)
                    return face(x, -0.0515) + V3(0, 0, 0.0014)
                }, .flat, skin * V3(0.32, 0.18, 0.17), e: 2, seg: 4
            ) { _ in V2(0.0008, 0.0012) }
        }
        // hair is a shell of its own, so the hairline is a clean edge
        let grey = L.cut == 5, thin = grey ? V3(0.0795, 0.1080, 0.0975) : V3(0.0850, 0.1090, 0.1030), up: Float = grey ? 0.0150 : 0.0260
        func cap(_ k: V3) -> Float {
            let edge: Float = k.z > 0.012 ? mix(-0.012, 0.030, smooth(0.012, 0.050, k.z)) : mix(-0.012, -0.082, smooth(0.012, -0.050, k.z))
            return CarForm.smax(
                Solid.egg(k - V3(0, up, -0.0160), thin, 2.1) + 0.0016 * sin(atan2(k.x, k.z + 0.02) * 34 + k.y * 40), edge - k.y, 0.006)
        }
        func hair(_ p: V3) -> Float {
            let k = p
            switch L.cut {
            case 1:
                let part = CarForm.smin(
                    cap(k), Solid.egg(k - V3(0, -0.105, -0.052), V3(0.094 - 0.012 * smooth(-0.16, -0.24, k.y), 0.175, 0.060), 2.4), 0.03)
                return part + 0.0026 * sin(k.x * 210 + k.y * 14)
            case 2:
                return CarForm.smax(
                    Solid.egg(k - V3(0, -0.006, -0.0230), V3(0.0990, 0.1390, 0.1010), 2.5), -0.098 + 0.10 * k.z - k.y, 0.010) + 0.0020
                    * sin(atan2(k.x, k.z + 0.02) * 30)
            case 3: return CarForm.smin(cap(k), Solid.egg(k - V3(0, 0.030, -0.128), V3(0.038, 0.036, 0.034), 2), 0.012)
            default: return cap(k)
            }
        }
        if L.cut == 4 {
            H.lay(
                Solid.pod(V3(0, 0.050, -0.012), V3(0, 0.060, -0.012), [(9, 1, 34), (5, 1, 16), (2, 1, 8)][q], reach: 0.16) { k in
                    CarForm.smax(
                        Solid.egg(k - V3(0, 0.034, -0.0130), V3(0.0895, 0.1120, 0.1070), 2.2) + 0.0012 * sin(atan2(k.x, k.z) * 46),
                        0.030 - k.y, 0.006)
                }, .knit, L.stuff, uv: 1, sides: [1])
            let nb = pick(26, 14, 8)
            H.bar(
                (0...nb).map {
                    let a = Float($0) / Float(nb) * 2 * .pi
                    return V3(sin(a) * 0.0885, 0.044 + 0.006 * cos(a), -0.013 + cos(a) * 0.1060)
                }, .knit, L.stuff * 0.85, e: 3, seg: pick(8, 5, 4), side: V3(0, 1, 0)
            ) { _ in V2(0.0190, 0.0050) }
            H.lay(
                Solid.pod(V3(0, -0.012, -0.03), V3(0, 0.012, -0.03), [(6, 1, 30), (4, 1, 14), (2, 1, 8)][q], reach: 0.14) { k in
                    CarForm.smax(cap(k), k.y - 0.045, 0.004)
                }, .flat, L.hair, sides: [1])
        } else {
            let a = L.cut == 1 ? V3(0, -0.170, -0.050) : V3(0, L.cut == 2 ? -0.030 : 0.020, -0.018),
                b = V3(0, L.cut == 1 ? 0.045 : 0.040, -0.016)
            H.lay(
                Solid.pod(
                    a, b, L.cut == 1 ? [(9, 12, 42), (5, 6, 20), (2, 2, 8)][q] : [(12, 3, 42), (6, 2, 20), (2, 1, 9)][q],
                    reach: 0.19, hair),
                .flat, L.hair, sides: [1]
            ) { p, n in
                let t = 0.88 + 0.22 * sin(atan2(p.x, p.z + 0.02) * 61 + p.y * 24) + 0.35 * smooth(0.3, 0.95, n.y)
                return (L.hair * t, 1)
            }
        }
        if L.gear == .phones && q < 2 {
            H.bar(
                (0...pick(18, 8, 4)).map {
                    let a = mix(-0.10, .pi + 0.10, Float($0) / Float(pick(18, 8, 4)))
                    return V3(cos(a) * 0.0935, 0.010 + sin(a) * 0.1330, -0.010)
                }, .trim, L.stuff, e: 4, seg: pick(8, 5, 4), side: V3(0, 0, 1)
            ) { _ in V2(0.0125, 0.0042) }
            for s in [Float(1), -1] {
                H.pill(V3(s * 0.0920, -0.004, -0.008), V3(0.0160, 0.0370, 0.0310), .trim, L.stuff, n: 3, seg: pick(14, 7, 4))
            }
        }
        // the neck stays, the head turns: more the higher it is
        for i in H.v.indices {
            var v = H.v[i]
            let k = smooth(-0.165, -0.085, v.py),
                r = simd_quatf(angle: L.turn.x * k, axis: V3(0, 1, 0)) * simd_quatf(angle: L.turn.y * k, axis: V3(1, 0, 0)),
                o = V3(0, -0.075, -0.020), p = c + o + r.act(V3(v.px, v.py, v.pz) - o), nn = r.act(V3(v.nx, v.ny, v.nz))
            (v.px, v.py, v.pz) = (p.x, p.y, p.z)
            (v.nx, v.ny, v.nz) = (nn.x, nn.y, nn.z)
            H.v[i] = v
        }
        m.append(H)

        // ---- what they carry
        if L.gear == .bag {
            let z: Float = 0.225
            m.pill(V3(0, 0.226, z), V3(0.150, 0.086, 0.062), .leather, L.stuff, n: 4.5, seg: g)
            if q < 2 {
                m.bar(
                    (0...pick(12, 6, 3)).map {
                        let a = Float($0) / Float(pick(12, 6, 3)) * .pi
                        return V3(cos(a) * 0.075, 0.300 + sin(a) * 0.075, z + 0.035)
                    }, .leather, L.stuff * 0.7, e: 3, seg: pick(8, 5, 4), side: V3(0, 0, 1)
                ) { _ in V2(0.0080, 0.0045) }
                m.pill(V3(0, 0.268, z + 0.060), V3(0.020, 0.010, 0.006), .chrome, V3(0.55, 0.45, 0.22), n: 4, seg: 8)
            }
        }
        if L.gear == .pack {
            let z = back - 0.155
            m.pill(V3(0, 0.265, z), V3(0.142, 0.205, 0.070), .canvas, L.stuff, n: 4.2, seg: g + 6)
            m.pill(V3(0, 0.180, z - 0.058), V3(0.112, 0.092, 0.030), .canvas, L.stuff * 1.25, n: 4.5, seg: g)
            if q < 2 {
                for s in [Float(1), -1] {
                    let x = s * 0.088, f1 = front(x, 0.400), f2 = front(x * 1.15, 0.290), f3 = front(x * 1.50, 0.190)
                    m.bar(
                        Craft.curve(
                            [
                                V3(x, 0.420, back - 0.080), V3(x, 0.482, back - 0.020), V3(x, 0.470, back + 0.040), f1 + V3(0, 0, 0.004),
                                f2 + V3(0, 0, 0.004), f3 + V3(0, 0, 0.002), V3(s * 0.178 * w, 0.120, back * 0.3)
                            ], pick(22, 9, 4)), .canvas, L.stuff * 1.1, e: 4, seg: pick(8, 5, 4), side: V3(1, 0, 0)
                    ) { _ in V2(0.0240, 0.0048) }
                }
            }
        }
        return m
    }

    // ---- who is on board
    struct Spot { var strap: Bool, left: Bool, x: Float, z: Float, yaw: Float }
    /// poles and straps one can hold without standing in a seat
    private static let spots: [Spot] = [
        Spot(strap: false, left: false, x: 0.05, z: 0.10, yaw: .pi / 2), Spot(strap: false, left: false, x: -0.30, z: -0.56, yaw: .pi),
        Spot(strap: false, left: false, x: -0.32, z: 0.98, yaw: 0), Spot(strap: false, left: false, x: -0.62, z: 3.93, yaw: .pi),
        Spot(strap: false, left: false, x: -0.32, z: 2.30, yaw: 0),
        Spot(strap: false, left: true, x: -0.98, z: -0.60, yaw: .pi), Spot(strap: false, left: true, x: 0.32, z: 1.52, yaw: 0),
        Spot(strap: true, left: false, x: 0.34, z: 1.33, yaw: .pi / 2), Spot(strap: true, left: false, x: -0.34, z: -1.15, yaw: -.pi / 2),
        Spot(strap: true, left: false, x: 0.34, z: -1.77, yaw: .pi / 2)
    ]
    /// a load of passengers, always the same for one number: some buses are nearly empty, some full
    static func load(_ seed: Int, _ models: CarModels) -> Node {
        var r = RNG(UInt64(bitPattern: Int64(seed &* 7919 &+ 13)))
        let all = Node(), full = 0.12 + 0.46 * r.f()
        func add(_ n: Int, _ p: V3, _ yaw: Float) {
            let q = models.node(models.riders[n])
            q.shelter = 1
            q.simdPosition = p
            q.simdOrientation = simd_quatf(angle: yaw, axis: V3(0, 1, 0))
            q.tint = cloth[r.i(cloth.count)]
            q.seed = r.f()
            all.addChildNode(q)
        }
        // 3 cm off the wall
        var last = r.i(5)
        for q in BusCar.seats where q.4 {
            if !r.chance(full * (abs(q.0) > 0.8 ? 1.35 : 0.65)) { continue }
            last = (last + 1 + r.i(4)) % 5
            add(last, V3(q.0 - (q.0 > 0 ? 0.03 : -0.03) * (abs(q.0) > 0.5 ? 1 : 0), q.2 + 0.475, q.1 - 0.02), 0)
        }
        var taken: [V2] = []
        for s in spots {
            if !r.chance(full * 0.85) { continue }
            let n = s.strap ? 6 : (s.left ? 7 : (r.chance(0.5) ? 5 : 8)), g = s.strap ? atStrap : atPole,
                h = simd_quatf(angle: s.yaw, axis: V3(0, 1, 0)).act(V3(s.left ? g.x : -g.x, 0, g.z)), p = V2(s.x - h.x, s.z - h.z)
            if taken.contains(where: { dist($0, p) < 0.62 }) { continue }
            taken.append(p)
            add(n, V3(p.x, BusCar.floor + drop, p.y), s.yaw)
        }
        return all
    }
}

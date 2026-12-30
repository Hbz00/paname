import Foundation
import simd
private let I = simd_quatf(angle: 0, axis: V3(0, 1, 0))

/// Where the front door of one kind of car is: its line seen from the left side, the surface there (point and direction, by z and height), the height of the window sill, the handle, and the box in which a mirror sticks out.
struct DoorShape {
    let line: Line, at: (Float, Float) -> (V3, V3), belt: Float, grip: (Float, Float), mirror: (lo: V2, hi: V2, out: Float)
    var sill: Float { line.p.map(\.y).min()! }
    func hinge(_ side: Float) -> V3 {
        let p = at(line.p.map(\.x).max()! - 0.02, belt - 0.10).0
        return V3((p.x - 0.035) * side, 0, p.z)
    }
}

/// A front door of a car, cut out of the finished body along the line where the door already is, with edges of its own. Made once for each kind and side, in the background, when somebody first walks up to such a car.
final class CarDoor {
    struct Part { var v: [PV] = [], o: [UInt32] = [], c: [UInt32] = [], b: [UInt32] = [] }
    /// hinge: its foot, in the car's space; reach: how long the leaf is; side: 1 the driver's, on the left, -1 the other
    let rest: Geo, door: Geo, hinge: V3, handle: V3, reach: Float, side: Float, sill: Float
    private init(_ r: Part, _ d: Part, _ h: V3, _ g: V3, _ y: Float) {
        sill = y
        rest = Geo(r.v, r.o, r.c, r.b, apart: true)
        door = Geo(d.v, d.o, d.c, d.b, apart: true)
        hinge = h
        handle = g
        side = h.x > 0 ? 1 : -1
        reach = -(d.v.map(\.pz).min() ?? -1)
    }
    static func has(_ k: Kind) -> Bool { k != .scooter }
    static func shape(_ k: Kind) -> DoorShape {
        func grown(_ l: Line, _ h: Hull, _ glass: Line, _ q: (Float, Float), _ z: Float = 1) -> DoorShape {
            let belt = glass.p.map(\.y).min()!, line = z == 1 ? l : Line(l.p.map { V2($0.x * z, $0.y) })
            return DoorShape(
                line: line,
                at: { a, y in
                    let s = h.side(a / z, y)
                    return (s.p * V3(1, 1, z), simd_normalize(s.n / V3(1, 1, z)))
                }, belt: belt, grip: ((q.0 + 0.004) * z, q.1), mirror: (V2(line.hi.x - 0.50, belt - 0.08), V2(9, belt + 0.45), 0.030))
        }
        switch k {
        case .hatch: return grown(HatchCar.doorF, HatchCar.hull, HatchCar.dlo, HatchCar.handles[0])
        case .sedan, .taxi, .police:
            return grown(SaloonCar.doorF, SaloonCar.hull, SaloonCar.dlo, SaloonCar.handles[0], k == .police ? PoliceCar.squash : 1)
        case .van: return grown(VanCar.doorF, VanCar.hull, VanCar.dlo, VanCar.handles[0])
        case .sport: return grown(SportCar.door, SportCar.hull, SportCar.dlo, SportCar.handles[0])
        case .bus:
            return DoorShape(
                line: BusCar.doorO[0],
                at: { z, y in
                    let p = BusCar.onSide(z, y)
                    return (p.p, p.n)
                }, belt: BusCar.doorY.0 + 0.105, grip: BusCar.doors[0].button, mirror: (V2(9, 9), V2(9, 9), 1))
        case .scooter: Startup.fail(.loading)
        }
    }
    final class Cache {
        final class Job {
            let done = DispatchGroup(), version: Int
            var door: CarDoor?
            init(_ g: Geo) { version = g.version }
        }
        var jobs: [Int: Job] = [:]
        static func key(_ k: Kind, _ side: Float, _ lod: Int) -> Int { k.rawValue * 4 + (side < 0 || k == .bus ? 2 : 0) + lod }
        func drop(_ k: Kind) { for i in 0..<4 { jobs[k.rawValue * 4 + i] = nil } }
    }
    private static let queue = {
        let q = OperationQueue()
        q.qualityOfService = .utility
        q.maxConcurrentOperationCount = 2
        return q
    }()
    /// The near body can change between pictures. Keep its buffers, offsets and index width together until the cut is done.
    static func of(_ k: Kind, _ m: CarModels, _ side: Float = 1, street: Bool = false) -> CarDoor? {
        guard has(k), let l = m.wings[k]?.bare.lods ?? m.bodies[k.rawValue * 2]?.lods else { return nil }
        let side: Float = k == .bus ? -1 : side
        func cut(_ n: Int) -> CarDoor? {
            let i = Cache.key(k, side, n), body = l[n]
            if let j = m.cuts.jobs[i], j.version == body.version { return j.done.wait(timeout: .now()) == .success ? j.door : nil }
            let g = Geo(standIn: body), trace = body.trace, j = Cache.Job(g)
            j.done.enter()
            m.cuts.jobs[i] = j
            queue.addOperation {
                let c = split(g, k, side), d = CarDoor(c.0, c.1, c.2, c.3, c.4)
                d.rest.trace = trace
                j.door = d
                j.done.leave()
            }
            return nil
        }
        if street || l[0].version == l[1].version { return cut(1) }
        return cut(0) ?? (m.cuts.jobs[Cache.key(k, side, 1)] == nil ? nil : cut(1))
    }
    /// tests: at once
    static func now(_ k: Kind, _ g: Geo, _ side: Float = 1) -> (Part, Part, V3, V3, Float) { split(g, k, side) }

    private static func split(_ g: Geo, _ k: Kind, _ S: Float) -> (Part, Part, V3, V3, Float) {
        defer { withExtendedLifetime(g) {} }
        let shape = shape(k), line = shape.line, belt = shape.belt, box = shape.mirror,
            v = UnsafeBufferPointer(start: (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self), count: g.vn),
            idx = Geo.Indices(p: g.ib.contents() + g.io, short: g.short)
        func pos(_ q: PV) -> V3 { V3(q.px, q.py, q.pz) }
        func left(_ q: PV) -> V3 { V3(q.px * S, q.py, q.pz) }
        func f(_ q: V3) -> Float { line(V2(q.z, q.y)) }
        let lo = line.lo, hi = line.hi, H = shape.hinge(S)
        var part = [Part(), Part()], from = [[Int32]](repeating: [Int32](repeating: -1, count: g.vn), count: 2)
        func put(_ s: Int, _ q: PV) -> UInt32 {
            var q = q
            if s == 1 {
                q.px -= H.x
                q.pz -= H.z
            }
            part[s].v.append(q)
            return UInt32(part[s].v.count - 1)
        }
        func keep(_ s: Int, _ i: Int) -> UInt32 {
            if from[s][i] < 0 { from[s][i] = Int32(put(s, v[i])) }
            return UInt32(from[s][i])
        }
        func add(_ s: Int, _ t: [UInt32], _ kind: Int) {
            if kind == 0 { part[s].o += t } else if kind == 1 { part[s].c += t } else { part[s].b += t }
        }
        func between(_ a: PV, _ b: PV, _ t: Float) -> PV {
            var q = t < 0.5 ? a : b
            let p = mix3(pos(a), pos(b), t)
            (q.px, q.py, q.pz) = (p.x, p.y, p.z)
            q.u = mix(a.u, b.u, t)
            q.v = mix(a.v, b.v, t)
            q.n = Geo.packed(simd_normalize(mix3(Geo.normal(a.n), Geo.normal(b.n), t)))
            return q
        }
        /// one triangle: to the door, to the rest, or cut in two along the line; big ones near the line are divided first
        func one(_ q: [PV], _ id: [Int], _ kind: Int, _ depth: Int) {
            let p = q.map(left), c = (p[0] + p[1] + p[2]) / 3
            func keepAll(_ s: Int) { add(s, (0..<3).map { id[$0] >= 0 ? keep(s, id[$0]) : put(s, q[$0]) }, kind) }
            let a = simd_min(simd_min(p[0], p[1]), p[2]), b = simd_max(simd_max(p[0], p[1]), p[2])
            if b.x < 0.28 || b.z < lo.x || a.z > hi.x + 0.35 || b.y < lo.y || a.y > hi.y {
                keepAll(0)
                return
            }
            let e = (0..<3).map { simd_distance(p[$0], p[($0 + 1) % 3]) }
            if depth < 9, let m = e.max(), m > 0.12 {
                let i = e.firstIndex(of: m)!, j = (i + 1) % 3, k = (i + 2) % 3, h = between(q[i], q[j], 0.5)
                one([q[i], h, q[k]], [id[i], -1, id[k]], kind, depth + 1)
                one([h, q[j], q[k]], [-1, id[j], id[k]], kind, depth + 1)
                return
            }
            // the mirror goes with its door
            let d = shape.at(c.z, c.y).0.x - c.x, w = p.map(f)
            if d < -box.out, d > -0.45, c.z > box.lo.x, c.y > box.lo.y, c.z < box.hi.x, c.y < box.hi.y {
                keepAll(1)
                return
            }
            if d >= (c.y < belt ? 0.140 : 0.062) || !w.contains(where: { $0 < 0 }) {
                keepAll(0)
                return
            }
            if w.allSatisfy({ $0 < 0 }) {
                keepAll(1)
                return
            }
            for s in 0..<2 {
                var ring: [UInt32] = []
                for a in 0..<3 {
                    let b = (a + 1) % 3, ia = w[a] < 0 ? 1 : 0, ib = w[b] < 0 ? 1 : 0
                    if ia == s { ring.append(id[a] >= 0 ? keep(s, id[a]) : put(s, q[a])) }
                    if ia != ib { ring.append(put(s, between(q[a], q[b], clampf(w[a] / (w[a] - w[b]), 0, 1)))) }
                }
                if ring.count > 2 { for n in 1..<(ring.count - 1) { add(s, [ring[0], ring[n], ring[n + 1]], kind) } }
            }
        }
        for (kind, r) in [(0, g.opaque), (0, g.extra), (1, g.cut), (2, g.blend)] {
            var i = r.lowerBound
            while i + 2 < r.upperBound {
                let t = [Int(idx[i]), Int(idx[i + 1]), Int(idx[i + 2])]
                i += 3
                one(t.map { v[$0] }, t, kind, 0)
            }
        }
        // edges: sheet metal has a thickness, on the door and round the opening
        var loop: [V2] = []
        for i in line.p.indices {
            let a = line.p[i], b = line.p[(i + 1) % line.p.count], n = max(1, Int(dist(a, b) / 0.03))
            for q in 0..<n { loop.append(a + (b - a) * (Float(q) / Float(n))) }
        }
        var area: Float = 0
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            area += a.x * b.y - a.y * b.x
        }
        let turn: Float = area > 0 ? 1 : -1
        let skin = loop.map { shape.at($0.x, $0.y) }
        func flip(_ q: V3) -> V3 { V3(q.x * S, q.y, q.z) }
        for (s, deep, out) in [(1, Float(0.058), Float(-0.001)), (0, 0.105, 0.004)] {
            let m = Mesh()
            m.tint = 1
            m.ao = s == 1 ? 0.8 : 0.55
            for i in loop.indices {
                let j = (i + 1) % loop.count, e = loop[j] - loop[i], l = max(len(e), 1e-5), n2 = V2(e.y, -e.x) / l * turn,
                    n = V3(0, n2.y, n2.x), a = skin[i].0 + n * out, b = skin[j].0 + n * out
                if simd_distance(a, b) > 0.09 { continue }
                let a1 = V3(a.x - deep, a.y, a.z), b1 = V3(b.x - deep, b.y, b.z), N = s == 1 ? n : -n
                let c = simd_dot(simd_cross(b - a, a1 - a), N) * S > 0, q = [a, b, b1, a1].map(flip)
                if c {
                    m.quad(q[0], q[1], q[2], q[3], .paint, CarParts.one, n: N)
                } else {
                    m.quad(q[1], q[0], q[3], q[2], .paint, CarParts.one, n: N)
                }
            }
            let r = m.raw(), o = UInt32(part[s].v.count)
            for q in r.0 { _ = put(s, q) }
            part[s].o += r.1.map { $0 + o }
        }
        let grip = shape.at(shape.grip.0, shape.grip.1), g0 = flip(grip.0 + grip.1 * (k == .bus ? 0.008 : 0.0165))
        return (part[0], part[1], H, g0 - H, shape.sill)
    }
}

/// a door that somebody has opened, as far as there is room for it. Where the leaves of a bus slide open already they are the door, and nothing swings
final class DoorSwing {
    static let slow: Float = 2.5  // faster than that no door stays open
    let v: Vehicle, node: Node, wings: Errands.Wings?
    private(set) var cut: CarDoor
    var a = Spring(), want: Float, hold: Float, late: Float
    private let was: (Geo?, [(Float, Geo)])
    init(_ v: Vehicle, _ c: CarDoor, _ hold: Float, _ wide: Float, _ late: Float, _ wings: Errands.Wings? = nil) {
        self.v = v
        self.wings = wings
        cut = c
        self.hold = hold
        self.late = late
        want = wide
        node = Node(geometry: c.door)
        node.damage = v.shell.damage
        node.tint = v.shell.tint
        node.seed = v.shell.seed
        node.simdPosition = c.hinge
        let b = v.models.bodies[v.kind.rawValue * 2]!
        was = (b.lods[0], Array(zip(b.dist, b.lods.dropFirst())))
        v.shell.lodSource = was.0
        node.lodSource = was.0
        v.shell.geometry = c.rest
        v.shell.lods = []
        node.isHidden = wings != nil
        a.x = wings?.k ?? 0
        v.shell.addChildNode(node)
        v.swing = self
        v.hang()
    }
    /// Both halves must change together. An intact fallback would close the opening during the weave.
    private func weave() {
        if node.lods.isEmpty, let g = was.0, let d = was.1.first, g.version != d.1.version, let a = CarDoor.of(v.kind, v.models, cut.side),
            let b = CarDoor.of(v.kind, v.models, cut.side, street: true), a !== b
        {
            cut = a
            v.shell.geometry = a.rest
            v.shell.lods = [(d.0, b.rest)]
            node.geometry = a.door
            node.soft = v.shell.soft
            node.lods = [(d.0, b.door)]
        }
    }
    /// false once it is shut again
    func step(_ dt: Float) -> Bool {
        weave()
        node.tint = v.shell.tint
        if late > 0 && !v.dead {
            late -= dt
            return true
        }
        hold -= dt
        if hold < 0 || abs(v.speed) > DoorSwing.slow || v.dead { want = 0 }
        if let w = wings {
            a.x = w.k
            if want == 0 && w.k == 0 || v.dead || v.node.parent == nil {
                shut()
                return false
            }
            return true
        }
        a.pull(want, want > 0 ? 15 : 13, want > 0 ? 0.8 : 0.9, dt)
        if want == 0 && a.x < 0.02 || v.dead {
            shut()
            return false
        }
        if node.rest > 0 { node.unpark() }
        node.simdOrientation = simd_quatf(angle: -a.x * cut.side, axis: V3(0, 1, 0))
        v.hang()
        return true
    }
    func shut() {
        v.node.unpark()
        node.removeFromParentNode()
        v.swing = nil
        v.shell.lodSource = nil
        if v.shell.geometry !== cut.rest { return }
        v.shell.geometry = was.0
        v.shell.lods = was.1
        v.hang()
    }
    /// where the handle is now, in the world
    var handle: V3 {
        let c = v.kind == .bus ? v.shell.place * V4(cut.hinge + cut.handle, 1) : node.place * V4(cut.handle, 1)
        return V3(c.x, c.y, c.z)
    }
}

/// on the way to a door or a saddle. side: 1 the driver's door, -1 the other one, 0 a saddle; hurry: asked for a second time
struct Approach {
    var v: Vehicle, t: Float = 0, dir: V2, free = false, side: Float = 0, hurry = false, face: Float? = nil
    /// where she last got ahead, and how long ago; the end of the car she walks round once the nearer one turned out to be blocked
    var spot = V2(0, 0), still: Float = 0, end: Float = 0
}

extension Game {
    func openDoor(_ v: Vehicle, _ hold: Float, _ side: Float, late: Float = 0) {
        let w = room(v, side)
        if let d = doors.first(where: { $0.v === v }) {
            if d.cut.side == side && w > 0 {
                d.want = w
                d.hold = hold
            }
            return
        }
        if v.dead || w == 0 { return }
        v.wake()
        if let c = CarDoor.of(v.kind, models, side) {
            let s = life.errands.wings[v.id]
            doors.append(DoorSwing(v, c, hold, w, late, (s?.k ?? 0) > 0 ? s : nil))
        }
    }
    func stepDoors(_ dt: Float) {
        if !doors.isEmpty { doors.removeAll { !$0.step(dt) } }
        if tickNo % 10 != 0 { return }
        if let v = player.vehicle {
            if abs(v.speed) < 3 { _ = CarDoor.of(v.kind, models) }
        } else {
            for v in vehicles where !v.dead && simd_distance_squared(v.pos, player.pos) < 144 { _ = CarDoor.of(v.kind, models) }
        }
    }
    /// how far the door on this side can open, and whether somebody has room to stand there: 0 if not
    func room(_ v: Vehicle, _ side: Float) -> Float {
        guard let c = CarDoor.of(v.kind, models) else { return 0 }
        if side > 0 && v.kind == .bus { return 0 }
        let q = step(v, side, c)
        func taken(_ p: V2, _ r: Float) -> Bool {
            city.resolve(p, r, y: v.y) != nil || city.insideBuilding(p)
                || vehicles.contains { $0 !== v && abs($0.y - v.y) < 2 && dist($0.pos, p) < $0.hl + 1 && $0.contains(p, r) }
        }
        if taken(q, 0.24) || !beside(v, q) { return 0 }
        let out = perp(v.fwd) * -side, H = v.pos + out * abs(c.hinge.x) + v.fwd * c.hinge.z
        for a in [Float(1.05), 0.85, 0.68] {
            let d = out * sin(a) - v.fwd * cos(a)
            if (City.town == nil || city.raycast(H, H + d * c.reach, y0: v.y + 0.65, y1: v.y + 0.65) >= 1) && !taken(H + d * c.reach, 0.05)
                && !taken(H + d * (c.reach * 0.62), 0.05)
            {
                return a
            }
        }
        return 0
    }
    /// the side somebody gets in and out: the driver's if there is room for its door, else the other one, else none
    func free(_ v: Vehicle) -> Float { room(v, 1) > 0 ? 1 : (room(v, -1) > 0 ? -1 : 0) }
    private func step(_ v: Vehicle, _ side: Float, _ c: CarDoor) -> V2 {
        v.pos - perp(v.fwd) * (side * (v.hw + 0.58)) + v.fwd * min((Perch.of(v.kind)?.hip.z ?? 0) + 0.05, c.hinge.z - 0.62)
    }
    /// where somebody stands to get in: beside the door, or beside the saddle on the nearer side. Nothing if there is no way of getting in that can be shown, or no room
    func doorstep(_ v: Vehicle, _ s: Float = 1) -> V2? {
        let r = perp(v.fwd), side = simd_dot(player.pos - v.pos, r)
        let q: V2
        if v.kind == .scooter {
            q = v.pos + r * (side < 0 ? -0.60 : 0.60) - v.fwd * 0.20
        } else if let c = CarDoor.of(v.kind, models) {
            q = step(v, s, c)
        } else {
            return nil
        }
        return city.insideBuilding(q) || city.resolve(q, 0.24, y: v.y) != nil || !beside(v, q) ? nil : q
    }
    private func beside(_ v: Vehicle, _ p: V2) -> Bool {
        guard let t = City.town else { return true }
        let h = t.stand(p, v.y)
        return (t.invented || t.ashore(p)) && abs(h - v.y) < 1.2 && t.ray(v.pos, p, v.y + 0.35, h + 0.35) >= 1
    }
    /// round the car to the door, never through the room the leaf needs: along the shut door until behind it, round the edge of one that stands open
    func way(_ v: Vehicle, _ to: V2, _ side: Float, end other: Float = 0) -> V2 {
        if v.kind == .scooter { return to }
        let r = perp(v.fwd) * -side, a = player.pos - v.pos, x = simd_dot(a, r), z = simd_dot(a, v.fwd)
        func at(_ x: Float, _ z: Float) -> V2 { v.pos + r * x + v.fwd * z }
        if x > v.hw + 0.15 {
            guard let c = CarDoor.of(v.kind, models) else { return to }
            let H = V2(abs(c.hinge.x), c.hinge.z), d = V2(x, z) - H, turn = atan2(d.x, -d.y),
                leaf = doors.first { $0.v === v && $0.cut.side == side }, open = leaf?.a.x ?? 0
            if leaf?.wings != nil { return to }
            if open > 0.35 {
                if turn < open + 0.02 { return to }
                let t = len(d) < c.reach + 0.22 ? max(turn - 0.1, open + 0.2) : open - 0.25
                return at(H.x + sin(t) * (c.reach + 0.42), H.y - cos(t) * (c.reach + 0.42))
            }
            let edge = c.hinge.z - c.reach
            return z < edge + 0.12 || len(d) > c.reach + 0.5 && turn < 1.2 ? to : at(v.hw + 0.60, edge - 0.10)
        }
        let end = other != 0 ? other : nearerEnd(v, to, z), out = v.hl + 0.62
        if abs(z) < v.hl + 0.36 && x < -v.hw * 0.6 { return at(-(v.hw + 0.62), end * out) }
        return at(v.hw + 0.60, end * out)
    }
    private func nearerEnd(_ v: Vehicle, _ to: V2, _ z: Float) -> Float {
        z > (v.kind == .bus ? -BusCar.driver.z : simd_dot(to - v.pos, v.fwd) + 0.4) ? 1 : -1
    }
    /// on the way to no vehicle any more, both hands are free, and nobody holds the door open
    func letGo() {
        if let v = player.going?.v { doors.first { $0.v === v }?.hold = 0 }
        player.going = nil
        player.fig.reach(0, nil)
        player.fig.reach(1, nil)
    }
    /// what the player's legs do on the way to a vehicle: the direction and how fast, or nil when the way is over
    func approach(_ d: V2, _ m: Float, _ dt: Float) -> (V2, Float)? {
        guard var a = player.going else { return nil }
        let v = a.v
        a.t += dt
        if m < 0.1 {
            a.free = true
        } else if a.free || simd_dot(d, a.dir) < 0.5 {
            letGo()
            return nil
        }
        guard v.node.parent != nil, !v.dead, !v.locked, player.downT <= 0, !player.aiming, !input.space, a.t < 7 else {
            letGo()
            return nil
        }
        let there = v.contains(player.pos, 3.5) && len(v.vel) < 4  // it may have driven away in the meantime
        if a.side == 0 && v.kind != .scooter {
            // its door is still being cut out: after a moment she gets in without it
            if CarDoor.of(v.kind, models) == nil {
                if a.t > 1.5 {
                    letGo()
                    if there { board(v, 0) }
                    return nil
                }
                player.going = a
                return (.zero, 0)
            }
            a.side = free(v)
            if a.side == 0 {
                player.going = nil
                if v.mission && !v.dead && !v.locked {
                    if there { board(v, 0) }
                } else {
                    hud.toast(L("Pas de place pour ouvrir la portière.", "No room to open the door."))
                }
                return nil
            }
        }
        guard let q = doorstep(v, a.side), dist(q, player.pos) < 9 || there else {
            letGo()
            return nil
        }
        let l = dist(q, player.pos), r = perp(v.fwd) * -a.side
        var ready = true
        if v.kind != .scooter {
            let o = doors.first { $0.v === v }
            if let c = CarDoor.of(v.kind, models) {
                let e = player.pos - (v.pos + r * abs(c.hinge.x) + v.fwd * c.hinge.z), turn = atan2(simd_dot(e, r), -simd_dot(e, v.fwd))
                if l < 1.4, o != nil || turn < 1.3 && turn > 0 && len(e) > c.reach + 0.08 || l < 0.35 { openDoor(v, 1.6, a.side) }
            }
            ready = o.map { $0.cut.side == a.side && $0.want > 0 && $0.a.x > min($0.want, 0.9) * 0.62 } ?? false
            if l < 1.3, let b = player.fig.scan, let o, o.wings == nil {
                let n = player.fig.node, h = n.simdOrientation.inverse.act(o.handle - n.simdPosition) / max(b.node.simdScale.x, 0.1),
                    k = h.x > 0 ? 0 : 1
                if h.z > 0.05 && simd_length(V2(h.x, h.z)) < 0.75 {
                    player.fig.reach(k, h, 1)
                    player.fig.reach(1 - k, nil)
                } else {
                    player.fig.reach(0, nil)
                    player.fig.reach(1, nil)
                }
            }
        }
        // beside the seat; or it rolls away, or something is in the way, and near is near enough
        if l < (a.hurry ? 0.50 : 0.30) && ready || a.t > 2.6 && l < 1.1 && (ready || len(v.vel) > 1) {
            player.going = nil
            board(v, a.side)
            return nil
        }
        // a wall, a post or another car in the way: round the other end, and if that is blocked too, say so instead of pushing on
        if dist(player.pos, a.spot) > 0.25 || l < 1.1 {
            a.spot = player.pos
            a.still = 0
        } else {
            a.still += dt
        }
        if a.still > 0.9 && v.kind != .scooter {
            if a.end != 0 {
                letGo()
                if v.mission {
                    if there { board(v, 0) }
                } else {
                    hud.toast(L("Pas de passage jusqu’à la portière libre.", "No way round to the free door."))
                }
                return nil
            }
            a.end = -nearerEnd(v, q, simd_dot(player.pos - v.pos, v.fwd))
            a.still = 0
            a.t = 0
        }
        let g = way(v, q, a.side, end: a.end), e = g - player.pos
        // beside the seat she already turns the way the car points
        a.face =
            v.kind != .scooter && (g == q || len(e) < 0.4) && l < 0.8
            ? player.heading + clampf(wrapPi(v.heading + a.side * 0.35 - player.heading), -0.5, 0.5) : nil
        player.going = a
        if l < 0.22 { return (.zero, 0) }
        return (norm(e), clampf((g == q ? l : l + 0.6) * (a.hurry ? 1.6 : 0.9), 0.30, 1))
    }
}

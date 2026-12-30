import Foundation
import simd

/// A place is either vacant, nearby, or waiting for the player to look away.
final class Bins {
    private var plan = BinPlan(), models = [[Geo]](), taken = [Bool]()
    private var far = [StreetBin](), last = V2(repeating: 1e6), checkAt: Float = 0
    private var voices = SIMD3<Float>.zero
    private(set) var near = [StreetBin]()
    private var grid = [UInt64](repeating: 0, count: 1024)

    func prepare(_ plan: BinPlan) {
        self.plan = plan
        models = [BinModel.make(false), BinModel.make(true)]
        taken = Array(repeating: false, count: plan.places.count)
        near.reserveCapacity(60)
        far.reserveCapacity(60)
    }
    func reset() {
        for b in near { b.node?.removeFromParentNode() }
        near.removeAll(keepingCapacity: true)
        far.removeAll(keepingCapacity: true)
        for i in taken.indices { taken[i] = false }
        last = V2(repeating: 1e6)
        index()
    }

    // One bit per live bin. Include the neighbouring cells so a bus, or
    // somebody looking five metres ahead, needs just one lookup.
    private func cell(_ p: V2) -> Int {
        (Int(floor(p.x / 10)) & 31) * 32 + (Int(floor(p.y / 10)) & 31)
    }
    func index() {
        for i in grid.indices { grid[i] = 0 }
        for (i, b) in near.enumerated() {
            let k = cell(b.p)
            for x in -1...1 {
                for z in -1...1 {
                    let j = ((k + x * 32) & 992) | ((k + z) & 31)
                    grid[j] |= 1 << i
                }
            }
        }
    }
    func around(_ p: V2, _ range: Float, _ visit: (StreetBin) -> Void) {
        var bits = grid[cell(p)]
        while bits != 0 {
            let b = near[bits.trailingZeroBitCount]
            bits &= bits - 1
            if simd_distance_squared(b.p, p) < range * range { visit(b) }
        }
    }
    func add(_ b: StreetBin, _ root: Node) {
        let model = models[plan.places[b.id].yellow ? 1 : 0], node = Node(geometry: model[0])
        node.lods = [(19, model[1]), (47, model[2])]
        node.soft = 0.15
        b.node = node
        b.show()
        root.addChildNode(node)
        taken[b.id] = true
        near.append(b)
    }
    private func remove(_ i: Int) {
        let b = near.remove(at: i)
        b.node?.removeFromParentNode()
        b.node = nil
        if b.moved { far.append(b) } else { taken[b.id] = false }
    }

    func stream(_ g: Game, _ t: Town) {
        let c = g.player.vehicle?.pos ?? g.player.pos, change = dist(last, c)
        if change < 4 && g.time < checkAt { return }
        let jump = change > 35 || g.scene.cut
        last = c
        checkAt = g.time + 0.25
        var changed = false
        for i in near.indices.reversed() {
            let b = near[i]
            if dist(c, b.p) > (b.moved ? 130 : 124) && (!b.awake || jump) {
                if b.moved && g.seen(b.p, 0.7) { continue }
                remove(i)
                changed = true
            }
        }
        for i in far.indices.reversed() {
            let b = far[i], home = plan.places[b.id].p
            if dist(c, b.p) > 130 && dist(c, home) > 130 && !g.seen(b.p, 0.7) && !g.seen(home, 1) {
                taken[b.id] = false
                far.remove(at: i)
            } else if dist(c, b.p) < 114 && near.count < 60 {
                far.remove(at: i)
                add(b, g.scene.rootNode)
                changed = true
            }
        }
        for x in -2...2 {
            for z in -2...2 {
                let key = City.key(c + V2(Float(x), Float(z)) * 60, 60)
                guard let groups = plan.cells[key] else { continue }
                for j in groups {
                    let group = plan.groups[j], d = dist(group.p, c)
                    if d > 110 { continue }
                    for id in group.places where !taken[id] {
                        let q = plan.places[id]
                        if !jump && d < 81 && g.seen(q.p, 1) { continue }
                        if near.count == 60 {
                            guard let i = near.indices.max(by: { dist(c, near[$0].p) < dist(c, near[$1].p) }),
                                dist(c, near[i].p) > max(92, d + 10), !near[i].awake
                            else { continue }
                            remove(i)
                        }
                        let b = StreetBin(id, q, t.stand(q.p, .infinity))
                        guard let h = b.support(t) else { continue }
                        b.y = h
                        add(b, g.scene.rootNode)
                        changed = true
                    }
                }
            }
        }
        if changed { index() }
    }

    /// People walking freely use the same detour as those on a route.
    func detour(_ p: V2, _ d: V2, _ y: Float) -> V2 {
        var closest: Float = 2.5, way = d
        around(p, 3.5) { b in
            let q = b.p - p, ahead = simd_dot(q, d), side = cross2(d, q)
            if ahead <= 0 || ahead >= closest || abs(b.y - y) > 1.6 || abs(side) >= b.radius + 0.35 { return }
            closest = ahead
            let across = perp(d) * (side < 0 ? 1 : -1)
            way = norm(d * max(0.1, ahead - 0.75) + across * (b.radius + 0.45 - abs(side)))
        }
        return way
    }

    func kick(_ p: V2, _ y: Float, _ f: V2) -> Bool {
        var best: StreetBin?, reach: Float = 1.45
        around(p, reach) { b in
            let d = b.p - p
            if abs(b.y - y) < 1.45 && len(d) < reach && simd_dot(norm(d), f) > 0.55 {
                best = b
                reach = len(d)
            }
        }
        best?.throwBin(f, 4.1, 1.65)
        return best != nil
    }
    func blast(_ p: V2) {
        around(p, 8) { b in
            b.throwBin(norm(b.p - p), 13 - dist(p, b.p), 4.8)
        }
    }

    /// Leave the tangential part of the step. If there is no room for the
    /// walker to step back, the bin gives way instead.
    func foot(_ g: Game, _ from: V2) {
        let a = g.player
        around(a.pos, 1.1) { b in
            guard a.y < b.y + 1.1 && a.y > b.y - 1.9 else { return }
            let d = a.pos - b.p, u = perp(b.f)
            let offset = u * clampf(simd_dot(d, u), -b.width, b.width) + b.f * clampf(simd_dot(d, b.f), -b.depth, b.depth)
            let gap = d - offset, l = len(gap)
            if l >= 0.31 { return }
            let n = l > 0.001 ? gap / l : norm(from - b.p)
            let into = -simd_dot(a.velocity, n)
            if into > 2.6 && a.onGround {
                b.throwBin(-n, into * 0.86, 1.5)
            } else if into > 0 && simd_dot(b.v, n) > -0.48 {
                b.wake()
                b.v -= n * min(into, 0.48 + simd_dot(b.v, n))
            }
            if simd_dot(a.pos - from, n) > 0 && l > 0.001 { return }
            let q = a.pos + n * (0.31 - l)
            if l < 0.001 || g.city.tight(q, 0.32, y: a.y) > 0.01
                || g.vehicles.contains(where: { $0.out(q, 0.3) != nil && abs($0.y - a.y) < 1.5 })
            {
                b.wake()
                b.p -= n * (l < 0.001 ? b.radius + 0.32 : 0.312 - l)
                if !b.down { b.tip(-n, 2) }
            } else {
                a.pos = q
                if into > 0 {
                    a.velocity += n * into
                    a.drive.v = a.velocity
                }
            }
        }
    }

    private func knock(_ g: Game, _ b: StreetBin) {
        defer { b.sound = 0 }
        if b.sound < 1 || dist(g.player.pos, b.p) > 65 { return }
        for i in 0..<3 where voices[i] <= g.time {
            voices[i] = g.time + 0.85
            g.audio.scene?.knock(2, at: b.p, b.sound)
            break
        }
    }

    /// The common case ends after looking up the cells of the traffic.
    func step(_ g: Game, _ cars: [Vehicle], _ ground: BinGround) {
        if near.isEmpty { return }
        for car in cars {
            around(car.pos, car.hl + 1.6) { b in
                if let d = b.overlap(car) { b.hit(car, d, g) }
            }
        }
        guard near.contains(where: { $0.awake }) else { return }
        let dt = Chassis.h
        for b in near where b.awake {
            b.advance(dt)
        }
        for _ in 0..<2 {
            for b in near where b.awake {
                around(b.p, 1.5) { other in
                    if b !== other, let shift = b.meet(other) { b.separate(other, shift) }
                }
            }
        }
        for b in near where b.awake {
            settle(b, ground, cars)
            if b.sound > 0 { knock(g, b) }
            b.safe = b.p
            b.show()
        }
        index()
    }

    /// Project back out of cars and walls together. If a bumper pins the
    /// bin against a wall it squirts out along the bumper.
    private func settle(_ b: StreetBin, _ ground: BinGround, _ cars: [Vehicle]) {
        let r = b.radius
        func clear() -> Bool {
            for v in cars where b.overlap(v) != nil { return false }
            if let q = ground.wallAtBin(b.p, r, b.y - b.height), dist(b.p, q) > 0.002 { return false }
            return true
        }
        for _ in 0..<3 {
            for v in cars {
                if let d = b.overlap(v) {
                    b.p += d
                    b.bounce(norm(d))
                }
            }
            guard let q = ground.wallAtBin(b.p, r, b.y - b.height), dist(q, b.p) > 0.0005 else { break }
            b.bounce(norm(q - b.p))
            b.p = q
        }
        if clear(), let h = b.support(ground) {
            b.land(h, Chassis.h)
            return
        }
        let start = b.p, direction = headingOf(-b.v)
        for ring in 1...48 {
            for i in 0..<16 {
                let n = headingVec(direction + Float(i) * .pi / 8)
                b.p = start + n * (Float(ring) * 0.20)
                if clear(), let h = b.support(ground) {
                    b.bounce(n)
                    b.land(h, Chassis.h)
                    return
                }
            }
        }
        // A missing tile or a pile-up can leave no valid support. Keep
        // the last safe pose until the space opens again.
        b.p = b.safe
        b.v = .zero
        b.up = 0
        if let h = b.support(ground) { b.y = h }
    }
}

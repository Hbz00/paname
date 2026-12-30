import Foundation
import simd

/// The outside mirrors: small pieces of the body that stand out further than anything else of it. They are found in the finished models, so every vehicle, drawn or scanned, brings its own.
extension CarModels {
    /// puts the triangles of the mirrors at the end of every list of corners, the left ones first; how many of each there are
    static func mirrors(_ v: UnsafeBufferPointer<PV>, _ ix: Geo.Indices, _ lists: [Range<Int>]) -> [(Int, Int)] {
        var wide: Float = 0
        for p in v where p.py > 0.2 && p.py < 0.8 { wide = max(wide, abs(p.px)) }
        // what hangs together, high up on the sides
        func side(_ p: PV) -> Bool { p.py > 0.78 && abs(p.px) > 0.6 }
        var id: [SIMD3<Int32>: Int] = [:], up: [Int] = [], spoilt: [Int] = [], at: [UInt32: Int] = [:]
        func top(_ i: Int) -> Int {
            var i = i
            while up[i] != i {
                up[i] = up[up[i]]
                i = up[i]
            }
            return i
        }
        func knot(_ k: UInt32) -> Int {
            if let i = at[k] { return i }
            let p = v[Int(k)],
                q = SIMD3<Int32>(Int32((p.px * 4000).rounded()), Int32((p.py * 4000).rounded()), Int32((p.pz * 4000).rounded())),
                i = id[q] ?? up.count
            if i == up.count {
                up.append(i)
                id[q] = i
            }
            at[k] = i
            return i
        }
        for r in lists {
            var t = r.lowerBound
            while t + 2 < r.upperBound {
                let q = [ix[t], ix[t + 1], ix[t + 2]], s = q.map { side(v[Int($0)]) }
                t += 3
                if !s.contains(true) { continue }
                if s.contains(false) {
                    for k in 0..<3 where s[k] { spoilt.append(knot(q[k])) }
                    continue
                }
                let a = top(knot(q[0]))
                up[top(knot(q[1]))] = a
                let b = top(knot(q[2]))
                up[b] = top(a)
            }
        }
        struct Piece { var lo = V3(9, 9, 9), hi = V3(-9, -9, -9), whole = true }
        var l: [Int: Piece] = [:]
        for (k, i) in at {
            let p = v[Int(k)], q = V3(p.px, p.py, p.pz), t = top(i)
            var x = l[t] ?? Piece()
            x.lo = simd_min(x.lo, q)
            x.hi = simd_max(x.hi, q)
            l[t] = x
        }
        for i in spoilt { l[top(i)]?.whole = false }
        l = l.filter {
            let d = $0.value.hi - $0.value.lo
            return $0.value.whole && $0.value.lo.x * $0.value.hi.x > 0 && d.x < 0.4
                && (d.y < 0.6 && d.z < 0.45 || wide > 1.15 && $0.value.lo.z > 4.8 && d.y < 1 && d.z < 0.9)
        }
        var found = l.filter { max(-$0.value.lo.x, $0.value.hi.x) > wide + 0.03 }
        for _ in 0..<2 {
            for (t, p) in l
            where found[t] == nil && found.values.contains(where: { simd_reduce_max(simd_max($0.lo - p.hi, p.lo - $0.hi)) < 0.004 }) {
                found[t] = p
            }
        }
        if found.isEmpty { return lists.map { _ in (0, 0) } }
        return lists.map { r in
            var body: [UInt32] = [], left: [UInt32] = [], right: [UInt32] = []
            body.reserveCapacity(r.count)
            var t = r.lowerBound
            while t + 2 < r.upperBound {
                let q = [ix[t], ix[t + 1], ix[t + 2]]
                if let i = at[q[0]], let p = found[top(i)] { if p.hi.x > 0 { left += q } else { right += q } } else { body += q }
                t += 3
            }
            for (n, i) in (body + left + right).enumerated() { ix[r.lowerBound + n] = i }
            return (left.count, right.count)
        }
    }
    /// the body in the finest version there is, without its mirrors: corners, and where its sides pass the heights in `cuts`
    func skin(_ k: Kind, _ cuts: [Float] = []) -> [V3] {
        let g = wings[k]?.bare.lods[0] ?? bodies[k.rawValue * 2]!.lods[0], v = g.corners,
            ix = Geo.Indices(p: g.ib.contents() + g.io, short: g.short), l = [g.opaque, g.cut, g.blend]
        var o: [V3] = [], seen = [Bool](repeating: false, count: v.count)
        func at(_ i: UInt32) -> V3 {
            let p = v[Int(i)]
            return V3(p.px, p.py, p.pz)
        }
        for r in l {
            var t = r.lowerBound
            while t + 2 < r.upperBound {
                for j in 0..<3 {
                    let i = ix[t + j], a = at(i), b = at(ix[t + (j + 1) % 3])
                    if !seen[Int(i)] {
                        seen[Int(i)] = true
                        o.append(a)
                    }
                    if abs(a.y - b.y) > 0.05 {
                        for y in cuts where (a.y > y) != (b.y > y) { o.append(a + (b - a) * ((y - a.y) / (b.y - a.y))) }
                    }
                }
                t += 3
            }
        }
        return o
    }
    static func order(_ g: Geo) -> [(Int, Int)] {
        mirrors(g.corners, Geo.Indices(p: g.ib.contents() + g.io, short: g.short), [g.opaque, g.cut, g.blend])
    }
    /// three shapes that show parts of one: the body without its mirrors, the left mirror, the right one
    static func apart(_ g: Geo, _ n: [(Int, Int)]) -> [Geo] {
        let r = [g.opaque, g.cut, g.blend], v = g.corners, ix = Geo.Indices(p: g.ib.contents() + g.io, short: g.short)
        return (0..<3).map { part in
            let o = Geo(standIn: g)
            let q = (0..<3).map { i -> Range<Int> in
                let e = r[i].upperBound, a = e - n[i].1, b = a - n[i].0
                return part == 0 ? r[i].lowerBound..<b : (part == 1 ? b..<a : a..<e)
            }
            (o.opaque, o.cut, o.blend) = (q[0], q[1], q[2])
            if part == 0 {
                o.trace = g.trace
                return o
            }
            var lo = V3(9, 9, 9), hi = -lo
            for k in q {
                for i in k {
                    let p = v[Int(ix[i])]
                    lo = simd_min(lo, V3(p.px, p.py, p.pz))
                    hi = simd_max(hi, V3(p.px, p.py, p.pz))
                }
            }
            if lo.x < hi.x {
                o.center = (lo + hi) / 2
                o.radius = simd_length(hi - lo) / 2
            }
            o.hi = hi.y
            return o
        }
    }

    /// a vehicle whose mirrors are folded wears its body without them and each mirror by itself
    struct Wings {
        var bare: Set, side: [Set]
        // from which height to which, where it turns, how far, how far it can be pressed in after that, how far any of it gets from its first corner; its corners from above (x to the left, ahead), the left one
        var lo: Float = 0, hi: Float = 0, hinge = V2(0, 0), turn: Float = .pi / 2, push: Float = 0, reach: Float = 0, rim: [V2] = []
        // the right one and the left one at every 40th of the way from 0, out, over 1, along the side, to 2, pressed against it
        var steps: [[Chassis.Outline]] = []
        static let n = 40
        /// how a mirror stands: turned about its hinge, then pressed in
        func pose(_ left: Bool, _ f: Float) -> (simd_quatf, V3) {
            let s: Float = left ? 1 : -1, q = simd_quatf(angle: s * turn * smooth(0, 1, clampf(f, 0, 1)), axis: V3(0, 1, 0)),
                h = V3(s * hinge.x, 0, hinge.y)
            return (q, h - q.act(h) - V3(s * push * (turn == 0 ? f / 2 : clampf(f - 1, 0, 1)), 0, 0))
        }
    }
    /// Split before measuring the body. The first version still shares its store with the second.
    func split() {
        for k in Kind.allCases where k != .scooter {
            let b = bodies[k.rawValue * 2]!, l = b.lods.dropFirst().map { CarModels.apart($0, CarModels.order($0)) }
            func set(_ i: Int) -> Set {
                let g = l[0][i], q = Geo(standIn: g)
                q.trace = g.trace
                return Set(lods: [q] + l.map { $0[i] }, dist: b.dist)
            }
            if l[0][1].tris > 0 { wings[k] = Wings(bare: set(0), side: [set(1), set(2)]) }
        }
    }
    /// Near body and mirrors share one store, even when the body is drawn in groups.
    static func split(_ g: Geo) -> [Geo] {
        let l = apart(g, order(g)), b = l[0]
        b.group()
        if !b.groups.isEmpty {
            g.groups = b.groups
            for m in l.dropFirst() where !m.opaque.isEmpty {
                g.groups.append(Geo.Group(r: m.opaque, c: m.center, rad: m.radius, axis: .zero, cut: 2))
            }
        }
        return l
    }
    func change(_ k: Kind, _ l: [Geo]? = nil) {
        guard let w = wings[k] else { return }
        for (i, s) in [w.bare, w.side[0], w.side[1]].enumerated() { s.lods[0].become(l?[i] ?? s.lods[1]) }
    }
    /// reads off the finished models how the mirrors of each kind fold
    func hang() {
        for k in Kind.allCases {
            guard var w = wings[k] else { continue }
            let m = w.side[0].lods[0], ix = Geo.Indices(p: m.ib.contents() + m.io, short: m.short), v = m.corners
            let q = [m.opaque, m.cut, m.blend].joined().map { i -> V3 in
                let p = v[Int(ix[i])]
                return V3(p.px, p.py, p.pz)
            }
            if q.isEmpty { continue }
            w.lo = q.map(\.y).min()!
            w.hi = q.map(\.y).max()!
            w.rim = Chassis.Outline(q.map { V2($0.x, $0.z) }, most: 10).p
            let x1 = q.map(\.x).max()!, z0 = q.map(\.z).min()!, z1 = q.map(\.z).max()!
            // the side of the car beside it, and how far out it may be when it is pressed against it
            let beside = skin(k, [w.lo, w.hi, (w.lo + w.hi) / 2]).filter { $0.y > w.lo - 0.01 && $0.y < w.hi + 0.01 }.map(\.x).max()!,
                body = {
                    let l = (Chassis.Outline.parts[k]?.tall ?? []).filter { $0.lo < w.hi && $0.hi > w.lo }.map(\.o)
                    return l.isEmpty ? [Chassis.Outline.of(k)] : l
                }(), wide = body.map(\.half.x).max()!
            w.hinge = V2(wide - 0.01, 0)
            w.hinge.y = w.hinge.x + z0 - beside + 0.01
            if w.hinge.x + z1 - w.hinge.y > x1 - 0.03 { w.turn = 0 }
            // on a long arm that comes out of the body behind it, it swings round the foot of the arm until it lies along the side
            let foot = w.rim.min { $0.x < $1.x }!
            if z1 - foot.y > 0.3, foot.x < beside {
                w.hinge = foot
                func out(_ a: Float) -> Float {
                    w.turn = a
                    let q = w.pose(true, 1).0
                    return foot.x + w.rim.map { q.act(V3($0.x - foot.x, 0, $0.y - foot.y)).x }.max()!
                }
                w.turn = stride(from: Float(1.5), to: 2.6, by: 0.02).first { out($0) < wide + 0.01 } ?? 2.2
            }
            // at the corner of a bus the side is already round
            while w.push < 0.4
                && w.rim.contains(where: {
                    let (q, t) = w.pose(true, 2), p = q.act(V3($0.x, 0, $0.y)) + t
                    return body.contains { $0.inside(V2(p.x, p.z)) < 0.008 }
                })
            { w.push += 0.004 }
            w.steps = [false, true].map { left in
                (0...(2 * Wings.n)).map { i in
                    let (q, t) = w.pose(left, Float(i) / Float(Wings.n))
                    return Chassis.Outline(
                        w.rim.map {
                            let p = q.act(V3(left ? $0.x : -$0.x, 0, $0.y)) + t
                            return V2(-p.x, p.z)
                        }, most: 12)
                }
            }
            w.reach = w.steps[1].flatMap(\.p).map { dist($0, w.steps[1][0].p[0]) }.max()! + 0.05
            wings[k] = w
        }
    }
}

extension Vehicle {
    // The start of each 120 Hz step, including the speed before a blow. A car woken by it has a shorter list, ending at the same time.
    struct WingStep {
        var p, f, tilt, u: V2
        var y, yaw: Float
        init(_ c: Chassis) {
            p = c.pos
            f = c.fwd
            tilt = V2(c.roll, -c.pitch)
            u = c.vel
            y = c.mid
            yaw = c.yaw
        }
        func speed(_ at: V2) -> V2 {
            let d = at - p
            return u + V2(d.y, -d.x) * yaw
        }
        func travel(_ b: WingStep, _ r: Float) -> Float { dist(p, b.p) + r * dist(f, b.f) + 3 * dist(tilt, b.tilt) }
        func towards(_ b: WingStep, _ t: Float) -> WingStep {
            var a = self
            a.p = mix2(p, b.p, t)
            a.f = norm(mix2(f, b.f, t))
            a.tilt = mix2(tilt, b.tilt, t)
            a.y = mix(y, b.y, t)
            return a
        }
        func at(_ h: Float) -> V2 { p + perp(f) * (h * tilt.x) + f * (h * tilt.y) }
    }
    func before(_ n: Int, _ end: WingStep) -> WingStep { n == 0 || sweep.isEmpty ? end : sweep[max(0, sweep.count - n)] }
    func sweepRoom() {
        let end = WingStep(c)
        swept = 0
        for a in sweep { swept = max(swept, a.travel(end, hl + 0.5)) }
    }
    /// how far the mirrors are folded, left and right: -1 broken off, 0 out, 1 along the side, 2 pressed against it
    func bend(_ to: V2) {
        guard models.wings[kind] != nil else { return }
        if simd_reduce_max(simd_abs(to - fold)) < 0.001 { return }
        fold = to
        shell.unpark()
        hang()
    }
    /// The outlines turn with the door about the same hinge as the drawn mirror. Bus arms stay on the roof.
    func wing(_ i: Int, _ p: V2, _ f: V2) -> (V2, V2) {
        guard !mirrors.isEmpty, kind != .bus, let d = swing, (d.cut.side > 0) == (i == 0) else { return (p, f) }
        let q = d.node.simdOrientation, h = d.cut.hinge, t = h - q.act(h), a = q.act(V3(0, 0, 1)), r = perp(f)
        return (p - r * t.x + f * t.z, f * a.z - r * a.x)
    }
    /// takes the mirrors apart from the body as long as one of them is not where it belongs
    func hang() {
        guard let w = models.wings[kind], !dead else {
            if dead { shell.lodSource = nil }
            mirrors.forEach { $0.removeFromParentNode() }
            mirrors = []
            return
        }
        if swing == nil && simd_reduce_max(simd_abs(fold)) < 0.001 {
            if !mirrors.isEmpty {
                mirrors.forEach { $0.removeFromParentNode() }
                mirrors = []
                shell.lodSource = nil
                models.dress(shell, kind, color)
            }
            return
        }
        if mirrors.isEmpty {
            mirrors = w.side.map {
                let n = models.node($0)
                n.lodSource = models.bodies[kind.rawValue * 2]!.lods[0]
                n.tint = CarModels.colour(color)
                n.seed = shell.seed
                shell.addChildNode(n)
                return n
            }
        }
        if swing == nil && shell.geometry !== w.bare.lods[0] {
            shell.lodSource = models.bodies[kind.rawValue * 2]!.lods[0]
            shell.geometry = w.bare.lods[0]
            shell.lods = Array(zip(w.bare.dist, w.bare.lods.dropFirst()))
        }
        for (i, n) in mirrors.enumerated() {
            n.isHidden = fold[i] < 0
            if n.isHidden { continue }
            (n.simdOrientation, n.simdPosition) = w.pose(i == 0, fold[i])
            if let d = swing, kind != .bus, (d.cut.side > 0) == (i == 0) {
                let q = d.node.simdOrientation, h = d.cut.hinge
                n.simdPosition = h + q.act(n.simdPosition - h)
                n.simdOrientation = q * n.simdOrientation
            }
        }
    }
}

extension Game {
    enum Obstacle { case solid(Solids, Int), body(Chassis.Outline, Vehicle, Int) }
    /// mirrors give way: whatever they come up against folds them back, and they open again behind it
    func brush(_ dt: Float) {
        let eye = scene.cam.pos, shown = clampf(stepLeft / Chassis.h, 0, 1), far = vehicles.reduce(Float(0)) { max($0, $1.swept) }
        for v in vehicles
        where !v.dead && v.kind != .scooter
            && (v.awake || simd_reduce_max(v.fold) > 0 || v.brushed != (City.town?.revision ?? city.roofs.shapes.count))
        {
            guard let w = models.wings[v.kind], simd_distance_squared(V2(eye.x, eye.z), v.pos) < 90 * 90 else { continue }
            // only a parked car whose surroundings do not move is looked at once
            v.brushed = (City.town?.revision ?? city.roofs.shapes.count)
            let end = Vehicle.WingStep(v.c), base = w.lo < 1.12, h = (w.lo + w.hi) / 2
            var to = v.fold
            let p = v.pos, R = v.hl + 0.5 + v.swept
            carList.removeAll(keepingCapacity: true)
            for i in nearby(p, R + far) {
                let q = reach[i], o = around[i], d = R + q.z + o.swept
                if o === v || simd_distance_squared(V2(q.x, q.y), p) >= d * d { continue }
                carList.append(o)
                if !o.awake && v.awake { o.brushed = -1 }
            }
            for i in 0..<2 where v.fold[i] >= 0 {
                let (pos, f) = v.wing(i, end.at(h), end.f), S = w.steps[1 - i], tip = w.steps[1][0].p[0], x = i == 0 ? tip.x : -tip.x,
                    at = pos + perp(f) * x + f * tip.y, radius = w.reach + v.swept + (v.kind == .bus ? len(end.tilt) * 1.5 : 0)
                obstacles.removeAll(keepingCapacity: true)
                func level(_ a: Vehicle.WingStep) -> Float { a.y - a.tilt.x * x - a.tilt.y * w.hinge.y }
                var lo = level(end), hi = lo
                for a in v.sweep {
                    let y = level(a)
                    lo = min(lo, y)
                    hi = max(hi, y)
                }
                lo += w.lo
                hi += w.hi
                if let t = City.town {
                    t.near(at, radius) { s, i in
                        let a = s.span[i]
                        if a.x < hi && a.y > lo { obstacles.append(.solid(s, i)) }
                    }
                } else {
                    city.solids.near(at, radius) { n, q in if base || q.n > 2 && q.R > 3 { obstacles.append(.solid(city.solids, n)) } }
                    if !base || w.hi > 1.15 {
                        city.roofs.near(at, radius) { n, _ in
                            let s = self.city.roofs.span[n]
                            if s.x < hi && s.y > lo { obstacles.append(.solid(city.roofs, n)) }
                        }
                    }
                }
                for q in carList {
                    let p = Chassis.Outline.parts[q.kind], h = p?.tall.last?.hi ?? min(q.spec.H, 1.6), d = q.hl + radius + q.swept + 0.5
                    if q.y + h < lo || (City.town != nil && q.y > hi) || simd_distance_squared(q.pos, at) > d * d { continue }
                    let o2 = p?.tall.first { q.y + $0.lo < hi && q.y + $0.hi > lo }?.o ?? Chassis.Outline.now(q.c)
                    obstacles.append(.body(o2, q, -1))
                    if let u = self.models.wings[q.kind], q.y + u.lo < hi, q.y + u.hi > lo {
                        for j in 0..<2 where q.fold[j] >= 0 {
                            let m = u.steps[1 - j][Int((q.fold[j] * Float(CarModels.Wings.n)).rounded())]
                            obstacles.append(.body(m, q, j))
                        }
                    }
                }
                obstacles.removeAll { q in
                    switch q {
                    case let .solid(t, j): return t.clear(j, at, radius, perp(f), f, V2(repeating: radius))
                    case let .body(o, b, _):
                        let a = at - b.pos, e = o.half + (radius + b.swept)
                        return abs(simd_dot(a, b.fwd)) > e.y || abs(simd_dot(a, perp(b.fwd))) > e.x
                    }
                }
                let last = S.count - 1, was = v.fold[i]
                let rest = v.calm[i] > 0 ? was : max(0, was - dt * 1.6)
                var n = Int((was * Float(CarModels.Wings.n)).rounded())
                if obstacles.isEmpty {
                    to[i] = rest
                    v.calm[i] = max(0, v.calm[i] - dt)
                    continue
                }
                func hit(_ k: Int, sweep: Bool = false) -> Bool {
                    for q in obstacles {
                        var other: Vehicle?
                        if case let .body(_, b, _) = q { other = b }
                        func meets(_ a: Vehicle.WingStep, _ b: Vehicle.WingStep) -> Bool {
                            let (here, dir) = v.wing(i, a.at(h), a.f)
                            var m = S[k]
                            // On a hill the glass of a bus can be 10 cm further out than the middle of the arm.
                            if v.kind == .bus && simd_length_squared(a.tilt) > 0.0004 {
                                let r = a.tilt.x, t = a.tilt.y, c = cos(r), s = sin(r), d = cos(t), u = sin(t)
                                func point(_ z: V2, _ y: Float) -> V2 { V2(z.x * c + y * s, z.y * d + (y * c - z.x * s) * u) - a.tilt * h }
                                m = Chassis.Outline(m.p.map { point($0, w.lo) } + m.p.map { point($0, w.hi) }, most: 24)
                            }
                            touches.removeAll(keepingCapacity: true)
                            switch q {
                            case let .solid(t, j):
                                if !t.span.isEmpty {
                                    let y = level(a)
                                    if t.span[j].x >= y + w.hi || t.span[j].y <= y + w.lo { return false }
                                }
                                t.touch(m, here, dir, j, .zero, &touches)
                            case let .body(o, car, side):
                                let (p, d) = side < 0 ? (b.p, b.f) : car.wing(side, b.p, b.f)
                                city.solids.touch(m, here, dir, o, p, d, City.skin, .zero, &touches)
                            }
                            return touches.contains { $0.deep > City.skin - 0.008 }
                        }
                        let finish = other.map { Vehicle.WingStep($0.c) } ?? end
                        if !sweep || v.swept + (other?.swept ?? 0) == 0 {
                            if meets(end, finish) { return true }
                            if !sweep && shown < 1
                                && meets(v.before(1, end).towards(end, shown), other?.before(1, finish).towards(finish, shown) ?? finish)
                            {
                                return true
                            }
                            continue
                        }
                        let count = max(v.sweep.count, other?.sweep.count ?? 0)
                        var a = v.sweep.first ?? end, b = other?.sweep.first ?? finish
                        for j in (0..<count).reversed() {
                            let next = v.before(j, end), last = other?.before(j, finish) ?? finish
                            let length = a.travel(next, v.hl + 0.5) + (other.map { b.travel(last, $0.hl + 0.5) } ?? 0),
                                steps = min(24, 1 + Int(length / 0.08))
                            for l in (j == count - 1 ? 0 : 1)...steps {
                                let t = Float(l) / Float(steps)
                                if !meets(l == steps ? next : a.towards(next, t), l == steps ? last : b.towards(last, t)) { continue }
                                let point = touches[0].at
                                if simd_length_squared(a.speed(point) - (other == nil ? .zero : b.speed(point))) >= 64 {
                                    to[i] = -1
                                    if case let .body(_, car, side) = q, side >= 0 {
                                        var m = car.fold
                                        m[side] = -1
                                        car.bend(m)
                                    }
                                }
                                return true
                            }
                            a = next
                            b = last
                        }
                    }
                    return false
                }
                // Only the pose that made the trip can take a blow. Springing back is a clearance check.
                if !hit(n, sweep: true) {
                    let open = Int((rest * Float(CarModels.Wings.n)).rounded())
                    if open == n || !hit(open) {
                        to[i] = rest
                        v.calm[i] = max(0, v.calm[i] - dt)
                    } else {
                        v.calm[i] = 0.35
                    }
                    continue
                }
                if to[i] < 0 { continue }
                let from = n
                while n < last {
                    n = min(last, n + 4)
                    if !hit(n) { break }
                }
                while n > from + 1 && !hit(n - 1) { n -= 1 }
                to[i] = Float(n) / Float(CarModels.Wings.n)
                v.calm[i] = 0.35
            }
            v.bend(to)
        }
    }
}

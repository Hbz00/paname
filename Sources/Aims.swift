import Foundation
import simd

/// Where somebody is on the way to: a shop, a café, the bus, the kiosk, or a street further on. The way there leads along the pavements and over the crossings that take them there soonest.
struct Trip {
    var kind: Mind.Errand, name: String, block: Int, a: Float, ref = -1
    // via: crossings still to come, and the side each is entered from
    var via: [(Int, Int)] = []
}

extension Life {
    /// the crossings as a net: point 2l + e is side e of crossing l. How far everything is for somebody at `a` who goes on in this direction, and by which crossing one gets there
    final class Net {
        var link: [Int] = [], block: [Int] = [], a: [Float] = [], cross: [Float] = [], on: [Int: [Int]] = [:]
        var far: [Float] = [], from: [Int] = []
    }
    func weave() -> Net {
        let n = Net()
        for l in links {
            guard let x = l.ways[0], let y = l.ways[1], ways[x.0] != nil, ways[y.0] != nil else { continue }
            for w in [x, y] {
                n.on[w.0, default: []].append(n.link.count)
                n.link.append(l.id)
                n.block.append(w.0)
                n.a.append(w.1)
                n.cross.append(l.w + (l.lit ? 16 : (l.cls >= 2 ? 12 : 4)))
            }
        }
        return n
    }
    private func survey(_ n: Net, _ w: Way, _ a: Float, _ dir: Float) {
        let N = n.link.count
        n.far = [Float](repeating: 1e9, count: N)
        n.from = [Int](repeating: -2, count: N)
        var open = [Bool](repeating: true, count: N)
        for i in n.on[w.block] ?? [] {
            var d = w.gap(a, n.a[i]) * dir
            if d < -1.5 { d += Float(w.N) }
            if w.barred(a, d, dir) { d = 1e8 }
            n.far[i] = max(d, 0)
            n.from[i] = -1
        }
        while true {
            var b = -1, bd: Float = 420
            for i in 0..<N where open[i] && n.far[i] < bd {
                bd = n.far[i]
                b = i
            }
            if b < 0 { return }
            open[b] = false
            let o = b ^ 1
            if bd + n.cross[b] < n.far[o] {
                n.far[o] = bd + n.cross[b]
                n.from[o] = b
            }
            if n.from[b] == o, let x = ways[n.block[b]] {
                for j in n.on[n.block[b]] ?? [] where open[j] {
                    let d = bd + x.walk(n.a[b], n.a[j])
                    if d < n.far[j] {
                        n.far[j] = d
                        n.from[j] = b
                    }
                }
            }
        }
    }
    /// the way to a place, and how long it is
    private func path(_ n: Net, _ w: Way, _ a: Float, _ dir: Float, _ x: Way, _ b: Float) -> (Float, Int)? {
        var best: Float = 400, bi = -2
        if x === w {
            var d = w.gap(a, b) * dir
            if d < 0 { d += Float(w.N) }
            if w.barred(a, d, dir) { d = 1e8 }
            if d < best {
                best = d
                bi = -1
            }
        }
        for i in n.on[x.block] ?? [] where n.far[i] < 1e8 && n.from[i] == i ^ 1 {
            let d = n.far[i] + x.walk(n.a[i], b)
            if d < best {
                best = d
                bi = i
            }
        }
        return bi == -2 ? nil : (best, bi)
    }
    private func trail(_ n: Net, _ i: Int) -> [(Int, Int)] {
        var v: [(Int, Int)] = [], k = i
        while k >= 0 && v.count < 12 {
            let f = n.from[k]
            if f == k ^ 1 { v.append((n.link[f], f & 1)) }
            k = f
        }
        return v.reversed()
    }

    /// chooses somewhere to go. `out`: somebody who has just left a shop does not go back in
    func aim(_ m: Mind, group: Int = 0, but: Int = -1) {
        m.trip = nil
        guard let w = m.way, g.nearBlocks.count > 0 else { return }
        if net == nil { net = weave() }
        let n = net!
        survey(n, w, m.a, m.dir)
        let h = g.sky.hour, day = Life.trade(h), r = rng.f(), all = order
        if all.isEmpty { return }
        var best: Trip? = nil, bs: Float = 0
        func offer(_ t: Trip, _ x: Way, _ b: Float, _ least: Float, _ good: Float) {
            guard let (d, i) = path(n, w, m.a, m.dir, x, b), d > least, d < 330 else { return }
            let s = rng.r(0.3, 1) / (1 + abs(d - good) / 90)
            if s > bs {
                bs = s
                var t = t
                t.via = i < 0 ? [] : trail(n, i)
                best = t
            }
        }
        let shop: Float = day && group == 0 ? 0.44 : 0,
            cafe: Float = group < 2 && (h > 7 || h < 0.8) && g.rain < 0.2 ? (day ? 0.17 : 0.24) : 0,
            bus: Float = group == 0 && (h > 5.5 || h < 1) ? 0.07 : 0, kiosk: Float = day && group == 0 ? 0.05 : 0
        if r < shop {
            for _ in 0..<14 {
                let x = all[rng.i(all.count)]
                if x.doors.isEmpty { continue }
                let k = x.doors[rng.i(x.doors.count)]
                if k.1 != but && !busy(k.1) && trades(k.1, 0.5) {
                    offer(Trip(kind: .door, name: "a shop", block: x.block, a: k.0, ref: k.1), x, k.0, 16, 90)
                }
            }
        } else if r < shop + cafe {
            for _ in 0..<10 {
                let i = rng.i(g.city.cafes.count), T = g.city.cafes[i], q = T.mid + T.out * 2.75
                if dist(T.mid, g.player.pos) > 190 { continue }
                for x in all where dist(g.city.blocks[x.block].center, T.mid) < 120 {
                    if let (b, u) = x.project(q), abs(u) < 3.5, dist(x.at(b, u), q) < 1 {
                        offer(Trip(kind: .seat, name: "a café", block: x.block, a: b, ref: i), x, b, 14, 70)
                    }
                }
            }
        } else if r < shop + cafe + bus {
            for (i, s) in errands.halts.enumerated() where dist(s.p, g.player.pos) < 200 {
                for x in all where dist(g.city.blocks[x.block].center, s.p) < 130 {
                    if let (b, u) = x.project(s.p), abs(u) < 5, dist(x.at(b, u), s.p) < 1.5 {
                        offer(Trip(kind: .bus, name: "the bus", block: x.block, a: b, ref: i), x, b, 12, 90)
                    }
                }
            }
        } else if r < shop + cafe + bus + kiosk {
            for x in all { for s in x.stalls { offer(Trip(kind: .stall, name: "the kiosk", block: x.block, a: s.0), x, s.0, 10, 90) } }
        }
        // somewhere further on: the far end of what is known of the town
        if best == nil {
            for _ in 0..<12 {
                let x = all[rng.i(all.count)], b = rng.f() * Float(x.N), q = x.p[Int(b)], e = dist(q, g.player.pos)
                if e < 95 && rng.chance(0.8) { continue }
                offer(Trip(kind: .none, name: "further on", block: x.block, a: b), x, b, 60, 260)
            }
            if let t = best, let x = ways[t.block], let e = g.city.roads.nearestEdge(x.at(t.a, x.kerb[Int(t.a) % x.N])) {
                best!.name = g.city.roads.edges[e.0].name.isEmpty ? "a street further on" : g.city.roads.edges[e.0].name
            }
        }
        m.trip = best
        if best != nil { head(m) }
    }

    /// is this shop open, and will it be for so many hours more? Behind other doors people live, or nobody can look
    func trades(_ k: Int, _ more: Float = 0) -> Bool {
        let D = g.city.doors[k], h = g.sky.hour
        return !D.real && !district || [h, h + 24].contains { $0 >= D.times.from && $0 < D.times.to - more }
    }
    /// the shop has shut while they were on the way there: they walk on
    private func shut(_ m: Mind) {
        m.errand = .none
        m.trip = nil
        m.door = -1
        m.thru = false
        m.halts = false
        m.route = []
        m.legs = []
        m.done = nil
        m.mode = .way
    }

    /// the next place to make for on this pavement
    private func mark(_ m: Mind) -> Float? {
        guard let t = m.trip, let w = m.way else { return nil }
        if let v = t.via.first {
            guard let x = links[v.0].ways[v.1], x.0 == w.block else { return nil }
            return x.1
        }
        return t.block == w.block ? t.a : nil
    }
    /// after a crossing: turns the way that leads there
    func head(_ m: Mind, turn: Bool = false) {
        guard let b = mark(m), let w = m.way else { return }
        if turn {
            let d = w.gap(m.a, b)
            if abs(d) > 1.5 {
                let s: Float = d >= 0 ? 1 : -1
                m.dir = w.barred(m.a, abs(d), s) ? -s : s
            }
        }
    }
    /// ten times a second on the pavement: is the place reached, or the crossing that leads there? True if there is something to do about it at once
    func pursue(_ p: Ped, _ m: Mind) {
        guard m.errand == .none, m.link == nil, let w = m.way else { return }
        guard let t = m.trip else {
            m.idle += 0.1
            if m.idle > 0.4 {
                m.idle = 0
                aim(m, group: m.led ? 1 : 0)
            }
            return
        }
        guard let b = mark(m) else {
            m.trip = nil
            return
        }
        let d = w.gap(m.a, b) * m.dir
        if let v = t.via.first {
            let l = links[v.0]
            if d < 11 && d > -3 && m.lapse == nil {
                m.link = l
                m.end = v.1
                m.goalA = b
                m.route = []
                m.done = nil
                m.trip!.via.removeFirst()
            }
            return
        }
        if d < -3 && d > -9 {
            m.trip = nil
            return
        }
        if d > 45 || d < 0.5 && t.kind != .none { return }
        switch t.kind {
        case .door:
            let D = g.city.doors[t.ref]
            if busy(t.ref) || !trades(t.ref, 0.5) {
                m.trip = nil
                return
            }
            m.errand = .door
            m.begin = { [unowned self, weak m] in if let m, !self.trades(t.ref, 0.25) { self.shut(m) } }
            m.goalA = b
            m.door = t.ref
            m.route = [D.p + D.out * 1.50, D.p + D.out * 0.30, D.p - D.out * D.deep]
            if let p = D.browse { m.route.append(p) }
            m.done = { [unowned self] p in
                self.did["went into a shop", default: 0] += 1
                self.browse(p, (b, t.ref))
            }
        case .bus:
            if let q = errands.queue(w, m) {
                m.errand = .bus
                m.goalA = q.0
                m.goal = q.1
                m.face = q.2
                m.rest = rng.r(120, 260)
                m.part = rng.i(3)
            } else if d < 4 {
                m.trip = nil
            }
        case .stall:
            if let k = w.stalls.first(where: { abs(w.gap($0.0, b)) < 1 }) {
                m.errand = .stall
                m.goalA = k.0
                m.goal = k.1 + perp(headingVec(k.2)) * rng.r(-0.7, 0.7)
                m.face = k.2 + .pi
                m.rest = rng.r(8, 20)
            } else {
                m.trip = nil
            }
        case .seat: if d < 3.5 { m.trip = nil }  // the café itself calls them over before that, if there is a free table
        default:
            if d < 2.5 {
                did["came to the street they meant", default: 0] += 1
                m.trip = nil
            }
        }
    }
}

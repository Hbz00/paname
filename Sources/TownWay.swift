import Foundation
import simd

/// The way to the mark the player has set on the map of the large town. It is looked for on another thread; until it is found the map shows the mark alone, never a straight line through houses.
/// While the player moves, the way found last is shortened from its beginning, and a new one is looked for when the player has left it or gone on far enough.
final class TownLead {
    enum Answer { case looking, none, way([V2]) }
    private let queue = DispatchQueue(label: "lead", qos: .userInitiated), lock = NSLock(), finder: TownGraph.Finder
    private var goal: V2?, from = V2(0, 0), found: [V2]?, none = false, busy = false
    private(set) var searches = 0, slowest = 0.0
    init(_ g: TownGraph) { finder = TownGraph.Finder(g) }

    func ask(_ p: V2, _ to: V2) -> Answer {
        lock.lock()
        defer { lock.unlock() }
        if goal != to {
            goal = to
            found = nil
            none = false
        }
        let rest = found.flatMap { TownLead.rest($0, p) }
        if !busy && (!none && rest == nil || dist(from, p) > (none ? 60 : 12)) { look(p, to) }
        return none ? .none : (rest.map { .way($0) } ?? .looking)
    }
    /// with the rules for cars, as on the small map; where no car gets, a way on foot
    private func look(_ p: V2, _ to: V2) {
        busy = true
        from = p
        searches += 1
        queue.async { [self] in
            let t = DispatchTime.now().uptimeNanoseconds,
                w = (finder.way(p, to) ?? finder.way(p, to, cars: false)).map { TownLead.thin($0, 0.5) }
            lock.lock()
            busy = false
            slowest = max(slowest, Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
            if goal == to {
                found = w
                none = w == nil
            } else {
                found = nil
            }
            lock.unlock()
        }
    }

    /// what is left of a way for somebody at p; nil when p is no longer near it
    static func rest(_ w: [V2], _ p: V2) -> [V2]? {
        if w.count < 2 { return nil }
        var best = 0, bd = Float.infinity, gone: Float = 0
        for i in 0..<(w.count - 1) {
            let d = dist(closestOnSeg(w[i], w[i + 1], p).0, p)
            if d < bd - 0.01 {
                bd = d
                best = i
            }
            gone += dist(w[i], w[i + 1])
            if gone > 400 && bd < 30 { break }
        }
        return bd > 30 ? nil : [p] + w[(best + 1)...]
    }
    /// leaves out points that lie on the line between their neighbours, give or take `off` metres
    static func thin(_ w: [V2], _ off: Float) -> [V2] {
        if w.count < 3 { return w }
        var keep = [Bool](repeating: false, count: w.count), st = [(0, w.count - 1)]
        keep[0] = true
        keep[w.count - 1] = true
        while let (a, b) = st.popLast() {
            var far = off, k = -1
            if b - a > 1 {
                for i in (a + 1)..<b {
                    let d = dist(closestOnSeg(w[a], w[b], w[i]).0, w[i])
                    if d > far {
                        far = d
                        k = i
                    }
                }
            }
            if k > 0 {
                keep[k] = true
                st.append((a, k))
                st.append((k, b))
            }
        }
        return zip(w, keep).filter { $0.1 }.map { $0.0 }
    }
    /// no more than `n` points, for drawing on the map
    static func thin(_ w: [V2], to n: Int) -> [V2] {
        var o: Float = 1, q = w
        while q.count > n {
            q = thin(w, o)
            o *= 1.6
        }
        return q
    }
}

extension Town {
    /// where a mark on the map really goes: into the town, onto the nearest street, so that one can get there
    func markable(_ p: V2) -> V2 {
        let (a, b) = box, q = simd_clamp(p, a + 12, b - 12)
        return (graph.nearest(q, cars: true, reach: 40) ?? graph.nearest(q, reach: 40))?.1 ?? q
    }
}

extension Missions {
    /// a mark set on the large map
    func mark(_ p: V2) {
        if g.errands?.current != nil || target != nil { return }
        let w = City.town?.markable(p) ?? p
        waypoint = w
        if City.town == nil {
            route = [g.player.pos] + g.city.roads.route(g.player.pos, w) + [w]
        } else {
            route = []
            routeT = 0
            navigate(0)
        }
    }
    /// the mark and the way to it. In the large town this runs without any mission, and also while the map is open
    func navigate(_ dt: Float) {
        if let jobs = g.errands, jobs.current != nil { return jobs.navigate() }
        if let w = waypoint, dist(w, g.player.pos) < 18 { waypoint = nil }
        routeT -= dt
        guard let t = City.town else {
            if routeT < 0 {
                routeT = 0.7
                if let t = gps { route = [g.player.pos] + g.city.roads.route(g.player.pos, t).dropFirst(0) + [t] } else { route = [] }
            }
            return
        }
        guard let goal else {
            asked = nil
            if !route.isEmpty { route = [] }
            nowhere = false
            return
        }
        let jump = asked.map { dist($0, goal) } ?? .infinity
        if jump > (target == nil ? 0 : 25) { asked = goal }
        let w = asked!
        if routeT > 0 && !route.isEmpty && jump < 80 { return }
        routeT = 0.25
        switch t.lead.ask(g.player.pos, w) {
        case .looking:
            if jump > 80 { route = [] }
            nowhere = false
        case .none:
            route = []
            nowhere = true
        case .way(let q):
            route = q
            nowhere = false
        }
    }
}

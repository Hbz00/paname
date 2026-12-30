import Foundation
import simd

/// The ground plan of a covered walk behind open arches: one can go in between the piers and along the shops at its back.
/// `FrontPart.arcade` draws the same passage.
struct CoveredWalk {
    static let depth: Float = 3.4, thick: Float = 0.62
    /// One bay: from where to where along the front, how high its floor is at either end, and its opening.
    struct Bay {
        var from: Float, to: Float, y: V2, open: ClosedRange<Float>
        /// the first or last one of an unbroken row
        var first = false, last = false
        var middle: Float { (open.lowerBound + open.upperBound) / 2 }
    }
    let house: Int, bays: [Bay], onward: (FrontPlan.Onward, FrontPlan.Onward)
    private(set) var run: FrontRun
    /// a copy for the next square, into which the house reaches
    private(set) var copy = false
    /// Where two walks meet at a corner, the one that ends there keeps the square they share.
    var back: ClosedRange<Float> {
        let a = onward.0 == .corner ? Self.depth : 0
        return a...max(a, onward.1 == .corner ? run.W - Self.depth : run.W)
    }

    init?(_ house: Int, _ run: FrontRun, _ plan: FrontPlan) {
        guard let row = plan.observed?.row(0), row.window == .arcade else { return nil }
        let all = plan.items.filter { $0.kind == .window }.sorted { $0.s < $1.s }
        if all.isEmpty { return nil }
        self.house = house
        self.run = run
        onward = plan.onward
        let open = (plan.onward.0 != .ends, plan.onward.1 != .ends)
        bays = all.indices.map { k in
            let i = all[k], half = i.w / 2, up = i.foot + (row.sill ?? 0)
            func near(_ j: Int) -> FrontPlan.Item? {
                all.indices.contains(j) && abs(all[j].s - i.s) < i.w + 4.5 ? all[j] : nil
            }
            let l = near(k - 1), r = near(k + 1), a = k == 0 && open.0, b = k == all.count - 1 && open.1
            return Bay(
                from: l.map { ($0.s + i.s) / 2 } ?? (a ? 0 : max(0.05, i.s - half - 0.8)),
                to: r.map { ($0.s + i.s) / 2 } ?? (b ? run.W : min(run.W - 0.05, i.s + half + 0.8)),
                y: V2(up + ((l?.foot ?? i.foot) - i.foot) / 2, up + ((r?.foot ?? i.foot) - i.foot) / 2), open: i.s - half...i.s + half,
                first: l == nil && !a, last: r == nil && !b)
        }
    }

    /// the same walk as seen from the corner of another square
    func moved(_ d: V2) -> CoveredWalk {
        var w = self
        w.run.p = run.p.map { $0 + d }
        w.copy = true
        return w
    }

    /// height of the floor at a place, nil outside the passage
    func floor(_ p: V2) -> Float? {
        for b in bays {
            let a = run.at(b.from), e = run.at(b.to) - a, l = simd_length(e)
            if l < 0.1 { continue }
            let u = e / l, s = simd_dot(p - a, u), z = -simd_dot(p - a, perp(u))
            if s >= -0.02 && s <= l + 0.02 && z <= 0.02 && z >= -Self.depth - 0.05 { return mix(b.y.x, b.y.y, clampf(s / l, 0, 1)) }
        }
        return nil
    }

    /// the walls one meets here in place of the straight one along the street
    func walls(_ g: TileGround, _ top: Float) {
        func solid(_ a: V2, _ b: V2) { if dist(a, b) > 0.02 { g.wall(a, b, top) } }
        /// a straight stretch at a depth, following the corners of the front
        func along(_ a: Float, _ b: Float, _ z: Float, _ f: (V2, V2) -> Void) {
            let s = [a] + run.s.filter { $0 > a + 0.01 && $0 < b - 0.01 } + [b]
            for (p, q) in zip(s, s.dropFirst()) where q - p > 0.01 { f(run.at(p, z), run.at(q, z)) }
        }
        let back = -Self.depth, room = self.back
        var last: Float = 0
        for b in bays {
            if b.first {
                along(last, b.from, 0, solid)
                solid(run.at(b.from), run.at(b.from, back))
            }
            let (s, e) = (max(b.from, room.lowerBound), min(b.to, room.upperBound))
            if e - s > 0.02 { along(s, e, back, solid) }
            // the piers left and right of the opening, half of each belongs to this bay
            for (p, q) in [(b.from, b.open.lowerBound), (b.open.upperBound, b.to)] where q - p > 0.02 {
                let line = { (a: V2, b: V2) in g.line(a, b, top) }
                along(p, q, 0, line)
                along(p, q, -Self.thick, line)
            }
            for s in [b.open.lowerBound, b.open.upperBound] { g.line(run.at(s), run.at(s, -Self.thick), top) }
            if b.last {
                solid(run.at(b.to, back), run.at(b.to))
                last = b.to
            }
        }
        if onward.1 == .ends { along(last, run.W, 0, solid) }
    }

    /// shortens a wall between two houses that would shut the way from one walk into the next
    func clear(_ a: inout V2, _ b: inout V2) {
        for (p, on) in [(run.p[0], onward.0), (run.p.last!, onward.1)] where on == .straight && dist(a, b) > Self.depth + 0.2 {
            let d = norm(b - a) * (Self.depth + 0.02)
            if dist(a, p) < 0.05 { a += d }
            if dist(b, p) < 0.05 { b -= d }
        }
    }

    static func of(_ t: PlanTile, _ lay: TownLay) -> [CoveredWalk] {
        var out: [CoveredWalk] = []
        for h in t.houses where h.fronts.values.contains(where: { FrontSurvey.book[$0].rows[0]?.window == .arcade }) {
            TownFront.layouts(
                h, { V2(Float($0.x - t.lo.x), Float($0.y - t.lo.y)) / 1000 }, V2(Float(t.x), Float(t.z)) * 256,
                { TownFront.ground($0, lay, t) }, { _ in (0, 0) }
            ) { _, plan, _, _, _ in
                if let w = CoveredWalk(h.id, plan.run, plan) { out.append(w) }
            }
        }
        return out
    }
}

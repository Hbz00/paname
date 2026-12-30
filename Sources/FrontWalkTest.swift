import Foundation
import simd

/// town cover: into every covered walk through every arch, along the shops to the other end, and against the piers.
extension SelfTest {
    static func cover(_ t: Town) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        let walks = t.passages, skyline = Horizon()
        var bays = 0, entered = 0, shut = 0, sights = 0, piers = 0, through = 0, long = 0, passed = 0, low: Float = 0, step: Float = 0,
            wrong = Trouble(), lowest = ""
        func inside() -> Float? { t.lay(g.player.pos).flatMap { $0.0.covered($0.1) } }
        var aim = V2(0, 0), fallen = false
        func start(_ p: V2, _ towards: V2) {
            aim = towards
            g.player.tumble = nil
            g.player.downT = 0
            put(p, 0)
            g.peds.forEach { g.removePed($0) }
            g.peds.removeAll()
            for v in g.vehicles { g.removeCar(v) }
            g.player.pos = p
            g.player.y = t.stand(p, .infinity)
            g.player.velocity = .zero
            g.yaw = headingOf(towards - p)
            g.sinceMouse = 9
        }
        /// how far the feet are off the floor once she stands there
        func feet() {
            guard let f = inside(), abs(g.player.y - f) > low else { return }
            low = abs(g.player.y - f)
            lowest = String(format: "%.2f,%.2f feet %.2f floor %.2f", g.player.pos.x, g.player.pos.y, g.player.y, f)
        }
        func go(_ s: Float, until: () -> Bool = { false }) {
            var y = g.player.y
            sim(s, [13], until: until) {
                g.popT = 99
                // she looks where she wants to go, whatever the camera does between the walls
                if dist(aim, g.player.pos) > 0.3 { g.yaw = headingOf(aim - g.player.pos) }
                g.sinceMouse = 0
                step = max(step, abs(g.player.y - y))
                fallen = g.player.tumble != nil
                y = g.player.y
            }
        }
        for (n, (o, w)) in walks.enumerated() {
            for (k, b) in w.bays.enumerated() {
                let x = (b.open.lowerBound + b.open.upperBound) / 2, back = o + w.run.at(x, -CoveredWalk.depth)
                bays += 1
                start(o + w.run.at(x, 1.6), back)
                go(3) { dist(g.player.pos, back) < 0.9 }
                if inside() != nil && dist(g.player.pos, back) < 0.95 {
                    entered += 1
                } else {
                    let p = g.player.pos, q = o + w.run.at(x)
                    wrong.add(q, "not in")
                    log(
                        String(format: "   arch %.2f,%.2f: stopped at %.2f,%.2f, %.2f off the front; ", q.x, q.y, p.x, p.y, dist(p, q))
                            + t.walls(p, 0.6))
                }
                // on through the wall of the shop?
                go(0.7)
                feet()
                if inside() != nil { shut += 1 } else { wrong.add(o + w.run.at(x), "through the back") }
                // Whoever stands under the arches sees the street, unless a house stands right opposite.
                let p = o + w.run.at(b.middle, -2), eye = v3(p, t.stand(p, .infinity) + 1.6), R = g.renderer
                skyline.update(R.pieces, bays, R.rel(eye), { _, _ in true })
                let lost = [Float(9), 18, 30].contains { d in
                    let q = o + w.run.at(b.middle, d)
                    return g.city.raycast(o + w.run.at(b.middle, 0.8), q, y0: eye.y, y1: eye.y) > 0.985
                        && skyline.hides(R.rel(eye), R.rel(v3(q, eye.y)), 0.3)
                }
                if lost { wrong.add(p, "street hidden") } else { sights += 1 }
                if n < 2 && k == 1 { shot("cover-\(n)") }
                if k > 0 && w.bays[k - 1].to > b.from - 0.01 && b.open.lowerBound - w.bays[k - 1].open.upperBound > 0.75 {
                    piers += 1
                    let q = (b.open.lowerBound + w.bays[k - 1].open.upperBound) / 2
                    start(o + w.run.at(q, 1.4), o + w.run.at(q, -2))
                    go(1)
                    if simd_dot(g.player.pos - o - w.run.at(q), -perp(w.run.dir(w.run.piece(q)))) < 0.1 {
                        wrong.add(o + w.run.at(q), "through a pier")
                    } else {
                        passed += 1
                    }
                }
            }
            // From one end to the other, from bay to bay as far as they belong together.
            for (a, e) in zip(w.bays, w.bays.dropFirst()) where a.to > e.from - 0.01 {
                long += 1
                let from = o + w.run.at(a.middle, -2.2), to = o + w.run.at(e.middle, -2.2)
                start(from, to)
                go(dist(from, to) / 1.2 + 2) { dist(g.player.pos, to) < 0.6 }
                if dist(g.player.pos, to) < 0.65 {
                    through += 1
                } else {
                    wrong.add(g.player.pos, "stopped on the way")
                    log(
                        String(
                            format: "   from %.2f,%.2f to %.2f,%.2f: stopped at %.2f,%.2f; ", from.x, from.y, to.x, to.y, g.player.pos.x,
                            g.player.pos.y) + t.walls(g.player.pos, 0.6))
                }
            }
            for b in w.bays {
                let p = o + w.run.at(b.middle, 0.35), q = o + w.run.at(b.middle, -0.1), d = t.stand(q, .infinity) - t.stand(p, .infinity)
                if abs(d) > 0.10 { log(String(format: "   a step of %.0f cm at %.2f,%.2f", d * 100, p.x, p.y)) }
            }
        }
        // Past the ends of the fronts, round the corners and into the next house.
        for (o, w) in walks where w.onward.1 != .ends {
            guard let b = w.bays.last else { continue }
            let q = o + w.run.at(w.run.W, w.onward.1 == .corner ? -2.6 : -2), a = o + w.run.at(b.middle, -2)
            guard
                let (o2, w2) = walks.first(where: { v in
                    dist(v.0 + v.1.run.p[0], o + w.run.p.last!) < 0.3
                }), let b2 = w2.bays.first
            else { continue }
            let to = o2 + w2.run.at(b2.middle, -2)
            long += 1
            start(a, q)
            go(6) { dist(g.player.pos, q) < 0.7 }
            aim = to
            go(6) { dist(g.player.pos, to) < 0.7 }
            if dist(g.player.pos, to) < 0.75 {
                through += 1
            } else {
                wrong.add(g.player.pos, "stopped on the way")
                log(
                    String(format: "   from %.2f,%.2f by %.2f,%.2f to %.2f,%.2f: stopped; ", a.x, a.y, q.x, q.y, to.x, to.y)
                        + t.walls(g.player.pos, 0.6))
            }
        }
        check(bays > 0 && entered == bays, "\(entered) of \(bays) arches of \(walks.count) covered walks let one in")
        check(shut == bays, "the shops at the back hold in \(shut) of \(bays) bays")
        check(sights == bays, "the street is in sight from \(sights) of \(bays) arches")
        check(piers == passed, "\(passed) of \(piers) piers stand firm")
        check(long > 0 && through == long, "\(through) of \(long) ways from arch to arch are free")
        check(low < 0.06, String(format: "feet at most %.1f cm off the floor, largest step %.0f cm", low * 100, step * 100) + " " + lowest)
        if !wrong.n.isEmpty { log("   " + wrong.text(20)) }
    }
}

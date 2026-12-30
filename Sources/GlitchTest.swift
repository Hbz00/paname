import Metal
import simd
import Foundation
import AppKit

/// Looks for faults a still picture never shows: colour ghosts while the camera turns fast, and holes in the ground anywhere in the city.
extension SelfTest {
    /// `name,x,z,yaw,hour,rain,degrees a second,metres a second;…` : every picture of the turn is drawn, the last three are kept, and the same view standing still beside them
    static func turn(_ a: String) {
        begin()
        g.missions.lines = []
        noHud = true
        g.player.fig.node.isHidden = true
        for q in a.split(separator: ";") {
            let f = q.split(separator: ",").map(String.init), v = f.dropFirst().map { Float($0) ?? 0 }
            g.sky.hour = v[3]
            g.fixedRain = v[4]
            g.sky.stale = true
            put(V2(v[0], v[1]), v[2])
            sim(1.2)
            var p = V2(v[0], v[1]), yaw = v[2]
            func aim() {
                let e = v3(p, City.ground(p) + 1.75)
                g.scene.cam.pos = e
                g.scene.cam.look = e + v3(headingVec(yaw), -0.06) * 10
                g.scene.cam.fieldOfView = 62
                g.camPos = e
                g.atmosphere(1 / 60)
            }
            aim()
            g.scene.cut = true
            r.resize(big, big * 5 / 8, sharp)
            r.save(g.scene, time: g.time, hud: nil, to: out + "/\(f[0])_start.jpg", frames: 30)
            let n = 24
            for k in 0..<n {
                yaw += v[5] * .pi / 180 / 60
                p += headingVec(v[2]) * (v.count > 6 ? v[6] : 0) / 60
                g.time += 1 / 60
                aim()
                r.save(g.scene, time: g.time, hud: nil, to: out + (k >= n - 3 ? "/\(f[0])_\(k - n + 3).jpg" : "/tmp.jpg"), frames: 1)
            }
            r.save(g.scene, time: g.time, hud: nil, to: out + "/\(f[0])_still.jpg", frames: 30)
        }
        try? FileManager.default.removeItem(atPath: out + "/tmp.jpg")
    }

    // MARK: holes in the ground
    struct Soup { var a: V3, b: V3, c: V3 }
    static var soup: [Soup] = [], soupLock = NSLock()
    /// from now on every piece of ground the city builds is noted: triangles that face up, as they are drawn
    static func listen() {
        soup = []
        City.tap = { m in
            var o: [Soup] = []
            for t in M.allCases where t != .water {
                let x = m.idx[t.rawValue]
                var i = 0
                while i + 2 < x.count {
                    func p(_ k: Int) -> V3 {
                        let q = m.v[Int(x[i + k])]
                        return V3(q.px, q.py, q.pz)
                    }
                    let a = p(0), b = p(1), c = p(2), n = simd_cross(b - a, c - a)
                    if n.y > 0.5 * simd_length(n) { o.append(Soup(a: a, b: b, c: c)) }
                    i += 3
                }
            }
            soupLock.lock()
            soup += o
            soupLock.unlock()
        }
    }
    /// lays a grid of points, 40 cm apart, over the whole city and looks for places on streets and pavements with nothing underfoot
    static func holes() {
        let lost = g.city.lostSides()
        check(lost.isEmpty, "every side of a block has its street: \(lost.prefix(5).joined(separator: "; "))")
        City.tap = nil
        let c: City = g.city, N: [V2] = c.roads.nodes.map { $0.p }, h: Float = 0.4,
            lo = V2(N.map { $0.x }.min()! - 8, N.map { $0.y }.min()! - 8), hi = V2(N.map { $0.x }.max()! + 8, N.map { $0.y }.max()! + 8),
            w: Int = Int((hi.x - lo.x) / h) + 1, d: Int = Int((hi.y - lo.y) / h) + 1
        var hit = [Bool](repeating: false, count: w * d), want = [UInt8](repeating: 0, count: w * d)
        func at(_ i: Int, _ j: Int) -> V2 { lo + V2(Float(i) + 0.5, Float(j) + 0.5) * h }
        for t in soup {
            let a = V2(t.a.x, t.a.z), b = V2(t.b.x, t.b.z), e = V2(t.c.x, t.c.z), den = cross2(b - a, e - a)
            if abs(den) < 1e-7 { continue }
            let i0 = max(0, Int((min(a.x, b.x, e.x) - lo.x) / h - 0.5)), i1 = min(w - 1, Int((max(a.x, b.x, e.x) - lo.x) / h + 0.5)),
                j0 = max(0, Int((min(a.y, b.y, e.y) - lo.y) / h - 0.5)), j1 = min(d - 1, Int((max(a.y, b.y, e.y) - lo.y) / h + 0.5))
            if i0 > i1 || j0 > j1 { continue }
            for j in j0...j1 {
                for i in i0...i1 where !hit[j * w + i] {
                    let q = at(i, j), u = cross2(q - a, e - a) / den, v = cross2(b - a, q - a) / den
                    if u < -1e-4 || v < -1e-4 || u + v > 1.0001 { continue }
                    let y = t.a.y + (t.b.y - t.a.y) * u + (t.c.y - t.a.y) * v - City.ground(q)
                    if y > -0.45 && y < 0.6 { hit[j * w + i] = true }
                }
            }
        }
        // 1 = carriageway, 2 = pavement beside it
        for (n, e) in c.roads.edges.enumerated() where !e.dead {
            let a = c.roads.nodes[e.a].p, b = c.roads.nodes[e.b].p, r = e.w * 0.5 + 2, fs = c.roads.facesOfEdge[n], outer = fs.count == 1,
                side: Float = outer ? (cross2(b - a, polyCentroid(c.roads.pts(c.roads.faces[fs[0]])) - a) > 0 ? 1 : -1) : 1
            let i0 = max(0, Int((min(a.x, b.x) - r - lo.x) / h)), i1 = min(w - 1, Int((max(a.x, b.x) + r - lo.x) / h)),
                j0 = max(0, Int((min(a.y, b.y) - r - lo.y) / h)), j1 = min(d - 1, Int((max(a.y, b.y) + r - lo.y) / h))
            if i0 > i1 || j0 > j1 { continue }
            for j in j0...j1 {
                for i in i0...i1 where want[j * w + i] != 1 {
                    let q = at(i, j), k = dist(q, closestOnSeg(a, b, q).0)
                    if k < e.w * 0.5 - 0.05 {
                        want[j * w + i] = 1
                    } else if k < r && !(outer && cross2(b - a, q - a) * side < 0) {
                        want[j * w + i] = 2
                    }
                }
            }
        }
        var seen = [Bool](repeating: false, count: w * d), found: [(Int, V2, V2, V2, Int)] = []
        for s in 0..<(w * d) where want[s] > 0 && !hit[s] && !seen[s] {
            var st = [s], n = 0, m = V2(0, 0), a = V2(1e9, 1e9), b = V2(-1e9, -1e9), road = 0
            seen[s] = true
            while let k = st.popLast() {
                let i = k % w, j = k / w, q = at(i, j)
                n += 1
                m += q
                a = simd_min(a, q)
                b = simd_max(b, q)
                if want[k] == 1 { road += 1 }
                for (x, y) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let I = i + x, J = j + y
                    if I < 0 || J < 0 || I >= w || J >= d { continue }
                    let z = J * w + I
                    if want[z] > 0 && !hit[z] && !seen[z] {
                        seen[z] = true
                        st.append(z)
                    }
                }
            }
            if n >= 3 { found.append((n, m / Float(n), a, b, road)) }
        }
        found.sort { $0.0 > $1.0 }
        let land = found.filter { f in !c.insideBuilding(f.1) }
        let road = land.filter { $0.4 > 2 }
        log(
            "ground: \(soup.count) pieces, \(want.filter { $0 == 1 }.count) points of road and \(want.filter { $0 == 2 }.count) of pavement looked at"
        )
        for f in land.prefix(40) {
            var bd: Float = 1e9, bn = 0
            for (i, p) in N.enumerated() {
                let q = dist(p, f.1)
                if q < bd {
                    bd = q
                    bn = i
                }
            }
            log(
                String(
                    format: "  hole %.1f m2 (%.1f of it road) at %.1f, %.1f  size %.1f x %.1f  %.0f m from junction %d", Float(f.0) * h * h,
                    Float(f.4) * h * h, f.1.x, f.1.y, f.3.x - f.2.x, f.3.y - f.2.y, bd, bn))
            if ProcessInfo.processInfo.environment["WHY"] != nil {
                for (i, q) in c.roads.faces.enumerated() where polyContains(c.roads.pts(q), f.1) {
                    let (S, sc) = c.sides(i), raw = insetConvex(S, sc.map { Roads.width[$0] * 0.5 })
                    var bend = 0
                    for k in S.indices {
                        let u = S[(k + 1) % S.count] - S[k], v = S[(k + 2) % S.count] - S[(k + 1) % S.count]
                        if cross2(u, v) < -0.5 { bend += 1 }
                    }
                    log(
                        "     face \(i) \(q.kind) corners \(S.count) from \(q.n.count), area \(Int(polyArea(S))) of \(Int(polyArea(c.roads.pts(q)))), bent back at \(bend), inner area \(Int(raw.area)) corners \(raw.p.count) sides \(raw.e)"
                    )
                    if S.count < 12 {
                        log(
                            "     S " + S.map { String(format: "%.0f,%.0f", $0.x, $0.y) }.joined(separator: "  ") + "   raw "
                                + raw.p.map { String(format: "%.0f,%.0f", $0.x, $0.y) }.joined(separator: "  "))
                    }
                }
            }
        }
        var off = 0, asked = 0, rr = RNG(5)
        for _ in 0..<4000 {
            let q = N[Int(rr.r(0, Float(N.count) - 0.01))] + V2(rr.r(-90, 90), rr.r(-90, 90)), s = g.roadSpot(q, lane: Int(rr.r(0, 2))).0
            asked += 1
            let i = Int((s.x - lo.x) / h), j = Int((s.y - lo.y) / h)
            if i < 0 || j < 0 || i >= w || j >= d || !hit[j * w + i] {
                off += 1
                if off < 6 { log(String(format: "  a car would be put on nothing at %.0f, %.0f", s.x, s.y)) }
            }
        }
        check(asked > 0 && off == 0, "every place where a car may appear has ground: \(off) of \(asked) without")
        check(
            road.isEmpty,
            String(format: "no hole in any street: %d found, %.0f m2", road.count, Float(road.reduce(0) { $0 + $1.4 }) * h * h))
        let walk = land.filter { $0.4 <= 2 && Float($0.0) * h * h >= 5 }
        check(
            walk.isEmpty,
            "no hole of 5 m2 or more in the pavements beside them: \(walk.count) found, \(land.count - road.count - walk.count) smaller spots listed above"
        )
        letters()
    }

    // MARK: the sharpness control, against an imagined graphics chip
    static func sharpness() {
        /// `load(t)`: milliseconds a picture would take at the usual sharpness; returns the step over time
        func play(_ secs: Float, _ load: (Float) -> Float) -> (Sharpness, [Int], Int) {
            var s = Sharpness(), t: Float = 0, log: [Int] = [], lost = 0
            let h = Sharpness.scales[Sharpness.home]
            while t < secs {
                let r = s.scale / h, ms = load(t) * (0.35 + 0.65 * r * r), seen = max(ms, min(14.8, ms * 1.25)),
                    raw: Float = ms > 16.6 ? (ms > 33 ? 0.05 : 0.0333) : 0.01667
                if raw > 0.02 { lost += 1 }
                _ = s.next(raw, seen)
                t += raw
                if log.count <= Int(t) { log.append(s.step) }
            }
            return (s, log, lost)
        }
        let H = Sharpness.home
        let a = play(180) { _ in 15.4 }
        check(a.1.allSatisfy { $0 == H }, "an ordinary street keeps full sharpness (steps \(Set(a.1).sorted()), \(a.0.changes) changes)")
        let b = play(120) { $0 > 20 && $0 < 26 ? 21 : 15.4 }
        let back = b.1.enumerated().first { $0.offset > 26 && $0.element == H }?.offset ?? 999
        check(
            back < 40 && b.1.last == H,
            "after a busy moment full sharpness is back within 14 s (after \(back - 26) s, \(b.0.changes) changes)")
        let c = play(300) { _ in 19 }
        check(
            c.0.changes <= 8 && c.1.suffix(60).filter { $0 == H - 2 }.count > 55 && c.1.min()! >= 1,
            "a street that is always too heavy settles where it fits, without going up and down (\(c.0.changes) changes in 5 min, lowest \(Sharpness.scales[c.1.min()!]))"
        )
        for ms: Float in [18, 19, 20, 21.5, 23] {
            let r = play(120) { _ in ms }, late = play(60) { _ in ms }
            check(
                r.2 - late.2 < 60,
                "at \(ms) ms it does not stay where pictures are missed (\(r.2 - late.2) in the second minute, step \(r.1.last!))")
        }
        let slight = play(300) { _ in 17.4 }
        check(
            slight.0.changes <= 8 && slight.1.suffix(60).filter { $0 == H - 1 }.count > 55,
            "a street a little too heavy gives up only the smallest step (\(slight.0.changes) changes in 5 min)")
        let d = play(120) { _ in 9 }
        check(d.1.last == H + 1 && d.0.changes == 1, "a light place gets extra sharpness once (\(d.0.changes) changes)")
        let e = play(120) { _ in 34 }
        check(e.1.last == 0, "only a very heavy place goes to the lowest step (\(Sharpness.scales[e.1.last!]))")
        levels()
    }
    /// The same imagined chip with the choice of quality on top: `load(t)` is what the usual picture costs at Full
    private static func levels() {
        func play(_ secs: Float, _ first: Settings.Quality = .full, _ load: (Float) -> Float) -> (
            q: Settings.Quality, changes: Int, late: Float
        ) {
            var s = Sharpness(), a = AutoQuality(), q = first, t: Float = 0, changes = 0, lost: Float = 0
            while t < secs {
                let r = q.scale(s.scale) / Sharpness.scales[Sharpness.home], ms = load(t) * (0.35 + 0.65 * r * r)
                let raw: Float = ms > 16.6 ? (ms > 33 ? 0.05 : 0.0333) : 0.01667
                if raw > 0.02 && t > secs - 60 { lost += raw }
                _ = s.next(raw, max(ms, min(14.8, ms * 1.25)))
                if let n = a.next(raw, s, q) {
                    q = n
                    changes += 1
                    s.miss = 0
                    s.since = 0
                }
                t += raw
            }
            return (q, changes, lost / 60)
        }
        for (ms, want) in [(Float(12), Settings.Quality.full), (19, .full), (26, .balanced), (31, .fast)] {
            let r = play(300) { _ in ms }
            check(
                r.q == want && r.changes <= 3 && r.late < 0.08,
                "a chip that needs \(ms) ms settles at \(r.q) with \(r.changes) changes, late for \(Int(r.late * 100)) % of the last minute"
            )
        }
        let weak = play(300) { _ in 60 }
        check(weak.q == .fast && weak.changes == 2, "a chip far too weak goes to the lowest level once and stays")
        let busy = play(600) { $0 > 20 && $0 < 60 ? 45 : 11 }
        check(busy.q == .full && busy.late == 0, "another program was busy for a while: Full comes back (\(busy.changes) changes)")
        let strong = play(400, .balanced) { _ in 9 }
        check(strong.q == .full && strong.changes == 1, "a Mac that began too low rises")
    }
}

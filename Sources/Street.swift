import Foundation
import simd
import QuartzCore

/// Boulevard Saint-Germain between Boulevard Saint-Michel and Rue Monge: the stretch that is dressed by hand.
/// Places are given as s metres from the crossroads with Boulevard Saint-Michel and n metres to the right of the middle (south is positive).
enum Street {
    static let a = V2(-128, 120), b = V2(20, 150), d = norm(b - a), r = perp(d), zebras: [Float] = [16.6, 79.3, 138.9]
    static func s(_ p: V2) -> Float { simd_dot(p - a, d) }
    static func n(_ p: V2) -> Float { simd_dot(p - a, r) }
    static func at(_ s: Float, _ n: Float) -> V2 { a + d * s + r * n }
    /// is this stretch of road part of it?
    static func owns(_ c: City, _ i: Int) -> Bool {
        let e = c.roads.edges[i]
        return [e.a, e.b].allSatisfy {
            let p = c.roads.nodes[$0].p
            return abs(n(p)) < 1.5 && s(p) > -1 && s(p) < 152
        }
    }
    static func crossings(_ c: City, _ i: Int) -> [(Float, Int)]? {
        if !owns(c, i) { return nil }
        let e = c.roads.edges[i], p = c.roads.nodes[e.a].p, q = c.roads.nodes[e.b].p, d = norm(q - p)
        return zebras.compactMap { z in
            let k = simd_dot(at(z, 0) - p, d)
            return k > 0 && k < dist(p, q)
                ? (k, z < 90 && z > 40 ? (abs(s(p) - 67) < 2 ? e.a : e.b) : (abs(s(p) - z) < abs(s(q) - z) ? e.a : e.b)) : nil
        }
    }
    /// does this block front the street?
    static func block(_ c: City, _ f: Int) -> Bool {
        c.roads.faces[f].n.filter {
            let p = c.roads.nodes[$0].p
            return abs(n(p)) < 1.5 && s(p) > -1 && s(p) < 152
        }.count >= 2
    }
    static func paving(_ c: City, _ f: Int) -> M? {
        block(c, f) ? (n(polyCentroid(c.roads.pts(c.roads.faces[f]))) < 0 ? .slabs : .foot) : nil
    }
    /// a side of a block that faces the street
    static func side(_ p: V2, _ q: V2) -> Bool { [p, q].allSatisfy { abs(abs(n($0)) - 8.5) < 0.7 && s($0) > 5 && s($0) < 150 } }
}

extension SelfTest {
    /// close-ups of single pieces of street furniture on the hero pavement
    static func pieces(_ what: String) {
        begin()
        g.missions.lines = []
        noHud = true
        g.sky.hour = ProcessInfo.processInfo.environment["HOUR"].flatMap { Float($0) } ?? 11
        g.fixedRain = 0
        g.sky.stale = true
        let c = Street.at(ProcessInfo.processInfo.environment["AT"].flatMap { Float($0) } ?? 47, 11.6),
            on = what.split(separator: ",").map(String.init)
        put(c, 2)
        sim(0.5)
        for q in g.peds { g.removePed(q) }
        g.peds.removeAll()
        g.player.fig.node.isHidden = true
        let all: [(String, () -> Model, V3, Float, Float)] = [
            ("signal", Craft.signal, V3(1.0, 1.9, 2.6), 1.9, 62), ("signal_top", Craft.signal, V3(0.5, 2.5, 1.3), 2.75, 50),
            ("walklight", Craft.walkLight, V3(0.7, 1.7, 1.7), 1.6, 62), ("bollard", Craft.bollard, V3(0.5, 1.2, 1.1), 0.55, 52),
            ("bin", Craft.binModel, V3(0.7, 1.45, 1.3), 0.62, 52), ("grate", Craft.grate, V3(0.8, 1.6, 1.4), 0, 62),
            ("manhole", Craft.manhole, V3(0.3, 1.2, 0.9), 0, 52), ("plate0", { Craft.plate(0) }, V3(0.3, 1.2, 0.9), 0, 52),
            ("plate2", { Craft.plate(2) }, V3(0.3, 1.2, 0.9), 0, 52), ("studs", Craft.studs, V3(0.3, 1.0, 0.8), 0, 52),
            ("drain", Craft.drain, V3(0.5, 0.9, -1.4), 0.08, 45),
            ("name", { Craft.name(0) }, V3(0.2, 0.3, 1.0), 0, 52), ("trolley", Craft.trolley, V3(0.8, 1.4, 1.5), 0.6, 55),
            ("cup", { Craft.scrap(0) }, V3(0.12, 0.25, 0.28), 0.05, 40), ("can", { Craft.scrap(1) }, V3(0.12, 0.25, 0.28), 0.05, 40),
            ("paper", { Craft.scrap(3) }, V3(0.12, 0.25, 0.28), 0.03, 40), ("parasol", Craft.parasol, V3(1.6, 1.5, 2.6), 1.7, 72),
            ("under", Craft.parasol, V3(0.4, 1.3, 1.3), 2.1, 70),
            ("sign", { Craft.sign((3, 2), (7, 2), round: true) }, V3(0.5, 1.7, 2.2), 2.1, 55),
            ("park", { Craft.sign((0, 2), (6, 2)) }, V3(0.5, 1.7, 2.2), 2.1, 55), ("meter", Craft.meter, V3(0.7, 1.7, 1.7), 1.0, 60),
            ("board", { Craft.board(0) }, V3(0.7, 1.4, 1.5), 0.55, 52), ("letters", Craft.letters, V3(0.7, 1.6, 1.5), 0.85, 58),
            ("kiosk", Craft.kiosk, V3(1.9, 1.7, 3.4), 1.7, 66), ("kiosk_close", Craft.kiosk, V3(0.5, 1.65, 2.0), 1.25, 52),
            ("column", Craft.column, V3(1.6, 1.7, 3.2), 2.2, 72), ("bike0", { Craft.bicycle(0) }, V3(1.7, 1.2, 0.9), 0.5, 50),
            ("bike1", { Craft.bicycle(1) }, V3(1.7, 1.2, 0.9), 0.5, 50), ("bike2", { Craft.bicycle(2) }, V3(1.7, 1.2, 0.9), 0.5, 50),
            ("hoop", Craft.hoopModel, V3(1.2, 1.2, 0.8), 0.4, 50), ("barrier", Craft.barrier, V3(1.0, 1.5, 2.2), 0.55, 55),
            ("hydrant", Craft.hydrant, V3(0.55, 0.95, 1.1), 0.42, 48),
            ("cone", Craft.cone, V3(0.5, 1.2, 1.1), 0.3, 48)
        ]
        requireNames(on, all.map { $0.0 })
        for (n, f, o, aim, fov) in all where on.isEmpty || on.contains(n) {
            let t0 = CACurrentMediaTime(), m = f(), ms = (CACurrentMediaTime() - t0) * 1000
            log("\(n): \(m.lods.map { $0.tris }) \(String(format: "%.1f", ms)) ms")
            let q = Node(geometry: m.lods[0])
            q.lods = zip(m.dist, m.lods.dropFirst()).map { ($0, $1) }
            let y = City.ground(c) + g.curbHeight(c)
            q.simdPosition = v3(c, y)
            g.scene.rootNode.addChildNode(q)
            if n == "kiosk" || n == "meter" || n == "letters" {
                func prints(_ q: Geo) -> [Tile] { tiles(q, q.opaque).filter { $0.mat == M.print.rawValue || $0.mat == M.poster.rawValue } }
                let a = prints(m.lods[0]), b = prints(m.lods.last!)
                check(
                    b.count >= (n == "kiosk" ? 144 : 2)
                        && b.allSatisfy { t in
                            a.contains {
                                $0.mat == t.mat && $0.a == t.a && $0.b == t.b && $0.c == t.c && $0.ua == t.ua && $0.ub == t.ub
                                    && $0.uc == t.uc
                            }
                        }, "\(n) keeps its pictures in place")
            }
            g.scene.cam.pos = V3(c.x + o.x, y + o.y, c.y + o.z)
            g.scene.cam.look = V3(c.x, y + aim, c.y)
            g.scene.cam.fieldOfView = fov
            g.camPos = g.scene.cam.pos
            g.atmosphere(0)
            g.scene.cut = true
            shot(n, 40)
            q.removeFromParentNode()
        }
    }
    /// do the paths that traffic takes round corners stay off the kerbs?
    static func corners() {
        let c = g.city, R = c.roads
        var n = 0, bad = 0, worst: [(Float, V2)] = []
        for (ni, nd) in R.nodes.enumerated() where nd.edges.count > 2 {
            for e in nd.edges {
                for b in nd.edges where b != e {
                    let A = R.edges[e], B = R.edges[b]
                    if A.dead || B.dead || (A.oneway && A.b != ni) || (B.oneway && B.a != ni) { continue }
                    for l0 in Driver.offs(A).indices {
                        for l1 in Driver.offs(B).indices {
                            let from = R.other(e, ni),
                                end = Driver.lanePoint(c, e, from: from, R.edgeLen(e) - Driver.sb(c, e, ni) - 1.5, l0),
                                st = Driver.lanePoint(c, b, from: ni, Driver.sb(c, b, ni) + 1.5, l1), i = norm(nd.p - R.nodes[from].p),
                                o = norm(R.nodes[R.other(b, ni)].p - nd.p), den = cross2(i, o)
                            var ctl = (end + st) * 0.5
                            if abs(den) > 0.25 {
                                let t = cross2(st - end, o) / den
                                if t > 0 && t < 60 { ctl = end + i * t }
                            }
                            var m: Float = 99, at = V2(0, 0)
                            for k in 0...20 {
                                let t = Float(k) / 20, p = mix2(mix2(end, ctl, t), mix2(ctl, st, t), t)
                                for r in c.rims where dist(r[0], p) < 260 {
                                    for j in r.indices {
                                        let u = r[j], v = r[(j + 1) % r.count], w = v - u,
                                            q = clampf(simd_dot(p - u, w) / max(simd_dot(w, w), 1e-6), 0, 1),
                                            d = dist(p, u + w * q) * (polyContains(r, p) ? -1 : 1)
                                        if d < m {
                                            m = d
                                            at = p
                                        }
                                    }
                                }
                            }
                            n += 1
                            if m < 0.95 {
                                bad += 1
                                worst.append((m, at))
                            }
                        }
                    }
                }
            }
        }
        check(n > 0 && bad == 0, "corner paths clear the kerb")
        worst.sort { $0.0 < $1.0 }
        log(
            "corner paths \(n), closer than 0.95 m to a kerb \(bad): "
                + worst.prefix(12).map { String(format: "%.2f at (%.0f, %.0f)", $0.0, $0.1.x, $0.1.y) }.joined(separator: ", "))
        let h = worst.filter {
            dist($0.1, Street.a) < 45 || dist($0.1, Street.b) < 45 || abs(Street.n($0.1)) < 25 && Street.s($0.1) > 0 && Street.s($0.1) < 160
        }
        log(
            "in the street \(h.count): "
                + h.prefix(10).map { String(format: "%.2f at (%.1f, %.1f)", $0.0, Street.s($0.1), Street.n($0.1)) }.joined(separator: ", "))
    }
    /// prints the layout of the hand-dressed street and takes a picture from above
    static func plan() {
        let c = g.city, R = c.roads, d = norm(Street.b - Street.a), n = perp(d)
        func st(_ p: V2) -> String { String(format: "(%.1f, %.1f)", simd_dot(p - Street.a, d), simd_dot(p - Street.a, n)) }
        func near(_ p: V2) -> Bool {
            let q = p - Street.a, s = simd_dot(q, d), o = simd_dot(q, n)
            return s > -45 && s < dist(Street.a, Street.b) + 45 && abs(o) < 40
        }
        for (i, e) in R.edges.enumerated() where !e.dead && (near(R.nodes[e.a].p) || near(R.nodes[e.b].p)) {
            log(
                "edge \(i) \(e.name) cls \(e.cls) \(e.a)\(st(R.nodes[e.a].p)) -> \(e.b)\(st(R.nodes[e.b].p)) len \(R.edgeLen(i)) setback \(c.setback[i]) lights \(R.nodes[e.a].lights) \(R.nodes[e.b].lights)"
            )
        }
        for (i, b) in c.blocks.enumerated() where b.curb.contains(where: near) {
            log(
                "block \(i) face \(b.face) style \(b.style) kind \(b.kind)\n  kerb \(b.curb.map(st).joined(separator: " "))\n  front \(b.facade.map(st).joined(separator: " "))\n  loop \(b.loop.map(st).joined(separator: " "))"
            )
        }
        for (i, s) in c.slots.enumerated() where near(s.p) { log("slot \(i) \(st(s.p)) \(s.h)") }
        for s in c.signals where near(s.p) { log("signal \(st(s.p)) node \(s.node) edge \(s.edge)") }
        for p in c.props where near(p.p) { log("prop \(p.kind) \(st(p.p)) \(p.yaw)") }
        for s in c.spots where near(s.p) { log("spot \(s.scene) \(st(s.p))") }
        let nm = [
            (c.mLamp[0], "lamp"), (c.mLamp[1], "lampbig"), (c.mBench, "bench"), (c.mMorris, "morris"), (c.mFountain, "fountain"),
            (c.mKiosk, "kiosk"), (c.mMetro, "metro"), (c.mGrate, "grate"), (c.mHole, "hole"), (c.mBikes, "bikes"), (c.mSignal, "signal"),
            (c.mBollard, "bollard"), (c.mCabinet, "cabinet"), (c.mTree[0], "tree")
        ]
        for (_, _, l) in c.world.cells {
            for p in l where near(V2(p.p.x, p.p.z)) {
                if let k = nm.first(where: { $0.0 == p.model }) { log("obj \(k.1) \(st(V2(p.p.x, p.p.z))) y \(p.p.y)") }
            }
        }
        begin()
        g.missions.lines = []
        noHud = true
        g.sky.hour = 12
        g.fixedRain = 0
        g.sky.stale = true
        for (k, s) in [Float(20), 75, 130].enumerated() {
            let q = Street.at(s, 0)
            put(q, 0)
            sim(1)
            g.scene.cam.pos = v3(q - n * 0.5, 60)
            g.scene.cam.look = v3(q, 0)
            g.scene.cam.fieldOfView = 60
            g.camPos = g.scene.cam.pos
            g.atmosphere(0)
            g.scene.cut = true
            shot("plan\(k)", 30)
        }
    }
}

import AppKit
import simd
import ImageIO
import UniformTypeIdentifiers

/// Counts what people and traffic do on the boulevard: who appears in view, who overlaps, who slides sideways, who stands and why.
extension SelfTest {
    final class Probe {
        struct Man { var ped: Ped, pos: V2, head: Float, vis: Bool, out: Bool, mode: String }
        struct Car { var car: Vehicle, pos: V2, v: Float, vis: Bool, hp: Float, still: Float, unknown: Float = 0, cause: String = "" }
        var men: [ObjectIdentifier: Man] = [:], cars: [ObjectIdentifier: Car] = [:], things: [Int: Bool] = [:], t: Float = 0, n = 0,
            first = true
        // people
        var pop = 0, gone = 0, popCar = 0, goneCar = 0, popProp = 0, popAt: [String] = [], walk = 0, slide = 0, spin = 0,
            slideMax: Float = 0, pairs = 0, overlap = 0, blocked = 0, right = 0, sided = 0, twins = 0, count = 0, street = 0, seated = 0,
            seatedAll = 0, stand = 0, speeds: [Float] = [], reason = 0, offZebra = 0, onRoad = 0, hit = 0, down = 0,
            slides: [String: Int] = [:], jumps = 0, twinsSeen = 0, trail: [Int: [String]] = [:], staff = 0, aboard = 0,
            blockedWhy: [String: Int] = [:], close: [String: Int] = [:], notes = 0, jams = 0
        // cars
        var drive = 0, vsum: Float = 0, gaps: [Float] = [], stops: [Float] = [], brake: [Float] = [], back = 0, contact = 0, onStripe = 0,
            still: [String: Float] = [:], worst: Float = 0, worstWhy = "", queue: [Float] = [], streetCars: [Int] = [], lampLie = 0,
            lampN = 0
        var trackP: [ObjectIdentifier: (Int, [V2])] = [:], trackC: [ObjectIdentifier: (Int, [V2])] = [:]
        /// is there a clear line from the camera to someone standing here?
        static func seen(_ p: V2, _ h: Float, reach: Float = 150) -> Bool {
            let c = g.scene.cam, e = c.pos, d = v3(p, City.ground(p) + h) - e, l = simd_length(d)
            if l > reach { return false }
            let f = simd_normalize(c.look - e), half = tan(c.fieldOfView * .pi / 360), r = simd_normalize(simd_cross(f, V3(0, 1, 0))),
                u = simd_cross(r, f), z = simd_dot(d, f)
            if z < 0.2 { return false }
            return abs(simd_dot(d, r)) < z * half * 1.6 + 0.4 && abs(simd_dot(d, u)) < z * half + 1.2
                && g.city.raycast(V2(e.x, e.z), p, y0: e.y, y1: City.ground(p) + h) > 0.995
        }
        static func unexplained(_ why: String, _ last: Float, _ dt: Float) -> Float { why == "?" || why.isEmpty ? last + dt : 0 }
        static func car(_ v: Vehicle) -> String {
            let k = v.driver?.cruise
            return String(format: "%@ %d (s %.0f n %.0f, %.1f m/s, ", v.spec.name, v.id, Street.s(v.pos), Street.n(v.pos), v.speed)
                + (v.driver.map { "\($0.mode) '\($0.why)'" } ?? "no driver")
                + (k.map { k in
                    String(
                        format: " edge %d>%d turn %.2f, lead %d at %.1f, stop in %.1f %@, a %.1f, from line %.1f%@)", k.leg.edge,
                        k.next.edge, k.bend, k.lead?.id ?? -1, min(k.gap, 99), min(k.wait, 99), k.waitWhy, k.a, k.enter - k.s - v.hl,
                        k.inside.isEmpty ? "" : " inside \(k.inside)")
                } ?? ")")
        }
        func step(_ dt: Float) {
            t += dt
            if t < 0.0999 { return }
            let T = t
            t = 0
            n += 1
            var now: [ObjectIdentifier: Man] = [:]
            let civ = g.peds.filter { $0.role == .civ && !$0.mission }
            var inStreet = 0
            for p in civ {
                let id = ObjectIdentifier(p), vis = Probe.seen(p.pos, 1.2), s = Street.s(p.pos), y = Street.n(p.pos),
                    hero = s > 0 && s < 151 && abs(y) < 14.5
                now[id] = Man(ped: p, pos: p.pos, head: p.heading, vis: vis, out: p.out, mode: p.mind.map { "\($0.mode)" } ?? "none")
                if hero { inStreet += 1 }
                if hero { if p.fig.scene == "sit" { seated += 1 } else if p.speed < 0.15 { stand += 1 } }
                if p.fig.scene == "sit" { seatedAll += 1 }
                guard let o = men[id] else {
                    if vis && !first && g.vehicles.contains(where: { $0.contains(p.pos, 0.3) }) {
                        aboard += 1
                        continue
                    }
                    if vis && !first {
                        pop += 1
                        popAt.append(String(format: "person at s %.0f n %.0f, %.0f m", s, y, dist(p.pos, V2(g.camPos.x, g.camPos.z))))
                    }
                    continue
                }
                if p.out && !o.out {
                    down += 1
                    if notes < 14 {
                        notes += 1
                        let v = g.vehicles.filter { $0.awake }.min { dist($0.pos, p.pos) < dist($1.pos, p.pos) }
                        log(
                            String(format: "   knocked down at s %.1f n %.1f, was %@, by ", s, y, o.mode)
                                + (v.map { Probe.car($0) } ?? "nobody"))
                    }
                }
                if p.state == .air && o.ped.speed >= 0 && dist(o.pos, p.pos) > 0.1 && !o.out && p.timer < 0.12 { hit += 1 }
                if p.state != .walk || p.fig.node.isHidden { continue }
                if p.mind?.own ?? (p.spot >= 0) || p.spot >= 0 {
                    staff += 1
                    continue
                }
                walk += 1
                let v = (p.pos - o.pos) / T, side = abs(simd_dot(v, perp(headingVec(p.heading)))),
                    turn = abs(wrapPi(p.heading - o.head)) / T
                slideMax = max(slideMax, side)
                if side > 0.35 {
                    slide += 1
                    let k = p.mind.map { "\($0.mode)\($0.friend != nil ? " beside" : "")\($0.across ? " across" : "")" } ?? "none"
                    slides[k, default: 0] += 1
                    if k == "way", let m = p.mind, slides[k]! % 120 == 5 {
                        log(
                            String(
                                format:
                                    "   slide %.2f at s %.1f n %.1f v %.2f of %.2f, du %.2f off %.2f, u %.2f want %.2f, heading off by %.2f, press %.2f, dir %.0f",
                                side, s, y, len(v), m.v, m.du, len(m.off), m.u, m.want, wrapPi(headingOf(v) - p.heading), len(m.press),
                                m.dir))
                    }
                    if side > 2, jumps < 8 {
                        jumps += 1
                        log(
                            String(
                                format: "   jump of %.2f m: %@ -> %@, from s %.1f n %.1f to s %.1f n %.1f", len(v) * T, o.mode, k,
                                Street.s(o.pos), Street.n(o.pos), s, y))
                    }
                }
                if turn > 2.5 { spin += 1 }
                if len(v) > 0.3 { speeds.append(len(v)) }
                if len(v) < 0.1 && !p.rests {
                    blocked += 1
                    blockedWhy[
                        p.mind.map {
                            "\($0.mode)/\($0.then)/\($0.errand)\($0.pause > 0 ? " pause" : "")\($0.stuck > 0 ? " stuck" : "") at \(Int(s / 12) * 12),\(Int(y / 6) * 6)"
                        } ?? "none", default: 0] += 1
                }
                if p.aim { reason += 1 }
                if hero && s > 22 && s < 132 && abs(y) > 8.9 && len(v) > 0.6 {
                    let along = simd_dot(v, Street.d)
                    if abs(along) > 0.5 {
                        sided += 1
                        if (y - (y > 0 ? 11.4 : -11.4)) * along > 0 { right += 1 }
                    }
                }
                if hero && abs(y) < 8.3 {
                    onRoad += 1
                    if !g.city.crossings.contains(where: {
                        simd_distance_squared($0.p, p.pos) < 200 && abs(simd_dot(p.pos - $0.p, $0.d)) < $0.half + 0.3
                    }) {
                        offZebra += 1
                        if notes < 14 && offZebra % 20 == 1 {
                            notes += 1
                            log(
                                String(format: "   off the zebra: s %.1f n %.1f, ", s, y)
                                    + (p.mind.map { "\($0.mode) then \($0.then) across \($0.across) friend \($0.friend != nil)" }
                                        ?? "no mind"))
                        }
                    }
                }
                if hero { trackP[id, default: (simd_dot(v, Street.d) > 0 ? 0 : 1, [])].1.append(p.pos) }
            }
            for (id, o) in men where now[id] == nil && o.vis {
                if g.vehicles.contains(where: { $0.contains(o.pos, 0.5) }) || g.city.doors.contains(where: { dist($0.p, o.pos) < 1.1 }) {
                    aboard += 1
                    continue
                }
                gone += 1
                popAt.append(String(format: "person gone at %.0f m", dist(o.pos, V2(g.camPos.x, g.camPos.z))))
            }
            count += civ.count
            street += inStreet
            for i in civ.indices {
                let a = civ[i]
                if a.state != .walk && a.state != .stand { continue }
                for j in (i + 1)..<max(civ.count, i + 1) {
                    let b = civ[j]
                    if b.state != .walk && b.state != .stand || (a.spot >= 0 && b.spot >= 0) { continue }
                    let d = dist(a.pos, b.pos)
                    if d < 0.45 && !a.fig.node.isHidden && !b.fig.node.isHidden {
                        overlap += 1
                        close[
                            [a, b].map { q in q.mind.map { "\($0.own ? "own " : "")\($0.mode)" } ?? "\(q.state)" }.sorted().joined(
                                separator: "/"), default: 0] += 1
                    }
                    if a.lookId == b.lookId && d < 25 {
                        twins += 1
                        if men[ObjectIdentifier(a)]?.vis == true && men[ObjectIdentifier(b)]?.vis == true { twinsSeen += 1 }
                    }
                }
            }
            pairs += civ.count
            men = now
            // traffic
            var nc: [ObjectIdentifier: Car] = [:], onStreet = 0
            for v in g.vehicles {
                let id = ObjectIdentifier(v), vis = Probe.seen(v.pos, 0.8), o = cars[id]
                var c = Car(car: v, pos: v.pos, v: v.speed, vis: vis, hp: v.health, still: o?.still ?? 0)
                let s = Street.s(v.pos), y = Street.n(v.pos)
                if o == nil && vis && !first {
                    popCar += 1
                    popAt.append(
                        String(
                            format: "%@ at s %.0f n %.0f, %.0f m", v.slot != nil ? "parked" : "car", s, y,
                            dist(v.pos, V2(g.camPos.x, g.camPos.z))))
                }
                if v.driver?.mode == .cruise && !v.mission {
                    drive += 1
                    vsum += len(v.vel)
                    let hero = s > -20 && s < 175 && abs(y) < 9
                    if hero {
                        onStreet += 1
                        trackC[id, default: (simd_dot(v.fwd, Street.d) > 0 ? 0 : 1, [])].1.append(v.pos)
                    }
                    if let k = v.driver?.cruise {
                        trail[v.id, default: []].append(
                            String(
                                format: "q%.1f v%.1f w%.0f%@", k.enter - k.s - v.hl, v.speed, min(k.wait, 99), String(k.waitWhy.prefix(4))))
                    }
                    if v.speed < -0.25 { back += 1 }
                    if let o {
                        if v.health < o.hp - 0.01 {
                            contact += 1
                            if notes < 14 {
                                notes += 1
                                let w = g.vehicles.filter { $0 !== v }.min { dist($0.pos, v.pos) < dist($1.pos, v.pos) }
                                log(
                                    "   contact: " + Probe.car(v)
                                        + (v.wasHit > 0 ? "  nearest " + (w.map { Probe.car($0) } ?? "") : "  static world"))
                                for x in [v, w].compactMap({ $0 }) {
                                    log(
                                        "      \(x.id): "
                                            + (trail[x.id] ?? []).suffix(46).enumerated().filter { $0.offset % 5 == 0 }.map { $0.element }
                                            .joined(separator: " | "))
                                }
                            }
                        }
                        if o.v > 1 { brake.append((o.v - v.speed) / T) }
                    }
                    if abs(v.speed) < 0.25 {
                        c.still += T
                        if c.still > 26 && c.still - T <= 26 && jams < 14 {
                            jams += 1
                            log("   stands 26 s: " + Probe.car(v))
                        }
                        let why = v.driver!.why
                        c.unknown = Probe.unexplained(why, o?.unknown ?? 0, T)
                        c.cause = c.unknown > 0 ? (o?.cause ?? "") : why
                        still[c.unknown > 0 ? "?" : why, default: 0] += T
                        if c.unknown > worst {
                            worst = c.unknown
                            worstWhy = Probe.car(v) + (c.cause.isEmpty ? "" : " after " + c.cause)
                        }
                    } else {
                        if c.still > 0.5 { stops.append(c.still) }
                        c.still = 0
                    }
                    let braking = o.map { ($0.v - v.speed) / T } ?? 0
                    if v.speed > 1 && abs(braking) > 1.2 {
                        lampN += 1
                        if (v.brakeNode?.isHidden ?? true) == (braking > 0) { lampLie += 1 }
                    }
                    if hero {
                        for w in g.vehicles where w !== v && w.awake && abs(Street.n(w.pos) - y) < 1.4 && simd_dot(w.fwd, v.fwd) > 0.8 {
                            let along = simd_dot(w.pos - v.pos, v.fwd), gap = along - v.hl - w.hl
                            if along > 0 && gap < 40 {
                                if v.speed > 2 {
                                    gaps.append(gap / v.speed)
                                } else if v.speed < 0.2 && w.speed < 0.2 && gap < 8 && w.driver != nil {
                                    queue.append(gap)
                                }
                            }
                        }
                    }
                    let front = v.pos + v.fwd * v.hl
                    for x in g.city.crossings
                    where simd_distance_squared(x.p, front) < 200 && abs(simd_dot(front - x.p, x.d)) < x.half && v.speed < 0.2
                        && abs(simd_dot(v.fwd, x.d)) > 0.8 && g.city.roads.nodes[x.node].lights && g.lightState(x.node, x.edge) == 2
                    {
                        onStripe += 1
                        if onStripe % 12 == 1 { log("   on the stripes: " + Probe.car(v)) }
                    }
                }
                nc[id] = c
            }
            for (id, o) in cars where nc[id] == nil && o.vis {
                goneCar += 1
                popAt.append(String(format: "car gone at %.0f m", dist(o.pos, V2(g.camPos.x, g.camPos.z))))
            }
            cars = nc
            streetCars.append(onStreet)
            var th: [Int: Bool] = [:]
            for (k, o) in g.props {
                let vis = Probe.seen(o.p, 0.5)
                th[k] = vis
                if things[k] == nil && vis && !first {
                    popProp += 1
                    if popProp < 4 {
                        popAt.append(String(format: "object %d at %.0f m", o.prop.kind, dist(o.p, V2(g.camPos.x, g.camPos.z))))
                    }
                }
            }
            things = th
            first = false
        }
        func pc(_ a: Int, _ b: Int) -> String { String(format: "%.1f%%", Float(a) / Float(max(b, 1)) * 100) }
        func pp(_ a: Int, _ b: Int) -> String { pc(a, b) + "%" }
        func q(_ a: [Float], _ k: Float) -> Float { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Float(a.count) * k))] }
        func report() {
            let m = Float(max(n, 1))
            log(
                String(
                    format:
                        "people: %.0f in all (%.1f seated); on the block of the boulevard %.1f: %.1f seated, %.1f standing, %.1f walking; pace median %.2f (5%% %.2f, 95%% %.2f)",
                    Float(count) / m, Float(seatedAll) / m, Float(street) / m, Float(seated) / m, Float(stand) / m,
                    Float(street - seated - stand) / m, q(speeds, 0.5), q(speeds, 0.05), q(speeds, 0.95)))
            log(
                "   appeared in view: people \(pop), cars \(popCar), objects \(popProp); vanished in view: people \(gone), cars \(goneCar)  "
                    + popAt.prefix(6).joined(separator: "; "))
            log(
                "   overlaps \(pc(overlap, pairs)), sideways over 0.35 m/s \(pc(slide, walk)) (worst \(String(format: "%.2f", slideMax)), \(slides.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))), turning over 2.5 rad/s \(pc(spin, walk)), blocked \(pc(blocked, walk)), keep right \(pc(right, sided)), going somewhere \(pc(reason, walk)), doubles within 25 m \(pc(twins, n)) of the time, both in view \(pc(twinsSeen, n)), off the zebra \(pc(offZebra, onRoad)), knocked down \(hit)"
            )
            log("   got in or out of a vehicle or a shop in view: \(aboard)")
            log(
                "   looked after by a café or a job: \(staff / max(n, 1)) at a time; overlaps: \(close.sorted { $0.value > $1.value }.prefix(7).map { "\($0.key) \($0.value)" }.joined(separator: ", "))"
            )
            log(
                "   blocked: " + blockedWhy.sorted { $0.value > $1.value }.prefix(9).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            )
            log("   kerb: " + g.life.errands.tell())
            log("   stops: " + g.traffic.log.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            crowds()
            stuckOnes()
            log(
                String(
                    format:
                        "traffic: %.1f driving, %.1f on the boulevard (%d to %d), mean %.1f m/s, reversing \(pp(back, drive)), contacts \(contact)",
                    Float(drive) / m, Float(streetCars.reduce(0, +)) / m, streetCars.min() ?? 0, streetCars.max() ?? 0,
                    vsum / Float(max(drive, 1))))
            log(
                String(
                    format:
                        "   time gap median %.1f s, under 0.8 s \(pp(gaps.filter { $0 < 0.8 }.count, gaps.count)); gap in a queue median %.1f m (5%% %.1f, 95%% %.1f); braking over 3 m/s2 \(pp(brake.filter { $0 > 3 }.count, brake.count)), hardest %.1f; on the stripes at red \(onStripe); brake lamps wrong \(pp(lampLie, lampN))",
                    q(gaps, 0.5), q(queue, 0.5), q(queue, 0.05), q(queue, 0.95), brake.max() ?? 0))
            log(
                "   standing: "
                    + still.sorted { $0.value > $1.value }.map { "\($0.key.isEmpty ? "?" : $0.key) \(Int($0.value)) s" }.joined(
                        separator: ", ")
                    + String(
                        format: "; longest without a cause %.1f s %@, stop median %.1f s, 95%% %.1f s", worst, worstWhy, q(stops, 0.5),
                        q(stops, 0.95)))
        }
        /// the ways people and cars took, seen from above
        func map(_ file: String) {
            let S: CGFloat = 11, w = Int(186 * S), h = Int(62 * S),
                c = CGContext(
                    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            func P(_ p: V2) -> CGPoint { CGPoint(x: (CGFloat(Street.s(p)) + 18) * S, y: (31 - CGFloat(Street.n(p))) * S) }
            func path(_ a: [V2], close: Bool = false) {
                if a.count < 2 { return }
                c.beginPath()
                c.move(to: P(a[0]))
                for i in 1..<a.count { if close || dist(a[i], a[i - 1]) < 3 { c.addLine(to: P(a[i])) } else { c.move(to: P(a[i])) } }
                if close { c.closePath() }
            }
            c.setFillColor(CGColor(gray: 0.30, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for b in g.city.blocks where dist(b.center, Street.at(75, 0)) < 190 {
                path(b.curb, close: true)
                c.setFillColor(CGColor(gray: 0.82, alpha: 1))
                c.fillPath()
                path(b.facade, close: true)
                c.setFillColor(CGColor(gray: 0.55, alpha: 1))
                c.fillPath()
            }
            c.setFillColor(CGColor(gray: 1, alpha: 0.75))
            for x in g.city.crossings where dist(x.p, Street.at(75, 0)) < 190 {
                let r = perp(x.d), k = Int(x.w)
                for i in 0..<k where i % 2 == 0 {
                    let o = x.p + r * (Float(i) + 0.5 - Float(k) / 2)
                    path(
                        [
                            o - x.d * x.half - r * 0.25, o + x.d * x.half - r * 0.25, o + x.d * x.half + r * 0.25,
                            o - x.d * x.half + r * 0.25
                        ], close: true)
                    c.fillPath()
                }
            }
            c.setFillColor(CGColor(red: 0.45, green: 0.3, blue: 0.1, alpha: 1))
            for o in g.props.values {
                let p = P(o.p)
                c.fillEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
            }
            for (_, v) in trackC {
                c.setStrokeColor(
                    v.0 == 0 ? CGColor(red: 1, green: 0.75, blue: 0.1, alpha: 0.8) : CGColor(red: 1, green: 0.45, blue: 0.2, alpha: 0.8))
                c.setLineWidth(2)
                path(v.1)
                c.strokePath()
            }
            for (_, v) in trackP {
                c.setStrokeColor(
                    v.0 == 0
                        ? CGColor(red: 0.05, green: 0.25, blue: 0.9, alpha: 0.75) : CGColor(red: 0.85, green: 0.05, blue: 0.3, alpha: 0.75))
                c.setLineWidth(1.6)
                path(v.1)
                c.strokePath()
            }
            for v in g.vehicles {
                path(v.corners(), close: true)
                c.setFillColor(
                    v.driver == nil
                        ? CGColor(red: 0.2, green: 0.2, blue: 0.25, alpha: 0.9) : CGColor(red: 1, green: 0.85, blue: 0.2, alpha: 1))
                c.fillPath()
            }
            for p in g.peds {
                let q = P(p.pos)
                c.setFillColor(
                    p.spot >= 0 ? CGColor(red: 0.1, green: 0.6, blue: 0.2, alpha: 1) : CGColor(red: 0, green: 0, blue: 0, alpha: 1))
                c.fillEllipse(in: CGRect(x: q.x - 3.5, y: q.y - 3.5, width: 7, height: 7))
            }
            write(c, file)
        }
        /// places where too many stand on one spot, and what they think they are doing
        func crowds() {
            var told: [V2] = []
            for p in g.peds where !p.fig.node.isHidden && p.state == .walk {
                if told.contains(where: { dist($0, p.pos) < 4 }) { continue }
                let a = g.peds.filter { dist($0.pos, p.pos) < 1.6 && $0.state == .walk && !$0.fig.node.isHidden }
                if a.count < 6 { continue }
                told.append(p.pos)
                var why: [String: Int] = [:]
                for q in a {
                    why[
                        q.mind.map { m in
                            "\(m.mode)/\(m.then)/\(m.errand)\(m.own ? " own" : "")\(m.thru ? " thru" : "")\(m.pause > 0 ? " pause" : "")\(q.lookId >= 200 ? " waiter" : "") legs \(m.legs.count)"
                        } ?? "no mind", default: 0] += 1
                }
                log(
                    String(format: "   crowd of %d at s %.1f n %.1f: ", a.count, Street.s(p.pos), Street.n(p.pos))
                        + why.sorted { $0.value > $1.value }.prefix(6).map { "\($0.value) x \($0.key)" }.joined(separator: "; "))
                for q in a.prefix(3) {
                    guard let m = q.mind else { continue }
                    let push = g.city.resolve(q.pos, 0.26).map { dist($0.0, q.pos) } ?? 0, pr = m.way.project(q.pos)
                    log(
                        String(
                            format:
                                "      s %.2f n %.2f v %.2f pushed %.2f, a %.1f u %.2f room %@, goal s %.2f n %.2f, stuck %.1f lost %.1f look %d",
                            Street.s(q.pos), Street.n(q.pos), m.v, push, pr?.0 ?? -1, pr?.1 ?? 0,
                            pr.flatMap { m.way.room($0.0, $0.1, m.dir < 0) }.map { String(format: "%.2f to %.2f", $0.0, $0.1) } ?? "none",
                            m.legs.first.map(Street.s) ?? 0, m.legs.first.map(Street.n) ?? 0, m.stuck, m.lost, q.lookId))
                }
            }
        }
        /// who has not moved for a while without a reason
        func stuckOnes() {
            for q in g.peds {
                guard q.state == .walk, let m = q.mind, m.stuck > 3, !m.own else { continue }
                let pr = m.way.project(q.pos)
                var by: [String] = []
                g.life.near(q.pos, 1.3) { o in
                    if o !== q {
                        by.append(
                            String(
                                format: "%.2f m %@ %@", dist(o.pos, q.pos), "\(o.state)",
                                o.mind.map { "\($0.mode) dir \(Int($0.dir)) u \(String(format: "%.2f", $0.u))" } ?? ""))
                    }
                }
                log(
                    String(
                        format: "      stuck %.0f s at s %.1f n %.1f, dir %.0f u %.2f want %.2f room %@: ", m.stuck, Street.s(q.pos),
                        Street.n(q.pos), m.dir, m.u, m.want,
                        pr.flatMap { m.way.room($0.0 + m.dir, $0.1, m.dir < 0) }.map { String(format: "%.2f to %.2f", $0.0, $0.1) }
                            ?? "none") + by.joined(separator: "; "))
            }
        }
        func write(_ c: CGContext, _ file: String) {
            if let i = c.makeImage(),
                let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: file) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            {
                CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
                CGImageDestinationFinalize(d)
            }
        }
    }
    /// stands on the north pavement of the boulevard, looking along it
    static func stage(_ hour: Float, _ rain: Float, s: Float = 75, n: Float = -11, look: Float = 1) {
        g.rng = RNG(7)
        g.missions.lines = []
        g.missions.cooldown = 1e9
        g.missions.waypoint = nil
        g.sky.hour = hour
        g.dayRate = 0
        g.fixedRain = rain
        g.sky.stale = true
        noHud = true
        for p in g.peds where !p.mission { g.removePed(p) }
        g.peds.removeAll { $0.removed }
        g.vehicles.removeAll {
            $0.node.removeFromParentNode()
            return true
        }
        let p = Street.at(s, n)
        g.fresh = true
        g.player.pos = p
        g.player.y = City.ground(p) + g.curbHeight(p)
        g.player.heading = headingOf(Street.d * look)
        g.yaw = g.player.heading
        g.pitch = 0.05
        g.sinceMouse = 9
        g.popT = 0
        for _ in 0..<60 { g.populate() }
        g.fresh = false
        g.life.cafes.anew()
        g.player.hp = 1e6
        sim(0.2)
    }
    /// a picture from a place on the street: s, n and height of the camera, then of what it looks at
    static func frame(_ name: String, _ e: V3, _ t: V3, _ fov: Float = 50, _ frames: Int = 30) {
        let a = Street.at(e.x, e.y), b = Street.at(t.x, t.y), cam = g.scene.cam, keep = (cam.pos, cam.look, cam.fieldOfView, g.camPos)
        cam.pos = v3(a, City.ground(a) + e.z)
        cam.look = v3(b, City.ground(b) + t.z)
        cam.fieldOfView = fov
        g.camPos = cam.pos
        Visage.eye = cam.pos
        g.player.fig.node.isHidden = true
        g.atmosphere(0)
        g.scene.cut = true
        shot(name, frames)
        g.player.fig.node.isHidden = g.player.vehicle != nil
        (cam.pos, cam.look, cam.fieldOfView, g.camPos) = keep
        g.scene.cut = true
    }
    /// `hour;rain;seconds;pictures` : measures ordinary life on the boulevard
    static func life(_ a: String) {
        let f = a.split(separator: ";", omittingEmptySubsequences: false).map { Float($0) ?? 0 },
            hour = f.first.flatMap { $0 == 0 ? nil : $0 } ?? 11, rain = f.count > 1 ? f[1] : 0, secs = f.count > 2 && f[2] > 0 ? f[2] : 100,
            pics = f.count > 3 ? Int(f[3]) : 0
        begin()
        stage(hour, rain)
        sim(25)
        let p = Probe()
        g.cost = [Double](repeating: 0, count: 12)
        ticks = 0
        tickSum = 0
        tickMax = 0
        spikes = []
        sim(secs, each: { p.step(1 / 60) })
        log(String(format: "%.0f h, rain %.1f, %.0f s", hour, rain, secs))
        p.report()
        costs()
        p.map(out + "/map_\(Int(hour)).jpg")
        for k in 0..<pics {
            frame("a\(k)", V3(75, -11, 1.65), V3(100, -10.2, 1.45), 55)
            frame("b\(k)", V3(60, 11.2, 1.65), V3(40, 10.2, 1.45), 55)
            sim(1.0)
        }
    }
    /// the measured pavements from above: green where people can walk, yellow where it is tight, red for dead ends, blue for the crossings
    static func ways() {
        begin()
        stage(11, 0)
        let S: CGFloat = 11, w = Int(186 * S), h = Int(62 * S),
            c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(gray: 0.2, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        func P(_ p: V2) -> CGPoint { CGPoint(x: (CGFloat(Street.s(p)) + 18) * S, y: (31 - CGFloat(Street.n(p))) * S) }
        check(g.life.ways.values.allSatisfy { !$0.barred(0.25, -1.25, 1) && !$0.barred(0, 0, -1) }, "a crossing just behind is not barred")
        for (b, y) in g.life.ways.sorted(by: { $0.key < $1.key }) {
            var least: Float = 99, at = V2(0, 0)
            for i in 0..<y.N {
                for k in 0..<Way.wide {
                    let u = Way.low + Float(k) * Way.cell, q = P(y.at(Float(i), u)),
                        t = min(y.tier(Float(i), u, false), y.tier(Float(i), u, true))
                    if u < -y.wall[i] || u > y.kerb[i] { continue }
                    c.setFillColor(
                        t == 2
                            ? CGColor(red: 0.2, green: 0.8, blue: 0.3, alpha: 1)
                            : (t == 1
                                ? CGColor(red: 0.95, green: 0.8, blue: 0.1, alpha: 1) : CGColor(red: 0.8, green: 0.2, blue: 0.15, alpha: 1))
                    )
                    c.fillEllipse(in: CGRect(x: q.x - 1.4, y: q.y - 1.4, width: 2.8, height: 2.8))
                }
                let q = y.at(Float(i), 0), s = Street.s(q)
                if abs(Street.n(q)) < 13 && s > 5 && s < 146 {
                    let f = (0..<Way.wide).filter { y.tier(Float(i), Way.low + Float($0) * Way.cell, false) > 0 }.count
                    if Float(f) * Way.cell < least {
                        least = Float(f) * Way.cell
                        at = q
                    }
                }
            }
            log(
                String(
                    format: "block %d: %d m, %d of them shut, %d crossings, %d windows%@", b, y.N, y.shut, y.gates.count, y.panes.count,
                    least < 90 ? String(format: ", narrowest on the boulevard %.1f m at s %.1f", least, Street.s(at)) : ""))
        }
        c.setStrokeColor(CGColor(red: 0.3, green: 0.6, blue: 1, alpha: 1))
        c.setLineWidth(3)
        for l in g.life.links where dist(l.p, Street.at(75, 0)) < 180 {
            c.beginPath()
            c.move(to: P(l.a))
            c.addLine(to: P(l.b))
            c.strokePath()
            if l.ways.contains(where: { $0 == nil }) {
                log(
                    "crossing \(l.id) without a pavement at s \(Street.s(l.p)) n \(Street.n(l.p)) \(l.ways.map { $0?.0 ?? -1 }) width \(l.w)"
                )
            }
        }
        Probe().write(c, out + "/ways.jpg")
    }
    /// one café on the boulevard, a picture every few seconds: "hour;rain;pictures;seconds between them"
    static func terrace(_ a: String) {
        let f = a.split(separator: ";", omittingEmptySubsequences: false).map { Float($0) ?? 0 }, C = f.count > 4 ? Int(f[4]) : 0
        begin()
        stage(f.first ?? 13, f.count > 1 ? f[1] : 0)
        let row = g.city.cafes.indices.filter {
            let q = g.city.cafes[$0].mid
            return Street.s(q) > 10 && Street.s(q) < 140 && abs(Street.n(q)) < 16
        }.sorted { Street.s(g.city.cafes[$0].mid) < Street.s(g.city.cafes[$1].mid) }
        for i in row {
            let T = g.city.cafes[i]
            log(
                String(
                    format: "café %d at s %.1f n %.1f, %d chairs, door at s %.1f", i, Street.s(T.mid), Street.n(T.mid), T.last - T.first,
                    T.door >= 0 ? Street.s(g.city.doors[T.door].p) : -1))
        }
        guard !row.isEmpty && C >= 0 else { return check(false, "no café to test") }
        let T = g.city.cafes[row[C % row.count]], s = Street.s(T.mid), n = Street.n(T.mid), o: Float = n > 0 ? -1 : 1
        for k in 0..<Int(f.count > 2 ? f[2] : 6) {
            frame("t\(k)", V3(s + 4.3, n + o * 3.1, 1.6), V3(s - 0.6, n + o * 0.9, 0.95), 52)
            sim(f.count > 3 ? f[3] : 4)
            log("\(k): " + g.life.cafes.tell(row[C % row.count]))
        }
    }
    /// waits for things to happen and takes a picture of each from close by: "hour;rain;seconds;topics;how many of each"
    static func moments(_ a: String) {
        let f = a.split(separator: ";", omittingEmptySubsequences: false).map(String.init), hour = Float(f.first ?? "") ?? 11,
            rain = f.count > 1 ? Float(f[1]) ?? 0 : 0, secs = f.count > 2 ? Float(f[2]) ?? 60 : 60,
            want =
                f.count > 3 && !f[3].isEmpty
                ? f[3].split(separator: ",").map(String.init)
                : [
                    "bike", "bikestop", "scooter", "unload", "crate", "taxi", "bus", "board", "door", "tray", "sip", "smoke", "stall",
                    "brolly", "bag", "wait"
                ], many = f.count > 4 ? Int(f[4]) ?? 1 : 1
        begin()
        Body.grasp = 250
        stage(hour, rain)
        var got: [String: Int] = [:], used = Set<ObjectIdentifier>()
        func take(_ n: String, _ p: V2, _ h: Float, _ face: Float, _ D: Float, _ high: Float = 1.0, _ who: AnyObject? = nil) {
            if got[n, default: 0] >= many { return }
            if let w = who { if used.contains(ObjectIdentifier(w)) { return } }
            var best: V2? = nil, bs: Float = -9
            for i in 0..<16 {
                let an = face + Float(i) / 16 * 2 * .pi, q = p + headingVec(an) * D
                if g.city.raycast(p, q) < 0.99 || g.city.insideBuilding(q) { continue }
                var s = cos(an - face - 0.75)
                for k in 1...6 {
                    let z = mix2(p, q, Float(k) / 6)
                    if dist(z, p) > 0.9
                        && g.vehicles.contains(where: { $0 !== who as AnyObject? && $0.kind != .scooter && $0.contains(z, 0.15) })
                    {
                        s -= 2.5
                    }
                    if dist(z, p) > 0.8 && g.peds.contains(where: { dist($0.pos, z) < 0.5 }) { s -= 0.8 }
                }
                if s > bs {
                    bs = s
                    best = q
                }
            }
            guard let q = best, bs > -1.5 else { return }
            if let w = who { used.insert(ObjectIdentifier(w)) }
            got[n, default: 0] += 1
            frame(
                "\(n)\(got[n]! > 1 ? "\(got[n]!)" : "")", V3(Street.s(q), Street.n(q), high + 0.6), V3(Street.s(p), Street.n(p), h), 46, 24)
            log(String(format: "%@ at s %.0f n %.0f, %.0f s", n, Street.s(p), Street.n(p), g.time))
        }
        g.traffic.eager = want.contains("taxi")
        if want.contains("smoke") {
            sim(4)
            for p in g.peds.filter({
                $0.state == .walk && $0.mind?.mode == .way && $0.mind?.errand == Mind.Errand.none && $0.mind?.friend == nil
                    && dist($0.pos, g.player.pos) < 30 && abs(Street.n($0.pos)) > 9.5
            }).prefix(2) {
                let m = p.mind!
                m.errand = .smoke
                m.goal = p.pos
                m.goalA = m.a
                m.face = p.heading
                m.rest = 30
                m.mode = .rest
            }
        }
        let L = g.life, near: (V2, Float) -> Bool = { dist($0, g.player.pos) < $1 }
        var called = !want.contains("bus"), leaving: [Int: (Ped, Vehicle)] = [:]
        for _ in 0..<Int(secs / 0.25) {
            sim(0.25)
            if !called && g.time > 12 { called = g.traffic.bus(Array(g.city.roads.edges.indices), g.player.pos, anywhere: true) }
            if Int(g.time * 4) % 120 == 0 { log(String(format: "%.0f s: ", g.time) + L.errands.tell()) }
            if want.allSatisfy({ got[$0, default: 0] >= many }) { break }
            for r in L.riders.all where near(r.v.pos, 70) {
                let v = r.v, b = v.bike >= 0
                if want.contains(b ? "bike" : "scooter") && v.speed > 2.5 {
                    take(b ? "bike" : "scooter", v.pos, 0.95, v.heading, 3.4, 0.9, v)
                }
                if b && want.contains("bikestop") && v.speed < 0.1 && r.foot > 0.95 {
                    take("bikestop", v.pos, 0.95, v.heading, 3.4, 0.9, v)
                }
            }
            for j in L.errands.jobs where near(j.v.pos, 80) {
                if want.contains("unload") && j.step == 1 && j.t > 1.0 { take("unload", j.who.pos, 1.0, headingOf(-j.v.fwd), 4.2, 1.2) }
                if want.contains("crate") && j.step == 2 && dist(j.who.pos, j.rear) > 3 {
                    take("crate", j.who.pos, 1.0, j.who.heading, 3.2, 1.0, j.who)
                }
            }
            for x in L.errands.exits { leaving[x.0.serial] = (x.0, x.7) }
            for (i, (p, v)) in leaving {
                guard !p.removed, p.mind?.own == true, v.node.parent != nil else {
                    leaving[i] = nil
                    continue
                }
                if !near(p.pos, 90) || p.fig.node.isHidden || v.speed >= 0.1 { continue }
                if v.kind == .taxi && v.awake && dist(v.pos, p.pos) < 2.2 && !v.contains(p.pos, -0.1) && want.contains("taxi") {
                    take("taxi", p.pos, 1.0, headingOf(perp(v.fwd)), 4, 1.2, v)
                }
                if v.kind == .bus && v.contains(p.pos, 1.0) && !v.contains(p.pos, 0.1) && want.contains("bus") {
                    take("bus", p.pos, 1.0, headingOf(perp(v.fwd)), 6, 1.2, v)
                }
            }
            for p in g.peds where near(p.pos, 60) && !p.removed && !p.fig.node.isHidden {
                guard let m = p.mind else {
                    if want.contains("sip"), p.fig.scan?.reach[1] != nil, p.fig.scene == "sit",
                        !(p.fig.scan?.level[1].children.isEmpty ?? true), (p.fig.scan?.level[1].simdOrientation.angle ?? 0) > 0.55
                    {
                        take("sip", p.pos, 1.0, p.heading, 2.4, 0.8, p)
                    }
                    continue
                }
                if want.contains("door"), m.door >= 0, m.thru, dist(p.pos, g.city.doors[m.door].p) < 1.0 {
                    take("door", p.pos, 1.1, headingOf(g.city.doors[m.door].out), 3.6, 1.0, p)
                }
                if want.contains("tray"), m.own, !(p.fig.scan?.level[0].children.isEmpty ?? true) {
                    take("tray", p.pos, 1.1, p.heading, 2.9, 1.0)
                }
                if want.contains("smoke"), m.errand == .smoke, m.mode == .rest, let b = p.fig.scan, let l = b.lips,
                    simd_distance(b.wrist(1), l) < 0.24
                {
                    take("smoke", p.pos, 1.2, p.heading, 2.3, 0.95, p)
                }
                if want.contains("stall"), m.errand == .stall, m.mode == .rest { take("stall", p.pos, 1.2, p.heading + .pi, 4.4, 1.0, p) }
                if want.contains("wait"), m.errand == .bus, m.mode == .rest { take("wait", p.pos, 1.2, p.heading, 5, 1.0, p) }
                if want.contains("brolly"), rain > 0, m.v > 1, p.fig.scan?.reach[1] != nil {
                    take("brolly", p.pos, 1.3, p.heading, 3.4, 1.0, p)
                }
                if want.contains("shelter"), m.errand == .shelter, m.mode == .rest { take("shelter", p.pos, 1.3, p.heading, 4.2, 1.1, p) }
                if want.contains("phone"), m.errand == .phone, m.mode == .rest { take("phone", p.pos, 1.2, p.heading, 2.6, 1.0, p) }
                if want.contains("bag"), m.v > 1, !m.own, !(p.fig.scan?.level[0].children.isEmpty ?? true) {
                    take("bag", p.pos, 0.9, p.heading, 2.9, 0.8, p)
                }
                if want.contains("board"), m.errand == .bus, m.own { take("board", p.pos, 1.2, p.heading + .pi, 6.5, 1.3) }
            }
        }
        if want.contains("accident") { accident() }
        if f.count > 3 && !f[3].isEmpty {
            for name in want where name != "accident" { check(got[name, default: 0] > 0, "found \(name)") }
        }
        log("stops: " + g.traffic.log.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        log("found: " + want.map { "\($0) \(got[$0, default: 0])" }.joined(separator: ", "))
    }
    /// a shot is fired, and later somebody is knocked down: what those around do, as pictures over time and as numbers
    static func fright(_ a: String) {
        let hour = Float(a.split(separator: ";").first ?? "") ?? 13
        begin()
        Body.grasp = 250
        stage(hour, 0)
        sim(20)
        if a.hasSuffix(";2") {
            accident()
            return
        }
        let at = g.player.pos
        var seen: [(Float, Int, Int, Int, Float)] = []
        func count(_ t: Float) {
            let q = g.peds.filter { $0.role == .civ && !$0.mission }
            seen.append(
                (
                    t, q.filter { $0.state == .flee }.count, q.filter { $0.state == .hands }.count,
                    q.filter { $0.state == .walk && dist($0.pos, at) < 40 }.count,
                    q.filter { $0.state == .flee }.map { $0.speed }.max() ?? 0
                ))
        }
        frame("f0", V3(66, -11, 2.0), V3(90, -10, 1.0), 60)
        g.panic(at, 38)
        var t: Float = 0
        for k in 0..<40 {
            sim(0.5)
            t += 0.5
            count(t)
            if k == 1 || k == 3 || k == 7 || k == 29 { frame("f\(t)", V3(66, -11, 2.0), V3(90, -10, 1.0), 60) }
        }
        log("after a shot, seconds: running / hands up / walking within 40 m / fastest")
        log(
            seen.enumerated().filter { $0.offset % 3 == 0 || $0.offset < 6 }.map {
                String(format: "%.1f: %d/%d/%d/%.1f", $0.element.0, $0.element.1, $0.element.2, $0.element.3, $0.element.4)
            }.joined(separator: "  "))
        sim(60)
        accident()
    }
    static func accident() {
        guard
            let p = g.peds.filter({
                $0.role == .civ && $0.state == .walk && $0.mind?.mode == .way && $0.spot < 0 && dist($0.pos, g.player.pos) < 35
                    && dist($0.pos, g.player.pos) > 8 && abs(Street.n($0.pos)) > 9 && Street.s($0.pos) > 80
            }).min(by: { dist($0.pos, g.player.pos) < dist($1.pos, g.player.pos) })
        else {
            check(false, "nobody to knock down")
            return
        }
        p.knock(Street.d * 3, 2, 400)
        log(String(format: "knocked down at s %.0f n %.0f, out %@", Street.s(p.pos), Street.n(p.pos), "\(p.out)"))
        g.panic(p.pos, 10)
        for k in 0..<8 {
            sim(6)
            let w: [Ped] = g.peds.filter { $0.mind?.errand == .watch }
            log(
                String(
                    format: "%.0f s later: %d onlookers (%d standing), %d running, troubles %d", Float(k + 1) * 6, w.count,
                    w.filter { $0.mind?.mode == .rest }.count, g.peds.filter { $0.state == .flee }.count, g.life.troubles.count)
                    + w.map { String(format: " [%@ %.1f m, stuck %.1f]", "\($0.mind!.mode)", dist($0.pos, $0.mind!.goal), $0.mind!.stuck) }
                    .joined())
            if k == 2 || k == 3 || k == 4 {
                let s = Street.s(p.pos), n = Street.n(p.pos)
                var best = V3(s - 5.5, n < 0 ? n + 3.2 : n - 3.2, 1.9), top = -1e9 as Float
                for a in 0..<16 {
                    for d in [Float(4.4), 5.6] {
                        let q = V2(s, n) + V2(cos(Float(a) * 0.3927), sin(Float(a) * 0.3927)) * d, at = Street.at(q.x, q.y)
                        func free(_ t: V2) -> Bool {
                            var x: Float = 0
                            while x < 0.93 {
                                let z = mix2(at, t, x)
                                if g.city.resolve(z, 0.12) != nil || g.vehicles.contains(where: { $0.contains(z, 0.1) }) { return false }
                                x += 0.04
                            }
                            return true
                        }
                        if g.city.insideBuilding(at) || !free(p.pos) { continue }
                        let z =
                            Float(w.filter { $0.mind?.mode == .rest && dist($0.pos, at) > 1.6 && free($0.pos) }.count) - (d > 5 ? 0 : 0.2)
                        if z > top {
                            top = z
                            best = V3(q.x, q.y, 2.0)
                        }
                    }
                }
                frame("g\(k)", best, V3(s, n, 0.8), 58)
            }
        }
    }
    static func costs() {
        log(
            String(
                format: "cost per step: deciding %.3f ms, moving bodies %.3f ms, drivers %.3f ms, filling the street %.3f ms",
                g.cost[0] / Double(max(ticks, 1)) * 1000, g.cost[1] / Double(max(ticks, 1)) * 1000,
                g.cost[2] / Double(max(ticks, 1)) * 1000, g.cost[3] / Double(max(ticks, 1)) * 1000))
    }
}

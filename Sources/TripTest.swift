import Foundation
import simd

/// How the missions are driven: `drive missions [0,2,3] [5]` plays them (all, or the ones named), five times over, without pictures and counts what costs time. Needs no picture, so it runs in the lane for calculations.
extension SelfTest {
    private struct Trip {
        var t: Float = 0, stand: Float = 0, far: Float = 0, top: Float = 0, hits: [(Float, V2, String)] = [], was: Float = 0, id = -1,
            health: Float = 100
    }
    private static var trip = Trip()
    /// what stands next to a place: another car, a kind of shape, or nothing
    static func beside(_ v: Vehicle) -> String {
        if let o = g.vehicles.first(where: { o in
            o !== v && dist(o.pos, v.pos) < o.hl + v.hl + 0.5
                && (v.corners().contains { o.contains($0, 0.35) } || o.corners().contains { v.contains($0, 0.35) })
        }) {
            return "\(o.kind) \(o.driver.map { "\($0.mode)" } ?? "parked")"
        }
        var b: (Float, String) = (0.4, "?")
        let c: City = g.city
        for p in v.corners() + [v.pos + v.fwd * v.hl, v.pos - v.fwd * v.hl] {
            for i in c.colGrid[City.key(p, City.gs)] ?? [] {
                let q = c.cols[i]
                if q.kind == 0 {
                    let P = c.polys[q.poly]
                    if polyContains(P, p) {
                        b = (0, "house")
                        continue
                    }
                    for k in P.indices {
                        let d = dist(closestOnSeg(P[k], P[(k + 1) % P.count], p).0, p)
                        if d < b.0 { b = (d, "house") }
                    }
                } else {
                    let d = dist(q.kind == 1 ? q.a : closestOnSeg(q.a, q.b, p).0, p) - q.r
                    if d < b.0 { b = (d, q.kind == 1 ? String(format: "post %.2f", q.r) : "bar") }
                }
            }
        }
        return b.1
    }
    static func trips(_ a: String, _ times: Int) {
        blind = true
        let l = a.split(separator: ",").compactMap { Int($0) }
        guard times > 0, l.count == a.split(separator: ",").count else { stop("expected mission numbers and a positive repeat count") }
        if !l.isEmpty { chosen = Set(l) }
        var last = -1, sum: [String] = [], trace = "", n10 = 0
        let write = ProcessInfo.processInfo.environment["TRACE"] != nil
        func close() {
            let q = trip
            if q.t > 1 {
                sum.append(
                    String(
                        format:
                            "trip %d: driven %.0f s, %.0f m, mean %.1f m/s, top %.0f km/h, standing %.0f s, hits %d, %.0f m/s in all (%@)",
                        last + 1, q.t, q.far, q.far / q.t, q.top * 3.6, q.stand, q.hits.count, q.hits.reduce(0) { $0 + $1.0 },
                        Dictionary(grouping: q.hits) { $0.2 }.map { "\($0.value.count) \($0.key)" }.sorted(by: >).joined(separator: ", ")))
            }
            trip = Trip()
        }
        probe = {
            let M = g.missions!
            if M.index != last {
                close()
                last = M.index
            }
            guard let v = g.player.vehicle, M.active, !M.freeze else {
                trip.id = -1
                return
            }
            let s = len(v.vel)
            if trip.id != v.id {
                trip.id = v.id
                trip.was = s
                return
            }
            trip.t += 1 / 60
            trip.far += s / 60
            trip.top = max(trip.top, s)
            if s < 0.8 { trip.stand += 1 / 60 }
            if trip.was - s > 2.5 { trip.hits.append((trip.was - s, v.pos, beside(v))) }
            trip.was = s
            if write {
                n10 += 1
                if n10 % 6 == 0 {
                    let i = g.input
                    trace += String(
                        format: "%d,%.1f,%.2f,%.2f,%.3f,%.2f,%.2f,%.2f,%.2f\n", last + 1, trip.t, v.pos.x, v.pos.y, v.heading, v.speed,
                        i.rt - i.lt, i.lx, v.yaw)
                }
            }
        }
        let t0 = Date()
        var n = 0
        for _ in 0..<times where Date().timeIntervalSince(t0) < 130 {
            n += 1
            g.missions.clean()
            g.missions.index = 0
            g.mode = .play
            missions()
            close()
            last = -1
            sum.forEach { log($0) }
            sum = []
        }
        probe = nil
        log("passes \(n)")
        if write { try? trace.write(toFile: out + "/trace.csv", atomically: true, encoding: .utf8) }
    }
}

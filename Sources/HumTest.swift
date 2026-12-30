import Foundation
import simd

/// `town hums`: stands at known places of the 6th, looks which recording of the town plays there, and writes down what is heard.
/// With `PANAME_SOUNDS=<sounds.pack>` it uses the recordings, without them the hum made in code.
extension SelfTest {
    static func hums(_ t: Town) {
        begin()
        g.audio.filled.wait()
        townSaving()
        guard !t.invented, let S = g.audio.scene else { return check(false, "town hums needs the Paris plan") }
        let R = g.city.roads, germain = V2(1160, 263)
        g.rain = 0
        g.fixedRain = 0
        func middle(_ e: Int) -> V2 { mix2(R.nodes[R.edges[e].a].p, R.nodes[R.edges[e].b].p, 0.5) }
        func along(_ e: Int) -> V2 { norm(R.nodes[R.edges[e].b].p - R.nodes[R.edges[e].a].p) }
        /// the pavement beside the middle of the nearest road that suits
        func beside(_ p: V2, _ ok: (Int) -> Bool) -> V2? {
            let l = R.edges.indices.filter { !R.edges[$0].dead && dist(R.nodes[R.edges[$0].a].p, R.nodes[R.edges[$0].b].p) > 40 && ok($0) }
            for i in l.sorted(by: { dist(middle($0), p) < dist(middle($1), p) }).prefix(12) {
                for s in [Float(1), -1] {
                    let q = middle(i) + perp(along(i)) * s * (R.edges[i].w / 2 + 1.6)
                    if t.what(q) == .walk { return q }
                }
            }
            return nil
        }
        let big = R.edges.indices.filter { R.edges[$0].cls >= 2 }.map(middle)
        /// the nearest spot on a ground of this kind, on a grid of four metres, with something true about it
        func ground(_ k: Ground, _ p: V2, _ reach: Float, _ ok: (V2) -> Bool = { _ in true }) -> V2? {
            var best: V2?
            for x in stride(from: -reach, through: reach, by: 4) {
                for z in stride(from: -reach, through: reach, by: 4) {
                    let q = p + V2(x, z)
                    if t.what(q) == k && dist(q, p) < (best.map { dist($0, p) } ?? reach) && ok(q) { best = q }
                }
            }
            return best
        }
        t.arrive(germain, whole: true)
        let places: [(String, V2?, V2, Float, CityBed.Place)] = [
            ("boulevard_noon", beside(germain) { R.edges[$0].cls >= 3 && R.edges[$0].w >= 10 }, germain, 12.5, .boulevard),
            (
                "side_day", beside(germain) { e in R.edges[e].cls <= 1 && R.edges[e].w < 8 && !big.contains { dist($0, middle(e)) < 70 } },
                germain, 15, .street
            ), ("side_evening", nil, germain, 21, .street), ("side_night", nil, germain, 2, .street),
            ("sulpice_day", V2(1073, 588), V2(1073, 588), 15, .square), ("sulpice_evening", nil, V2(1073, 588), 21, .square),
            ("luxembourg_day", V2(1358, 1065), V2(1358, 1065), 15, .garden), ("luxembourg_noon", nil, V2(1358, 1065), 12.1, .garden),
            ("conti_day", V2(1370, -160), V2(1370, -160), 17, .quay), ("yard_day", nil, germain, 15, .courtyard)
        ]
        var last: V2?, loud: [String: Float] = [:]
        for (n, p, around, hour, want) in places {
            var q = p ?? last ?? around
            t.arrive(q, whole: true)
            switch n {
            case "sulpice_day": q = ground(.square, q, 60) { dist($0, V2(1073, 588)) > 14 } ?? q
            case "luxembourg_day": q = (ground(.sand, q, 80) { dist($0, V2(1358, 1065)) > 24 }) ?? q
            case "conti_day":
                q =
                    ground(.walk, q, 60) { p in
                        guard let water = t.bank?.shore(p) else { return false }
                        return dist(water, p) < 25
                    } ?? q
            case "yard_day":
                guard
                    let y = ground(
                        .yard, around, 160,
                        { y in
                            let far = (0..<12).map { g.city.raycast(y, y + headingVec(Float($0) / 12 * 2 * .pi) * 40) }
                            return far.allSatisfy { $0 < 1 } && far.reduce(0, +) < 5
                        })
                else {
                    log("no closed yard near Saint-Germain")
                    continue
                }
                q = y
            default: break
            }
            last = q
            solos = []
            g.sky.hour = hour
            g.sky.stale = true
            put(q, 0)
            // one car at night would be louder than the whole street
            let empty = n == "side_night"
            g.popT = 0
            _ = record(CityBed.patience + CityBed.fade + 5, solo: false) { _ in if empty { deserted(q) } }
            S.record = true
            let (s, parts) = record(12) { _ in if empty { deserted(q) } }
            s.write(out + "/hum_\(n).wav")
            let here = CityBed.place(S.spot()), m = g.audio.mixer, f = m.frame
            func name(_ r: Int32) -> String { m.streams?.pack.index.reels[Int(r)].name ?? "?" }
            var names: [String] = [], spots: [String] = []
            for k in 0..<2 {
                let l = f.pointee.feeds[Feeds.town + k]
                if l.reel >= 0 && l.level > 0.5 { names.append(name(l.reel)) }
            }
            for k in 0..<Int(f.pointee.slots) where m.slot[k].kind == .reel && m.slot[k].gain > 0 { spots.append(name(m.slot[k].key)) }
            loud[n] = s.lufs
            let hand = 20 * log10f(m.hand), alone = parts[1].lufs + 93
            log(
                String(format: "%@ at (%.0f, %.0f), %.1f h: %.1f LUFS, far town %.0f dB(A), ", n, q.x, q.y, hour, s.lufs, S.level)
                    + String(format: "alone %.0f, volume hand %+.1f dB; ", alone, hand)
                    + "\(word(t.what(q))), bed \(names.isEmpty ? "made in code" : names.joined(separator: " + ")), "
                    + "spots \(spots.joined(separator: ", "))")
            check(s.lufs > -48, String(format: "\(n) can be heard: %.1f LUFS (-48)", s.lufs))
            check(here == want, "\(n) is a \(here) (\(want))")
            check(s.finite && 20 * log10f(s.truePeak) < -1, "\(n) does not clip")
        }
        if let a = loud["boulevard_noon"], let b = loud["side_night"] {
            check(a - b > 12, String(format: "a side street at night lies %.1f dB below the boulevard at noon (12)", a - b))
        }
        if let s = g.audio.mixer.streams { check(s.broken == 0 && s.refused == 0, "every recording found a place and could be read") }
        let c = took.sorted()
        if !c.isEmpty {
            log(
                String(
                    format: "sound costs %.0f us for 512 samples, %.0f at worst of 100 (1740)", c.reduce(0, +) / Double(c.count),
                    c[c.count * 99 / 100]))
        }
    }
}

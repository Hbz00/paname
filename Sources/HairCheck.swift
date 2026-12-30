import Foundation
import Metal
import simd

/// Measurements on the strips that survived packing, including people read from disk.
private struct HairCheck {
    var roots = 0, broad = 0, whiskers = 0, wide = 0, crowded = 0, ends = 0, blunt = 0, wrong = 0, strips = 0
    var cheeks = [0, 0, 0, 0], jaw = [0, 0, 0, 0]
    var locs = 0, gaps = 0, narrowest = 255, widest = 0, turn: Float = 180

    mutating func read(_ w: Persona, _ h: HairGeo, _ skin: Hair.Skin) {
        let key = Hair.line(w), back = Hair.recede(w)
        for b in h.batches {
            let r = (b.row.0.contents() + b.row.1).assumingMemoryBound(to: HairGeo.Row.self)
            let cards = (b.card.0.contents() + b.card.1).assumingMemoryBound(to: HairGeo.Card.self)
            let n = b.rows
            func point(_ i: Int) -> V3 { V3(Float(r[i].x), Float(r[i].y), Float(r[i].z)) }
            // A gap means at least 1 mm of air to every other axis, after allowing for both radii.
            func clear(_ i: Int, _ j: Int) -> Bool {
                let p = point(j)
                for k in 0..<b.cards where k != i {
                    var a = point(k * n)
                    for m in (k * n + 1)..<((k + 1) * n) {
                        let z = point(m), d = z - a
                        let t = clampf(simd_dot(p - a, d) / max(1e-12, simd_length_squared(d)), 0, 1)
                        let width = mix(Float(r[m - 1].w), Float(r[m].w), t)
                        if simd_distance(p, a + d * t) < 0.001 + 0.00005 * (Float(r[j].w) + width) { return false }
                        a = z
                    }
                }
                return true
            }
            for i in 0..<b.cards {
                let j = i * n, card = cards[i], last = j + n - 1
                strips += 1
                if r[j].v != 0 || r[last].v != 255 || ((b.kind == .short || b.kind == .beard) && n != 4) { wrong += 1 }
                let uv = skin.uv(point(j) + h.c)
                if b.kind == .beard {
                    whiskers += 1
                    if r[j].w > 12 { wide += 1 }
                    if card.n > 2 { crowded += 1 }
                    guard let uv = uv else { continue }
                    // Equal areas in the face map, in 3 mm bands from the outside in. Exclude the mouth and sideburns.
                    let a = abs(uv.x - 0.5), y = uv.y + a * 0.30
                    let top = (y - 0.377) * 490, low = (0.522 - y) * 490
                    if a > 0.08 && a < 0.155 && top >= 0 && top < 12 { cheeks[Int(top / 3)] += 1 }
                    if a < 0.155 && low >= 0 && low < 12 { jaw[Int(low / 3)] += 1 }
                    continue
                }
                if let uv = uv, abs(HeadMaps.depth(key, uv) + back) <= 0.015 {
                    roots += 1
                    if (j...last).contains(where: { r[$0].w > 15 }) { broad += 1 }
                }
                guard b.kind == .long else { continue }
                if [.bob, .long, .wavy].contains(w.style) {
                    ends += 1
                    if r[last].w > 3 { blunt += 1 }
                }
                if w.style != .locs { continue }
                locs += 1
                // The shader turns the normal by asin(x * fill) to each side of the centre.
                let round = card.look == Hair.Look.rope.rawValue || card.look == Hair.Look.braid.rawValue
                turn = min(turn, round ? asin(Float(card.fill) / 255) * 360 / .pi : 0)
                var free = 0
                for m in (j + 1)..<last {
                    narrowest = min(narrowest, Int(r[m].w))
                    widest = max(widest, Int(r[m].w))
                    if m >= j + n / 2 && clear(i, m) { free += 1 }
                }
                if free * 2 > n - n / 2 - 1 { gaps += 1 }
            }
        }
    }
}

extension SelfTest {
    static func hairCheck(_ c: Cast) {
        // Before this change, HairGeo.tris at 1 and 2.5 m. Locs lose more long strips than short ones.
        let before: [String: (Int, Int)] = [
            "f0": (159256, 90656), "m0": (143582, 80102), "f1": (40370, 40370), "m1": (93050, 38590),
            "f2": (122118, 45818), "m2": (105412, 50212), "f3": (156272, 88022), "m3": (39472, 39472),
            "f4": (117534, 67978), "m4": (60838, 36044), "f5": (100438, 57980), "m5": (97234, 36070),
            "f6": (159096, 90496), "m6": (112200, 57600), "f7": (118992, 68708), "m7": (51312, 51312),
            "f8": (111090, 63770), "m8": (17784, 17784), "f9": (162672, 94072), "m9": (112824, 58490),
            "f10": (39752, 39752), "m10": (93854, 39254), "f11": (113750, 42300), "m11": (105742, 50566),
            "f12": (161046, 92596), "m12": (52594, 52594), "f13": (160564, 92214), "m13": (110444, 55928),
            "f14": (42006, 31490), "m14": (97072, 35890), "f15": (156310, 87760), "m15": (43730, 27836),
            "f16": (119066, 68548), "m16": (94664, 35264), "f17": (136316, 50748), "m17": (97190, 36062),
            "f18": (68690, 40140), "m18": (13564, 13564), "f19": (118896, 68612), "m19": (111042, 56442),
            "f20": (113764, 78484), "m20": (163026, 99954), "f21": (160418, 91918), "m21": (88540, 33364),
            "f22": (117618, 68010), "m22": (30786, 30786), "f23": (111718, 64190), "m23": (17280, 17280),
            "zelie": (300870, 206334), "baron": (104546, 49346), "gustave": (28722, 28722), "vesper": (116008, 66478),
            "goon": (24360, 24360), "cop": (39832, 17698), "waiter0": (111076, 49876), "waiter1": (158428, 90378),
            "waiter2": (43298, 31418), "keeper0": (159636, 91036), "keeper1": (141978, 79578), "keeper2": (44280, 17658),
            "keeper3": (160178, 91378), "keeper4": (105460, 50284), "keeper5": (261252, 179820), "bus0": (92498, 38038),
            "bus1": (117390, 67496), "zelie~helmet": (148628, 100460)
        ]
        var test = HairCheck(), bytes = 0, extra: [Int] = []
        let all = Sketch.persons("all") + Crowd.waiters + Crowd.keepers + Crowd.bus + [Body.helmeted(Crowd.zelie)]
        c.prepare(all)
        for w in all {
            guard let f = c.finished([w]).first, let h = f.hair, let g = f.geo.first, let old = before[w.name] else {
                return check(false, "missing hair or baseline for \(w.name)")
            }
            let p = (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self)
            test.read(w, h, Hair.Skin(Array(UnsafeBufferPointer(start: p, count: g.vn)), g.order(g.opaque)))
            // Closet pads each array separately, including the batch and mane headers.
            func stored(_ n: Int) -> Int { 16 + (n + 15) / 16 * 16 }
            bytes += stored(8)
            for b in h.batches { bytes += stored(12) + stored(b.rows * b.cards * 12) + stored(b.cards * 8) }
            for m in h.manes { bytes += stored(m.dots * 16) + stored(m.count * 2) }
            extra.append(max(h.tris(1) - old.0, h.tris(2.5) - old.1))
        }
        // Before, 25,486 wide roots, 42,979 wide beard strips and 18,734 blunt ends.
        check(test.roots > 0 && test.broad == 0, "\(test.broad)/\(test.roots) strips over 1.5 mm within 15 mm of the hairline")
        check(test.whiskers > 0 && test.wide == 0, "\(test.wide)/\(test.whiskers) beard strips over 1.2 mm")
        // Before, 39,597 strips had more than two hairs.
        check(test.crowded == 0, "\(test.crowded) beard strips with more than two hairs")
        check(test.ends > 0 && test.blunt == 0, "\(test.blunt)/\(test.ends) bob and long hair tips over 0.3 mm")
        // Before, 718, 661, 547, 345 on the cheek and 1747, 1600, 1203, 729 below the jaw.
        for (region, bands) in [("on the cheek", test.cheeks), ("under the jaw", test.jaw)] {
            let falls = zip(bands, bands.dropFirst()).allSatisfy { $0 < $1 }
            check(falls, "beard roots per 3 mm band \(region), inside out \(Array(bands.reversed()))")
        }
        // Before, 4.6–11.1 mm, 24/509 clear. The turn stored in fill was 0° because the shader supplied it directly.
        let width = String(format: "%.1f–%.1f", Float(test.narrowest) / 10, Float(test.widest) / 10)
        check(
            test.locs > 0 && test.narrowest >= 60 && test.widest <= 100 && test.turn >= 140,
            "loc bodies \(width) mm, minimum normal turn \(Int(test.turn)) degrees")
        check(test.locs > 0 && test.gaps * 5 >= test.locs * 4, "\(test.gaps)/\(test.locs) locs clear for most of the lower half")
        // Before, zero mismatches. The packer also checks every strip before it can be omitted.
        check(test.wrong == 0, "\(test.wrong)/\(test.strips) strips with the wrong point count")
        // Before, 35,355,648 bytes and 105,749 triangles on average at 1 m.
        let delta = bytes - 35_355_648, peak = extra.max() ?? 0
        check(delta <= 10_000_000, "\(delta) extra hair bytes for \(all.count) people")
        check(peak <= 12_000, "\(peak) extra hair triangles at most per person close up")
        // Before, zero added triangles. The renderer times hair together with the rest of the pass.
        let twelve = extra.sorted(by: >).prefix(12).reduce(0, +)
        check(twelve <= 12 * 12_000, "\(twelve) extra triangles for 12 close people, \(twelve / 80) Mtri/s needed for 0.08 ms")
        if let time = ProcessInfo.processInfo.environment["HAIR12_DELTA_MS"].flatMap(Double.init) {
            check(time <= 0.08, "measured change for 12 close people \(time) ms")
        }
    }
}

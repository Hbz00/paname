import Foundation
import Metal
import simd

/// Measurements on the finished skin, in millimetres, before posing.
enum FaceCheck {
    // Read the same packed 1024-square map the shader samples.
    static func relief(_ tile: [UInt8], _ pores: [UInt8]) {
        func depth(_ x: Int, _ y: Int) -> Float { Float(255 - tile[(y * 1024 + x) * 4 + 2]) / 204 }
        func peak(_ xs: Range<Int>, _ ys: Range<Int>) -> Float {
            var high: Float = 0
            for y in ys {
                for x in xs { high = max(high, depth(x, y)) }
            }
            return high
        }
        // Previously .417, .358 and .544 mm of dark creases. Only one peak at column 636.
        let forehead = peak(380..<644, 134..<235), eye = peak(615..<682, 259..<328), frown = peak(520..<534, 239..<270)
        let tips = (260..<330).filter { y in
            let h = depth(636, y)
            return h > 0.03 && h > depth(636, y - 1) && h >= depth(636, y + 1)
        }
        SelfTest.check((0.15...0.23).contains(forehead) && frown == 0, "forehead peak \(forehead) mm, frown ink \(frown)")
        SelfTest.check((0.11...0.19).contains(eye) && (3...5).contains(tips.count), "outer eye peak \(eye) mm, fan peaks \(tips)")
        // The five fine ridges and hollows had no relief separate from the scan.
        let lip = Complexion.rimHeight(V2(0, 0.391)), bead = Complexion.rimHeight(V2(0, 0.401))
        let wing = Complexion.rimHeight(V2(0.035, 0.348)), rim = Complexion.rimHeight(V2(0.0245, 0.3573))
        let ear = Complexion.rimHeight(V2(0.257, 0.304))
        SelfTest.check((0.4...0.6).contains(lip) && (0.35...0.55).contains(bead), "lip border \(lip) mm, bead \(bead) mm")
        SelfTest.check(wing < -0.55 && rim > 0.32 && ear > 0.55, "wing groove \(wing) mm, rim \(rim) mm, ear rim \(ear) mm")
        // Above the bow, at least 3 mm from its edge. Previously 0.162 RMS even at zero age, furrows 0.299 mm deep.
        func power(_ pixels: [UInt8], _ i: Int) -> Float {
            let x = Float(pixels[i]) - 128, y = Float(pixels[i + 1]) - 128
            return x * x + y * y
        }
        let grain = stride(from: 0, to: pores.count, by: 4).reduce(Float(0)) { $0 + power(pores, $1) }
        let ordinary = sqrt(grain / Float(pores.count / 4)) * 0.90 / 255
        var sum: Float = 0, count = 0
        for x in 461..<563 {
            let a = abs((Float(x) + 0.5) / 1024 - 0.5), d = (a - 0.012) / 0.008
            let bow = 0.391 - 0.003 * exp(-d * d) + 0.015 * (a / 0.049) * (a / 0.049)
            for y in 387..<410 where (Float(y) + 0.5) / 1024 < bow - 0.006 {
                sum += power(tile, ((y + 560) * 1024 + x + 128) * 4)
                count += 1
            }
        }
        let young = sqrt(sum / Float(count)) * 2.2 / 255, old = peak(461..<563, 387..<401)
        SelfTest.check(young <= ordinary, "above lip at zero age, RMS slope \(young), pore grain \(ordinary)")
        SelfTest.check((0.075...0.105).contains(old), "old upper lip furrows \(old) mm")
        // Ten texels above half depth across this row, with a 0.020 mm line down the middle.
        let width = (461..<563).filter { depth($0, 398) > old * 0.5 }.count, centre = peak(510..<514, 387..<401)
        SelfTest.check((1...7).contains(width) && centre == 0, "upper lip furrows span \(width) texels at half depth, centre \(centre) mm")
        // Previously .302, .410 and .190 in the blood map.
        let nose = Complexion.zone(V2(0.5, 0.346)).x, ala = Complexion.zone(V2(0.527, 0.347)).x
        let cheek = Complexion.zone(V2(0.592, 0.344)).x
        SelfTest.check(
            (0.20...0.23).contains(nose) && (0.20...0.24).contains(ala) && (0.10...0.12).contains(cheek),
            "blood at nose \(nose), wing \(ala), cheek \(cheek)")
        // No targeted repair on either side or at the mouth.
        let patches = [
            HeadMaps.repair("f11", V2(0.275, 0.399)), HeadMaps.repair("f11", V2(0.728, 0.409)),
            HeadMaps.repair("f08", V2(0.451, 0.410)), HeadMaps.repair("f11", V2(0.451, 0.410))
        ]
        SelfTest.check(patches.min() == 1 && HeadMaps.repair("f11", V2(0.5, 0.41)) == 0, "ear and lip repair coverage \(patches)")
    }

    static func shade(_ w: Persona, _ hair: HairGeo?, _ v: UnsafeBufferPointer<PV>) {
        guard w.name == "f13" || w.name == "m23" else { return }
        let shade = Complexion.HairShade(hair, w.style)
        var brow: Float = 0, side: Float = 0, neck: Float = 0
        for p in v {
            let d = shade.shade(p)
            if p.v > 0.48 {
                neck = max(neck, d)
            } else if abs(p.u - 0.5) > 0.14 {
                side = max(side, d)
            } else if p.v > 0.12 {
                brow = max(brow, d)
            }
        }
        // Previously zero extra contact shade at all three sites.
        let peak = max(brow, side, neck)
        let ok = w.style == .bald ? peak == 0 : peak <= 0.25 && min(brow, side, neck) > 0.01
        SelfTest.check(ok, "\(w.name) hair shade at forehead, temple and neck \(brow), \(side), \(neck)")
        guard w.name == "f13", let hair else { return }
        var light = 255, points = 0
        for b in hair.batches where b.kind != .beard {
            let r = (b.row.0.contents() + b.row.1).assumingMemoryBound(to: HairGeo.Row.self)
            for i in 0..<(b.cards * b.rows) {
                let q = r[i]
                if abs(Float(q.x)) > 0.070 && (-0.122 ... -0.032).contains(Float(q.y)) && Float(q.z) < -0.016 {
                    light = min(light, Int(q.ao))
                    points += 1
                }
            }
        }
        // Previously 37/255 in 4,425 samples.
        SelfTest.check(points > 0 && light >= 120, "f13 least light behind ear \(light)/255 over \(points) hair samples")
    }

    struct Profile {
        let front, above, height, angle, thirds, jaw, turn: Float
        var projectionOK: Bool { (14...20).contains(front) }
        var riseOK: Bool { (8...14).contains(above) }
        var angleOK: Bool { (90...118).contains(angle) }
    }

    static func profile(_ v: UnsafeBufferPointer<PV>, _ order: [UInt32], _ eye: Float) -> Profile? {
        var line: [(uv: Float, p: V2)] = []
        func edges(neck: Bool = false, _ visit: (PV, PV) -> Void) {
            for i in stride(from: 0, to: order.count, by: 3) {
                let a = v[Int(order[i])]
                let kind = a.aux >> 24
                if kind != Cast.Kind.face.rawValue << 4 && !(neck && kind == Cast.Kind.hand.rawValue << 4 | 2) { continue }
                let b = v[Int(order[i + 1])], c = v[Int(order[i + 2])]
                visit(a, b)
                visit(b, c)
                visit(c, a)
            }
        }
        // Cut at the UV midline so a crooked nose stays in the section.
        edges { a, b in
            guard (a.u < 0.5) != (b.u < 0.5) else { return }
            let t = (0.5 - a.u) / (b.u - a.u)
            line.append((mix(a.v, b.v, t), mix2(V2(a.pz, a.py), V2(b.pz, b.py), t)))
        }
        line.sort { $0.uv < $1.uv }
        let crest = line.filter { (0.326...0.359).contains($0.uv) }
        var turn: Float = 0
        for i in crest.indices where (0.334...0.352).contains(crest[i].uv) {
            let b = crest[i].p
            guard let a = crest[..<i].last(where: { simd_distance($0.p, b) > 0.001 }),
                let c = crest[(i + 1)...].first(where: { simd_distance($0.p, b) > 0.001 })
            else { continue }
            let u = b - a.p, v = c.p - b
            turn = max(turn, atan2(abs(cross2(u, v)), simd_dot(u, v)) * 180 / Float.pi)
        }
        func at(_ v: Float) -> V2? {
            guard let a = line.last(where: { $0.uv < v }), let b = line.first(where: { $0.uv >= v }), b.uv - a.uv < 0.02 else {
                return nil
            }
            return mix2(a.p, b.p, (v - a.uv) / (b.uv - a.uv))
        }
        // Follow the chin down to the tangent where it turns back under the jaw.
        guard let root = line.filter({ (0.24...0.30).contains($0.uv) }).min(by: { $0.p.x < $1.p.x })?.p,
            let tip = line.filter({ (0.30...0.37).contains($0.uv) }).max(by: { $0.p.x < $1.p.x })?.p,
            let chin = line.filter({ (0.45...0.52).contains($0.uv) }).min(by: { $0.p.y - 0.5 * $0.p.x < $1.p.y - 0.5 * $1.p.x })?.p,
            let base = at(0.372), let lip = at(0.390), eye > base.y
        else { return nil }

        // Intersect both sides at each height. Skip the ears and the flare into the shoulders.
        var left = [Float](repeating: 0, count: 56), right = left
        edges(neck: true) { p, q in
            let (a, b) = p.py > q.py ? (p, q) : (q, p)
            let start = (chin.y - a.py) * 1000, end = (chin.y - b.py) * 1000
            guard end > start, start <= 55, end >= -15 else { return }
            func cross(_ mm: Int, _ i: Int) {
                let t = (Float(mm) - start) / (end - start)
                let uv = V2(abs(mix(a.u, b.u, t) - 0.5), mix(a.v, b.v, t))
                if simd_length((uv - V2(0.262, 0.36)) / V2(0.05, 0.072)) < 1 { return }
                let x = mix(a.px, b.px, t)
                left[i] = min(left[i], x)
                right[i] = max(right[i], x)
            }
            if start <= -15 && end >= -15 { cross(-15, 0) }
            for i in stride(from: max(10, Int(ceil(start))), through: min(55, Int(floor(end))), by: 1) { cross(i, i) }
        }
        func width(_ i: Int) -> Float { right[i] - left[i] }
        guard let neck = (10...55).filter({ left[$0] < 0 && right[$0] > 0 }).map(width).min(),
            left[0] < 0, right[0] > 0
        else { return nil }
        // Angle at the base between the tip and the upper lip.
        let d = tip - base, l = lip - base
        let angle = atan2(abs(cross2(d, l)), simd_dot(d, l)) * 180 / Float.pi
        return Profile(
            front: d.x * 1000, above: d.y * 1000, height: (root.y - base.y) * 1000, angle: angle,
            thirds: (base.y - chin.y) / (eye - base.y), jaw: (width(0) - neck) * 1000, turn: turn)
    }

    struct Fine {
        var depth: [Float] = [], folds: [Float] = [], young: Float = 0, soft: Float = 0
        var channel: Float = 0, lid: Float = 0, bag: Float = 0, jaw: Float = 0, chin: Float = 0, muscle: Float = 0, throat: Float = 0
        var frames = 0, arms = 0, rims = Int.max, patches = 0
        var drop: [Float] = [], widths: [Float] = []
        var notch: Float = 0, sideNotch: Float = 0, rounded = 0, enamel = 0, hidden = 0

        mutating func measure(_ v: UnsafeBufferPointer<PV>, _ order: [UInt32], _ w: Persona, _ eye: V3) {
            let face = Cast.Kind.face.rawValue << 4, mouth = Cast.Kind.mouth.rawValue << 4
            let nose = v.filter { $0.aux >> 24 == face && abs($0.u - 0.5) < 0.035 && (0.34...0.37).contains($0.v) }
            for side: Float in [-1, 1] {
                func height(_ y: Float) -> Float {
                    let uv = V2(0.5 + side * 0.014, y)
                    guard let p = nose.min(by: { simd_distance_squared(uv, V2($0.u, $0.v)) < simd_distance_squared(uv, V2($1.u, $1.v)) })
                    else { return 0 }
                    return (p.py * 0.94 - p.pz * 0.34) * 1000
                }
                depth.append(height(0.354) - 0.5 * (height(0.346) + height(0.363)))
            }
            // Isolate the carved relief at actual vertex samples from the curvature of the underlying cheek.
            var fold: Float = 0
            for p in v where p.aux >> 24 == face {
                let a = abs(p.u - 0.5), d = Clay.detail(w, V2(p.u, p.v))
                if (0.365...0.397).contains(p.v) && (0.04...0.085).contains(a) { fold = max(fold, -d.z) }
                if (0.374...0.386).contains(p.v) && a < 0.006 { channel = max(channel, -d.z) }
                if p.v < 0.28 { lid = max(lid, -d.z) }
                if (0.3...0.32).contains(p.v) { bag = max(bag, d.z) }
                if (0.44...0.48).contains(p.v) && a > 0.115 { jaw = max(jaw, abs(d.x)) }
                if p.v > 0.51 { chin = max(chin, d.y) }
                if (0.55...0.60).contains(p.v) {
                    muscle = max(muscle, abs(d.x))
                    if !w.female && a < 0.015 { throat = max(throat, d.z) }
                }
            }
            if w.streetFace {
                if w.age <= smooth(38, 76, 45) { young = max(young, fold) }
                soft = max(soft, fold)
            } else if w.age >= smooth(38, 76, 50) {
                folds.append(fold)
            }
            if w.name == "m4" || w.name == "f7" {
                for t in stride(from: 0, to: order.count, by: 3) {
                    let a = v[Int(order[t])]
                    guard a.aux >> 24 == Cast.Kind.hand.rawValue << 4 | 2 else { continue }
                    let b = v[Int(order[t + 1])], c = v[Int(order[t + 2])]
                    if abs(a.u + b.u + c.u - 1.5) > 0.45 && a.v + b.v + c.v < 2.07 { patches += 1 }
                }
            }
            if let wear = w.outfit.first(where: { $0.kind == .glasses || $0.kind == .shades }) {
                frames += 1
                let frame = v.filter { q in
                    guard q.aux >> 28 == Cast.Kind.hard.rawValue && q.aux >> 24 & 15 < 2 else { return false }
                    let rgb = V3(Float(q.c & 255), Float(q.c >> 8 & 255), Float(q.c >> 16 & 255)) / 255
                    return simd_distance(rgb * rgb, wear.col) < 0.01 && abs(q.py - eye.y) < 0.04
                }
                for side: Float in [-1, 1] {
                    let half = frame.filter { $0.px * side > 0 }
                    rims = min(rims, half.filter { $0.u == 0 && $0.pz > eye.z && $0.v > 0.012 }.count)
                    if half.contains(where: { $0.pz < eye.z - 0.098 && $0.py < eye.y - 0.019 }) { arms += 1 }
                }
            }
            let top = v.filter { $0.aux >> 24 == mouth | 2 }
            let low = v.filter { $0.aux >> 24 == mouth && $0.u < 0.041 && abs($0.px) < 0.012 && abs($0.v - 0.812) < 0.08 }
            if let y = low.map(\.py).max(), let tip = top.filter({ abs($0.px) < 0.012 }).map(\.py).min() {
                drop.append((tip - y) * 1000)
            }
            for q in v where q.aux >> 24 == mouth {
                let t = (q.v - 0.809) / 0.066
                guard abs(t) < 1.25, (0.10...0.14).contains(q.u + 0.020 * t * t) else { continue }
                enamel += 1
                if q.c >> 16 & 255 == 255 { hidden += 1 }
            }
            if top.count == 365 {
                // Measure the enamel row along the bow, between neighbouring gaps.
                for j in 0..<6 {
                    let start = 4 * 73 + 36 + j * 6
                    var width: Float = 0
                    for i in start..<(start + 6) {
                        let a = top[i], b = top[i + 1]
                        width += simd_distance(V2(a.px, a.pz), V2(b.px, b.pz)) * 1000
                    }
                    widths.append(width)
                }
                for j in 0..<12 {
                    let start = 4 * 73 + j * 6
                    for step in [-1, 1] {
                        let i = start + 3 - step * 3
                        let first = (top[i].py - top[i + step].py) * 1000
                        let last = (top[i + step].py - top[i + 2 * step].py) * 1000
                        if first > last && last > 0 { rounded += 1 }
                        notch = max(notch, first + last)
                        if abs(i - 4 * 73 - 36) >= 12 { sideNotch = max(sideNotch, first + last) }
                    }
                }
            }
        }
    }

    struct Detail {
        var lengths = [[Float]](repeating: [], count: Refine.Zone.allCases.count)
        var gap: Float = 0, toothRoom: Float = 100, slit: Float = 0
        var wrong = 0, inside = 0, seams = 0, loose = 0, measured = 0
        var relaxed: Float = 0
        var near: [Int] = []
        var poles = Set<V2>()

        mutating func measure(
            _ v: UnsafeBufferPointer<PV>, _ order: [UInt32], _ w: Persona, _ eye: V3, _ level: Int, _ skin: UnsafeRawPointer,
            _ pose: [simd_float4x4]
        ) {
            func p(_ i: Int) -> V3 { V3(v[i].px, v[i].py, v[i].pz) }
            func uv(_ i: Int) -> V2 { V2(v[i].u, v[i].v) }
            func weights(_ i: Int) -> UInt64 {
                var b = skin.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self)
                // The shader stores spare bone numbers in slots of zero weight.
                for j in 0..<4 where b >> (32 + j * 8) & 255 == 0 { b &= ~(UInt64(255) << (j * 8)) }
                return b
            }
            let face = Cast.Kind.face.rawValue << 4, mouth = Cast.Kind.mouth.rawValue << 4
            var edges: [SIMD2<Int>: Int] = [:], lining = Set<Int>(), triangles = 0
            for t in stride(from: 0, to: order.count, by: 3) {
                let a = Int(order[t]), kind = v[a].aux >> 24
                guard kind == face || kind == mouth else { continue }
                triangles += 1
                let b = Int(order[t + 1]), c = Int(order[t + 2])
                if kind == mouth {
                    lining.formUnion([a, b, c])
                    continue
                }
                let u = (uv(a) + uv(b) + uv(c)) / 3, q = (p(a) + p(b) + p(c)) / 3
                if u.x < 0.21 && u.y > 0.59 && q.z > eye.z - 0.07 && q.y < eye.y - 0.03 { wrong += 1 }
                for (i, j) in [(a, b), (b, c), (c, a)] { edges[SIMD2(min(i, j), max(i, j)), default: 0] += 1 }
            }
            var rim = Set<Int>()
            for (edge, count) in edges {
                let i = edge.x, j = edge.y, u = (uv(i) + uv(j)) * 0.5
                if count == 1 && abs(u.x - 0.5) < 0.075 && abs(u.y - 0.405) < 0.02 { rim.formUnion([i, j]) }
                if level == 0, let zone = Refine.zone(u) { lengths[zone.rawValue].append(simd_distance(p(i), p(j)) * 1000) }
            }
            if rim.count < 4 || lining.isEmpty { return }
            seams += 1
            var upper: [Int] = [], lower: [Int] = []
            for i in rim {
                let j = lining.min { simd_distance_squared(p(i), p($0)) < simd_distance_squared(p(i), p($1)) }!
                gap = max(gap, 1000 * simd_distance(p(i), p(j)))
                if weights(i) != weights(j) { loose += 1 }
                if v[j].u < 0.070 { upper.append(i) } else { lower.append(i) }
            }
            guard level == 0 else { return }
            near.append(triangles)
            func opening(_ point: (Int) -> V3) -> Float? {
                let row = lower.map(point).sorted { $0.x < $1.x }
                var result: Float?
                for q in upper.map(point) {
                    guard let a = row.last(where: { $0.x <= q.x }), let b = row.first(where: { $0.x > q.x }) else { continue }
                    let y = mix(a.y, b.y, (q.x - a.x) / (b.x - a.x))
                    result = max(result ?? 0, (q.y - y) * 1000)
                }
                return result
            }
            func moved(_ i: Int) -> V3 {
                let word = weights(i), vertex = V4(p(i), 1)
                var q = V4.zero
                for shift in stride(from: 0, to: 32, by: 8) {
                    let amount = Float((word >> (32 + shift)) & 255) / 255
                    if amount > 0 { q += (pose[Int(word >> shift & 255)] * vertex) * amount }
                }
                return V3(q.x, q.y, q.z)
            }
            if let raw = opening(p), let posed = opening(moved) {
                measured += 1
                slit = max(slit, raw)
                relaxed = max(relaxed, posed)
            }
            let radius: Float = (w.female ? 0.0155 : 0.0181) * w.headSize
            var teeth: [V3] = [], lips: [V3] = []
            for i in v.indices {
                let kind = v[i].aux >> 24
                if kind == mouth | 2 || kind == mouth && Refine.dental(uv(i)) { teeth.append(p(i)) }
                if kind != face { continue }
                if abs(v[i].u - 0.5) < 0.08 && abs(v[i].v - 0.405) < 0.025 { lips.append(p(i)) }
                let side: Float = v[i].px > 0 ? 1 : -1
                let d = simd_distance(p(i), V3(side * eye.x, eye.y, eye.z) + w.eye(side).at)
                // Only the original socket poles belong inside.
                if d < radius && !poles.contains(uv(i)) { inside += 1 }
            }
            for t in teeth {
                for q in lips where abs(q.x - t.x) < 0.002 && abs(q.y - t.y) < 0.002 { toothRoom = min(toothRoom, (q.z - t.z) * 1000) }
            }
        }
    }

    static func boundary(_ b: Cast.Base) -> Set<SIMD2<Int32>> {
        var edges: [SIMD2<Int32>: Int] = [:]
        for t in b.code.indices where b.code[t] == Cast.Kind.face.rawValue << 4 || b.code[t] == Cast.Kind.mouth.rawValue << 4 {
            for i in 0..<3 {
                let a = b.weld[Int(b.tri[3 * t + i])], d = b.weld[Int(b.tri[3 * t + (i + 1) % 3])]
                if a != d { edges[SIMD2(min(a, d), max(a, d)), default: 0] += 1 }
            }
        }
        return Set(edges.compactMap { $0.value == 1 ? $0.key : nil })
    }
}

extension SelfTest {
    static func faceCheck() {
        guard let cast = Cast.shared else { return check(false, "profile needs the scan pack") }
        let people = (Sketch.persons("all") + Crowd.waiters + Crowd.keepers + Crowd.bus).sorted { $0.name < $1.name }
        cast.prepare(people + [Body.helmeted(Crowd.zelie)])
        var fine = FaceCheck.Fine(), shapes = FaceCheck.Shapes()
        var rows: [FaceCheck.Profile] = [], jaws = 0
        log("name        front    above   height   nose-lip°  lower/middle   jaw-neck (mm)")
        for w in people {
            let k = cast.skel(w.body)
            guard let item = cast.finished([w]).first, let g = item.geo.first else { return check(false, "missing head \(w.name)") }
            let v = UnsafeBufferPointer(start: (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self), count: g.vn)
            guard let p = FaceCheck.profile(v, g.order(g.opaque), k.pos[k.at("LEye")].y) else {
                return check(false, "missing landmarks on \(w.name)")
            }
            FaceCheck.shade(w, item.hair, v)
            fine.measure(v, g.order(g.opaque), w, k.pos[k.at("LEye")])
            if w.streetFace { shapes.measure(w, cast.dense(w.head), v, k.pos[k.at("LEye")]) }
            rows.append(p)
            if w.female && p.jaw >= 6 { jaws += 1 }
            log(
                w.name.padding(toLength: 10, withPad: " ", startingAt: 0)
                    + String(format: "%7.2f %8.2f %8.2f %10.2f %13.2f %10.2f", p.front, p.above, p.height, p.angle, p.thirds, p.jaw))
        }
        func count(_ text: String, _ test: (FaceCheck.Profile) -> Bool) {
            let n = rows.filter(test).count
            check(n * 10 >= people.count * 9, "\(text) in \(n)/\(people.count)")
        }
        // Before this change, 39, 26 and 23 of 65 passed separately, 8 passed all three.
        count("tip 14–20 mm forward") { $0.projectionOK }
        count("tip 8–14 mm above base") { $0.riseOK }
        count("nose-lip angle 90–118°") { $0.angleOK }
        count("all three nose targets") { $0.projectionOK && $0.riseOK && $0.angleOK }
        // Previously 16/65 heights and 64/65 lower thirds.
        count("nose height 42–52 mm") { (42...52).contains($0.height) }
        count("lower third at least as long as middle") { $0.thirds >= 1 }
        // Previously 5/31 jaws passed and 5/65 tips fell outside the wider range.
        let women = people.filter(\.female).count, outside = rows.filter { !(11...23).contains($0.front) }.count
        check(jaws * 10 >= women * 9, "jaw at least 6 mm wider than neck in \(jaws)/\(women) women")
        check(outside == 0, "\(outside)/\(people.count) tips outside 11–23 mm forward")

        // The sharpest change of direction at the tip was 60.1 degrees, median 39.1.
        let turns = rows.map(\.turn).sorted()
        check(turns[0] > 0 && turns.last! < 40, "nose tip turn in degrees, median \(turns[turns.count / 2]), worst \(turns.last!)")
        check(
            shapes.counts.min() > 0 && shapes.change.max() <= 6,
            "largest dihedral change from scan in degrees, chin/jaw/cheek \(shapes.change), edges \(shapes.counts)")
        let widths = shapes.eyes.map { $0.reduce(0, +) / Float(max(1, $0.count)) }
        let relative = widths[0] / widths[1]
        check(
            shapes.eyes.allSatisfy { $0.count == 48 } && (1.04...1.08).contains(relative),
            "eye width relative to face, women/men \(widths), ×\(relative)")
        // Previously 1.83–4.23 mm, median 3.01, none in range.
        let inRange = fine.depth.filter { (5...7).contains($0) }.count
        check(
            inRange == 2 * people.count,
            "nostrils 5–7 mm deep \(inRange)/\(fine.depth.count), \(fine.depth.min() ?? 0)–\(fine.depth.max() ?? 0)")
        // The old age cut reached 1.2 mm, with a separate 0.7 mm crease in the texture.
        let first = fine.folds.min() ?? 0, last = fine.folds.max() ?? 0
        check(fine.young == 0 && fine.soft > 0.2 && fine.soft <= 0.6, "street cheek fold through 45 \(fine.young) mm, peak \(fine.soft) mm")
        check(first >= 2 && last <= 3, "other cheek folds \(first)–\(last) mm over 50")
        // Previously no channel or groove and a 1.6 mm bag.
        check(
            fine.channel > 0.4 && fine.lid > 1 && fine.lid < 1.6 && (1.5...2).contains(fine.bag),
            "peak philtrum, lid groove and bag (mm) \(fine.channel), \(fine.lid), \(fine.bag)")
        // No separate jaw edge, hollow, muscle or larynx before.
        check(
            fine.jaw > 1.5 && fine.chin > 2 && fine.muscle > 1 && fine.throat > 1.5,
            "jaw edge, chin lift, neck muscle width gain and larynx (mm) \(fine.jaw), \(fine.chin), \(fine.muscle), \(fine.throat)")
        // 116 side triangles on the two donor necks.
        check(fine.patches == 0, "donor skin triangles beside f7 and m4 collars \(fine.patches)")
        // 26 segments and a single straight section below each ear.
        check(
            fine.frames > 0 && fine.rims >= 40 && fine.arms == 2 * fine.frames,
            "minimum rim samples beyond first 12 mm \(fine.rims), matching hooked arms \(fine.arms)/\(2 * fine.frames)")
        // Previously ten equal divisions, with lower tips 1.98–5.30 mm above the upper edge.
        let narrow = fine.widths.min() ?? 0, wide = fine.widths.max() ?? 0
        check(fine.widths.count == 6 * people.count && wide - narrow > 1.5, "upper tooth widths \(narrow)–\(wide) mm")
        // The single straight bevel left up to 1.8 mm between tips. Both upper rows still showed.
        check(
            fine.rounded == people.count * 24 && fine.notch <= 1 && fine.sideNotch <= 0.3,
            "\(fine.rounded) rounded tooth corners, worst notch \(fine.notch) mm, sides \(fine.sideNotch) mm")
        check(fine.enamel > 0 && fine.hidden == fine.enamel, "upper photo teeth hidden at \(fine.hidden)/\(fine.enamel) vertices")
        let low = fine.drop.min() ?? -10, high = fine.drop.max() ?? 10
        check(fine.drop.count == people.count && low > -2.2 && high < 2, "lower tips below upper edge \(low)–\(high) mm at rest")
        density(cast, people)
        eyes(cast, people + [Body.helmeted(Crowd.zelie)])

        separation()
        blinking()
    }

    private static func separation() {
        for female in [true, false] {
            let group = Crowd.everyone.filter { $0.female == female }
            let label = female ? "women" : "men"
            var pairs: [(distance: Float, names: String)] = []
            for (i, a) in group.enumerated() {
                for b in group.prefix(i) {
                    pairs.append((Crowd.faceDistance(a, b), b.name + " " + a.name))
                }
            }
            pairs.sort { $0.distance < $1.distance }
            guard let first = pairs.first else { return check(false, "no pairs of \(label)") }
            let median = (pairs[(pairs.count - 1) / 2].distance + pairs[pairs.count / 2].distance) * 0.5
            // Before spreading, using the same 30 size-independent coordinates on every pair.
            let previous: (Float, Float) = female ? (2.5118625, 3.9992447) : (2.3504229, 3.7645423)
            log("\(label) closest ten of \(pairs.count) pairs")
            for p in pairs.prefix(10) { log(String(format: "%8.4f  %@", p.distance, p.names)) }
            let closest = first.distance / previous.0, middle = median / previous.1
            check(closest >= 1.25, "\(label) minimum \(previous.0) to \(first.distance), ×\(closest)")
            check(middle >= 1.15, "\(label) median \(previous.1) to \(median), ×\(middle)")
            var peak: Float = 0, absolute: Float = 0
            for trait in Crowd.facialTraits {
                let values = group.map { $0.form[keyPath: trait] }
                for x in values { absolute = max(absolute, abs(x)) }
                // Sag comes directly from age, including the few elderly people.
                if trait == \Persona.Form.sag { continue }
                let n = Float(values.count), mean = values.reduce(0, +) / n
                let sigma = sqrt(values.reduce(Float.zero) { $0 + ($1 - mean) * ($1 - mean) } / n)
                for x in values where sigma > 0 { peak = max(peak, abs(x - mean) / sigma) }
            }
            check(absolute <= 1.7 && peak <= 1.7, "\(label) trait limit, absolute \(absolute), within group \(peak) σ")
            if female {
                let soft = group.filter {
                    let f = $0.form
                    return max(f.jaw, f.chinW, f.long, f.brow, f.neck, f.density) < 0 && min(f.cheek, f.browH) > 0
                }
                check(soft.count == group.count, "female jaw, chin, brow, neck and cheek limits \(soft.count)/\(group.count)")
                let bare = group.filter { $0.lip.w == 0 }.count
                check((14...18).contains(bare), "\(bare) of \(group.count) women without lipstick")
            }
        }
    }

    private static func blinking() {
        // Compare settled poses. One side still starts a frame or two earlier.
        for mood in Expression.allCases where mood != .ease {
            var r = Reaction(7)
            r.step(1.5, mood, Crowd.everyone[0], talking: false, listening: false, late: false)
            let a = r.left, b = r.right
            var differences: [Float] = []
            for (x, y) in [(a.eyes, b.eyes), (a.brow, b.brow), (a.mouth, b.mouth)] {
                for i in 0...1 where x[i] != 0 || y[i] != 0 {
                    differences.append(200 * abs(x[i] - y[i]) / (abs(x[i]) + abs(y[i])))
                }
            }
            check(
                !differences.isEmpty && differences.allSatisfy { (8...15).contains($0) },
                "\(mood) left/right lid, brow and mouth difference \(differences.min() ?? 0)–\(differences.max() ?? 0)%")
        }
        func rate(_ seed: UInt64, _ afraid: Bool) -> Float {
            var clock = Blink(seed), count = 0, closed = false
            for _ in 0..<(60 * 300) {
                let shut = clock.step(1 / 60, afraid: afraid) > 0.90
                if shut && !closed { count += 1 }
                closed = shut
            }
            return Float(count) / 5
        }
        let seeds = Crowd.everyone.indices.map { UInt64($0) * 7919 + 5 }
        let calm = seeds.map { rate($0, false) }, fear = seeds.map { rate($0, true) }
        check(calm.allSatisfy { (10...20).contains($0) }, "blinks/min at ease \(calm.min() ?? 0)–\(calm.max() ?? 0)")
        check(zip(calm, fear).allSatisfy { $0 < $1 }, "blinks/min in fear \(fear.min() ?? 0)–\(fear.max() ?? 0)")
    }

    private static func eyes(_ cast: Cast, _ people: [Persona]) {
        // Before fitting, the peak upper weight was 0.75, 0.63, 0.66, 0.62 and 0.71.
        for name in ["f11", "m05", "m08", "m14", "b03"] {
            let b = cast.dense(name), k = cast.skel(name)
            let rim = Lids.rim(b, k.pos[k.at("LEye")])
            let columns = rim.compactMap { b.bones($0).first { $0.0 == k.at("LEyeBlinkTop") }?.1 }
            let weights = columns.map { String(format: "%.2f", $0) }.joined(separator: " ")
            check(columns.count >= 13, "\(name) scan, \(rim.count) rim points, \(columns.count) upper weights \(weights)")
        }
        var m = FaceCheck.Eyes()
        for w in people {
            guard let bones = cast.s.info(w.body)?.bones, let item = cast.finished([w]).first, item.geo.count == 3 else {
                return check(false, "missing eyes on \(w.name)")
            }
            let rig = Rig(bones), k = cast.skel(w.body)
            for (l, geo) in item.geo.enumerated() {
                guard let s = geo.skin else { return check(false, "missing blink weights on \(w.name)") }
                let v = UnsafeBufferPointer(start: (geo.vb.contents() + geo.vo).assumingMemoryBound(to: PV.self), count: geo.vn)
                m.measure(w, k, rig, l, v, geo.order(geo.opaque), geo.order(geo.cut), s.0.contents() + s.1)
            }
        }
        let n = people.count * 2
        // Before, 224 empty openings, 12,012 shell vertices and no eye shade driven by the lid.
        check(
            m.poses.allSatisfy { $0 == n * 6 } && m.empty == 0,
            "eyes at blink 0/0.3/0.6/1 with and without speech \(m.poses), \(m.empty) missing when open")
        check(m.plates == 0 && m.slots == 0, "\(m.plates) extra lid vertices, \(m.slots) wrong eye shade bindings")
        // At 0, half and full speech the worst fold was 180° and the crest stood 1.50 mm out.
        let corners = m.corners
        for (i, q) in corners.smiles.enumerated() {
            let mood = FaceCheck.Corners.moods[i]
            let a = q.low, b = q.high
            let valid: Bool
            switch mood {
            case .ease: valid = a.x == 0 && b.x == 0 && a.y >= 0 && b.y <= 1 && q.gap <= 0.1
            case .polite: valid = min(a.x, a.y) >= 2 && max(b.x, b.y) <= 3 && q.gap <= 0.1
            case .friendly: valid = a.x >= 5 && b.x <= 8 && min(a.y, a.z) >= 3 && max(b.y, b.z) <= 5
            case .laugh: valid = a.x >= 8 && b.x <= 11 && a.y >= 5 && b.y <= 7 && q.jawMin >= 10 && q.jawMax <= 14
            default: valid = false
            }
            check(
                valid && q.count == Crowd.everyone.count * 2,
                "\(mood) out/up/back in mm \(a)–\(b), jaw \(q.jawMin)–\(q.jawMax), widest lip gap \(q.gap)")
            if mood != .polite {
                let rest = corners.smiles[0].lips
                var valid = q.lips.count == Crowd.everyone.count && q.lips.count == rest.count
                let loss: ClosedRange<Float> = mood == .friendly ? 25...35 : 30...40
                let ratio: ClosedRange<Float> = mood == .ease ? 0...0.005 : (mood == .friendly ? 0.035...0.10 : 0.30...0.36)
                for (lip, base) in zip(q.lips, rest) {
                    valid = valid && ratio.contains(lip.ratio) && lip.height.min() > 0 && lip.depth.min() > 0
                    if mood == .ease { continue }
                    for j in 0...1 {
                        let thinner = 100 * (1 - lip.height[j] / base.height[j])
                        valid = valid && loss.contains(thinner) && (1.5...2.5).contains(base.depth[j] - lip.depth[j])
                    }
                }
                func range(_ values: [Float]) -> String {
                    String(format: "%.3f–%.3f", values.min() ?? -1, values.max() ?? -1)
                }
                let height = q.lips.map(\.height), depth = q.lips.map(\.depth)
                check(
                    valid,
                    "\(mood) upper/lower red in mm \(range(height.map(\.x))) / \(range(height.map(\.y))), "
                        + "depth from eyes \(range(depth.map(\.x))) / \(range(depth.map(\.y))), opening H/W \(range(q.lips.map(\.ratio)))")
            }
            if i > 0 {
                check(
                    q.minDifference >= 8 && q.maxDifference <= 15,
                    "\(mood) left/right corner lift difference \(q.minDifference)–\(q.maxDifference)%")
            }
        }
        check(
            corners.sides == people.count * 18 && corners.angles.max() <= 90,
            "mouth corner turns at 0, 0.5, 1 in degrees \(corners.angles), \(corners.pairs) adjacent pairs in 15 mm")
        check(
            corners.sides == people.count * 18 && corners.heights.max() <= 1,
            "mouth corner heights at 0, 0.5, 1 in mm \(corners.heights), \(corners.sides) corners")
        // Previously zero escaped of 869,135 rays in 66 fully open mouths.
        check(m.mouths == people.count && m.rays > 0 && m.escaped == 0, "open mouths \(m.mouths), escaped rays \(m.escaped)/\(m.rays)")
        // Previously 6,579, 1,033,627 and 197,184 visible rays at 0.1 mm spacing. The first repair still had 116 intrusions.
        check(m.leaks.allSatisfy { $0 == 0 }, "shut rays reaching a ball by version \(m.leaks)")
        check(m.inside == 0, "\(m.inside) moving lid points inside the ball across the four poses")
        // Before repair, worst relative RGB differences 73/62/59%, forward normals −0.15/−0.28/−0.47, dots 0.28/0.15/−0.06.
        for (j, q) in m.blinkSkin.enumerated() {
            let label = "blink \([0.3,0.6,1][j]), \(q.count)/\(n) eyes against skin 3–6 mm above crease"
            check(q.count == n && q.error <= 0.15, "\(label), worst mean albedo difference \(100*q.error)%")
            check(
                q.count == n && q.forward >= 0.90 && q.agreement >= 0.60,
                "\(label), least forward mean \(q.forward), least normal dot \(q.agreement)")
        }
        // Was 1.91–6.76 mm. Idle aim was biased down by 0.04 rad standing and 0.11 walking.
        let lo = m.cover.min() ?? 0, hi = m.cover.max() ?? 0
        check(m.cover.count == n && lo >= 1 && hi <= 2, "resting upper lid covers \(lo)–\(hi) mm of iris in \(m.cover.count) eyes")
        check(m.tilt < 0.001, "idle eye direction, largest vertical component \(m.tilt)")
        // Full strip was wet, 1.23–2.37 mm. Combined eye shade could leave as little as 0.9% of the white.
        check(
            m.depthMin >= 1 && m.depthMax <= 1.5 && m.depthMax >= m.depthMin,
            "wet film \(m.depthMin)–\(m.depthMax) mm deep")
        check(
            m.white >= 0.45 && m.white < 0.7 && m.bright > 0.7,
            "eye white under the lid, \(m.white)–\(m.bright) of lit white")
        // There were no wet margins or individual tapered lashes. No lens crossings.
        check(m.wet == n, "\(m.wet)/\(n) wet margins or omissions behind shades")
        check(
            m.lashes == n && m.tapered == n && m.loose == 0,
            "\(m.lashes) rows of 78 upper lashes, \(m.tapered) pointed rows, \(m.loose) detached roots or blunt cards")
        check(m.lenses > 0 && m.hits == 0, "\(m.hits) points through lenses in \(m.lenses) versions with dark glasses")
        // Previously 180–260 two-triangle cards, each with just one straight hair.
        let few = m.brows.min() ?? 0, many = m.brows.max() ?? 0
        check(m.brows.count == n && few >= 360 && many <= 520, "\(few)–\(many) single-triangle hairs per brow on \(m.brows.count) brows")
        check(m.swept == n && m.animated == n, "\(m.swept) brows rising inside and swept back outside, \(m.animated) follow brow bones")
        let thin = m.widths.min() ?? 0, thick = m.widths.max() ?? 0
        let short = m.lengths.min() ?? 0, long = m.lengths.max() ?? 0
        // Previously 0.118–0.340 mm of solid colour across the entire card.
        check(thin >= 0.10 && thick <= 0.35, "brow cut-outs \(thin)–\(thick) mm wide")
        check(
            m.widths.count == m.brows.reduce(0, +) && thin * 0.47 >= 0.06 && thick * 0.47 <= 0.16,
            "curved brow hair roots \(thin * 0.47)–\(thick * 0.47) mm wide")
        // The original strokes used 77% of hair colour and left 30% of the painted brow.
        check(m.mixed > 0 && m.mixed == m.grey, "\(m.mixed)/\(m.grey) greying brows with both silver and coloured hairs")
        check(short >= 5 && long <= 9, "brow hairs \(short)–\(long) mm long")
        check(m.triangles <= 2000, "at most \(m.triangles) near triangles for wet margins, lashes and brows")
    }

    private static func density(_ cast: Cast, _ people: [Persona]) {
        var breaks = 0, curved = 0, smallest = Int.max, largest = 0
        var poles: [String: Set<V2>] = [:]
        for name in Cast.all {
            let b = cast.base(name, 0), d = cast.dense(name)
            let k = cast.skel(name), e = k.pos[k.at("LEye")]
            for i in b.p.indices where b.role[i] == 1 {
                let p = b.p[i]
                if simd_distance(V3(abs(p.x), p.y, p.z), e) < 0.012 { poles[name, default: []].insert(b.uv[i]) }
            }
            var expected = FaceCheck.boundary(b)
            for (j, parents) in d.parents.enumerated() {
                let i = b.p.count + j, a = d.weld[parents.x], c = d.weld[parents.y]
                if expected.remove(SIMD2(min(a, c), max(a, c))) != nil {
                    expected.insert(SIMD2(a, d.weld[i]))
                    expected.insert(SIMD2(c, d.weld[i]))
                }
                let chord = (d.p[parents.x] + d.p[parents.y]) * 0.5
                if simd_distance(chord, d.p[i]) > 0.00005 { curved += 1 }
            }
            breaks += expected.symmetricDifference(FaceCheck.boundary(d)).count
            let count = d.code.filter { $0 == Cast.Kind.face.rawValue << 4 || $0 == Cast.Kind.mouth.rawValue << 4 }.count
            smallest = min(smallest, count)
            largest = max(largest, count)
        }
        // Before subdivision there were no new boundaries or curved midpoints.
        check(breaks == 0, "\(breaks) unexpected open edges on \(Cast.all.count) refined heads")
        check(curved > 0, "\(curved) midpoints lifted over 0.05 mm on heads of \(smallest)–\(largest) triangles")

        var detail = FaceCheck.Detail()
        for w in people {
            let k = cast.skel(w.body), e = k.pos[k.at("LEye")]
            guard let bones = cast.s.info(w.body)?.bones else { return check(false, "missing rig for \(w.name)") }
            let rig = Rig(bones)
            guard let face = Visage(rig, w, 7) else { return check(false, "missing face for \(w.name)") }
            face.portrait = .ease
            face.update(rig, look: nil, talk: false, listen: false, walking: false, still: 1, 1.5)
            rig.solve()
            let inv = rig.palette[rig.head].inverse
            let pose = rig.palette.map { inv * $0 }
            detail.poles = poles[w.head] ?? []
            guard let item = cast.finished([w]).first, item.geo.count == 3 else { return check(false, "missing versions for \(w.name)") }
            for (l, g) in item.geo.enumerated() {
                guard let s = g.skin else { return check(false, "missing weights for \(w.name)") }
                let v = UnsafeBufferPointer(start: (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self), count: g.vn)
                detail.measure(v, g.order(g.opaque), w, e, l, s.0.contents() + s.1, pose)
            }
        }
        // Previously 11.03, 9.69, 11.46, 12.75, 21.78 and 24.04 mm.
        for zone in Refine.Zone.allCases {
            let lengths = detail.lengths[zone.rawValue].sorted()
            guard !lengths.isEmpty else { return check(false, "missing edges on \(zone)") }
            let p90 = lengths[lengths.count * 9 / 10]
            check(p90 <= zone.limit, "\(zone) p90 edge \(p90) mm across \(lengths.count) edges")
        }
        // Previously 10.97 mm worst across three versions and 1733 triangles of lining drawn as skin.
        check(detail.seams == people.count * 3 && detail.gap < 0.1, "\(detail.seams) lip seams, worst gap \(detail.gap) mm")
        check(detail.wrong == 0, "\(detail.wrong) mouth triangles drawn as skin")
        // Previously 850 mismatched nearest weights and a 1.53 mm slit.
        check(detail.loose == 0, "\(detail.loose) rim points with different weights across the seam")
        check(detail.slit < 0.1, "largest resting slit \(detail.slit) mm")
        check(detail.measured == people.count && detail.relaxed < 0.1, "lip gap at ease \(detail.relaxed) mm on \(detail.measured) faces")
        check(detail.inside == 0, "\(detail.inside) lid points inside the eye")
        check(detail.toothRoom > 0 && detail.toothRoom < 100, "least lip clearance over teeth \(detail.toothRoom) mm")

        // The twelve heaviest faces and mouths took 120,890 triangles per pass.
        let work = detail.near.sorted(by: >).prefix(12).reduce(0, +)
        check(detail.near.count == people.count, "heaviest 12 inside 9 m, \(work) triangles plus \(work) for shadow cascade 0")
        let all = cast.finished(people + [Body.helmeted(Crowd.zelie)])
        let bytes = all.flatMap(\.geo).reduce(0) { $0 + $1.vn * 40 + $1.tris * 12 }
        // 77,620,256 bytes before the heads became dense. That step alone was allowed 30 MB; with lids, brows and
        // collars after it the whole round is allowed 40 MB.
        check(bytes <= 117_620_256, "finished geometry \(bytes) bytes for \(all.count) people")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("heads-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("people.closet")
        defer { try? FileManager.default.removeItem(at: dir) }
        guard all.count == people.count + 1, Closet.write(all, url),
            let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        else { return check(false, "cannot measure the finished file") }
        check(size <= 153_455_002, "finished file \(size) bytes")
        let saved = Closet(url)
        let sample = [Crowd.zelie, Body.helmeted(Crowd.zelie)] + people.filter { $0.name == "m4" }
        let loaded = sample.filter { saved.get($0)?.lods.count == 3 }.count
        // The original Closet check covered three other outfits.
        check(loaded == 3, "\(loaded)/3 extra outfits read back with three distance versions")
        // Both of Zélie’s bag poses disappeared on disk.
        let kept = sample.prefix(2).filter { w in
            guard let a = cast.outline(w).bag, let b = saved.get(w)?.out.bag else { return false }
            return a.c == b.c && a.half == b.half && a.q.vector == b.q.vector
        }
        check(kept.count == 2, "\(kept.count)/2 bag poses survive the cache with and without the helmet")
        // A full cold start took about 17 seconds.
        if let seconds = cast.fullSew {
            check(seconds <= 17 * 4.0 / 3, "sewn in \(seconds) s")
        }
    }
}

extension FaceCheck {
    // Sample the unlit scan in linear colour, before freckles, blood and other surface detail.
    // Keep only the rows around the eyes. The pack stores sRGB in 4 by 4 blocks.
    struct LidPaint {
        let pixels: [UInt8], size: Int, start: Int
        let mean: V3, turn: UInt32

        init?(_ scans: Scans, _ name: String, _ level: Int) {
            guard let m = scans.h.materials.first(where: { $0.name.hasPrefix(name + "/") && $0.flags.contains("skin") }),
                let ref = Cast.faceMean[name]
            else { return nil }
            guard scans.h.textures.indices.contains(m.alb) else { return nil }
            let tx = scans.h.textures[m.alb]
            guard tx.w == tx.h, tx.srgb, tx.off.indices.contains(level) else { return nil }
            size = tx.w >> level
            start = size / 5 / 4 * 4
            let count = size / 8, off = scans.base + tx.off[level] + start * size
            guard off >= 0 && off + count * size <= scans.data.count else { return nil }
            pixels = ScanMend.open(Array(scans.data[off..<(off + count * size)]), size, count)
            mean = ref
            turn = HeadMaps.turned[name] ?? 0
        }

        func read(_ uv: V2) -> V3 {
            func texel(_ x: Int, _ y: Int) -> V3 {
                let i = 4 * ((y - start) * size + x)
                guard i >= 0 && i + 2 < pixels.count else { return .zero }
                func linear(_ j: Int) -> Float {
                    let c = Float(pixels[j]) / 255
                    return c < 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
                }
                return V3(linear(i), linear(i + 1), linear(i + 2)) / mean
            }
            func sample(_ u: Float) -> V3 {
                let q = V2(u, uv.y) * Float(size) - 0.5
                let x = Int(q.x), y = Int(q.y)
                let t = q.x - Float(x)
                let a = mix3(texel(x, y), texel(x + 1, y), t)
                let b = mix3(texel(x, y + 1), texel(x + 1, y + 1), t)
                return mix3(a, b, q.y - Float(y))
            }
            let k = HeadMaps.turn(uv, turn)
            return mix3(sample(uv.x), sample(1 - uv.x), k)
        }
    }

    struct LidSample {
        var point = V3.zero, normal = V3.zero
        var v: Float = 0
    }

    struct Blinks {
        var count = 0, error: Float = 0, forward: Float = 1, agreement: Float = 1

        mutating func compare(_ w: Persona, _ photo: [String: (LidPaint, LidPaint)], _ win: Window, _ open: Window) {
            guard let (a, lowA) = photo[w.head], let (b, lowB) = photo[w.face] else { return }
            var lid = V3.zero, above = V3.zero, n = V3.zero, up = V3.zero
            var l: Float = 0, r: Float = 0
            // At half-millimetre intervals, compare only skin that replaced a visible ball pixel.
            for x in stride(from: 0, to: win.width, by: 5) {
                var crease = -1
                for y in stride(from: 260, through: 20, by: -5) {
                    let i = y * win.width + x
                    guard !win.visible(i), let q = win.samples[i], (0.21...0.31).contains(q.v) else { continue }
                    let u = q.point.x, dx = abs(u - 0.5) - 0.066
                    if q.v >= 0.266 + 8 * dx * dx {
                        crease = y
                        break
                    }
                }
                if crease < 0 { continue }
                var inColumn = false
                for y in stride(from: 0, through: min(crease + 60, 260), by: 5) {
                    let i = y * win.width + x
                    guard !win.visible(i), let q = win.samples[i], (0.21...0.285).contains(q.v) else { continue }
                    let exposed = y <= 200 && open.visible(i)
                    if exposed { inColumn = true }
                    if !inColumn || !exposed && y < crease + 30 { continue }
                    let uv = V2(q.point.x, q.point.y)
                    var c = mix3(a.read(uv), b.read(uv), w.share)
                    let dx = abs(uv.x - 0.5) - 0.066, base = V2(uv.x, 0.260 + 6 * dx * dx)
                    let tone = mix3(lowA.read(base), lowB.read(base), w.share)
                    c = mix3(c, mix3(tone, c + (w.female ? 0.17 : 0.10), w.female ? 0.30 : 0.12), q.point.z)
                    c = w.skin * V3(pow(c.x, w.contrast), pow(c.y, w.contrast), pow(c.z, w.contrast))
                    if exposed {
                        lid += c
                        n += simd_normalize(q.normal)
                        l += 1
                    } else {
                        above += c
                        up += simd_normalize(q.normal)
                        r += 1
                    }
                }
            }
            guard l > 0, r > 0, simd_length_squared(above) > 0 else { return }
            count += 1
            let delta = simd_length(lid / l - above / r) / simd_length(above / r)
            error = max(error, delta)
            forward = min(forward, n.z / l)
            agreement = min(agreement, simd_dot(simd_normalize(n), simd_normalize(up)))
        }
    }

    // Orthographic depth in the head's frame. A ray hits the visible ball only in front of the skin.
    struct Window {
        static let scale: Float = 10000
        let width = 401, height: Int
        var samples: [Int: LidSample] = [:]
        var skin: [Float], ball: [Float]

        init(_ paint: Bool) {
            height = paint ? 261 : 201
            skin = Array(repeating: -1, count: width * height)
            ball = Array(repeating: -1, count: width * height)
        }

        mutating func draw(_ a: V3, _ b: V3, _ c: V3, _ eye: Bool, _ data: (LidSample, LidSample, LidSample)?) {
            let A = V2(a.x, a.y) * Self.scale + V2(200, 100)
            let u = V2(b.x - a.x, b.y - a.y) * Self.scale, v = V2(c.x - a.x, c.y - a.y) * Self.scale
            let area = cross2(u, v)
            if abs(area) < 1e-6 { return }
            let low = simd_min(A, simd_min(A + u, A + v)), high = simd_max(A, simd_max(A + u, A + v))
            let x0 = max(0, Int(ceil(low.x))), x1 = min(width - 1, Int(floor(high.x)))
            let y0 = max(0, Int(ceil(low.y))), y1 = min(height - 1, Int(floor(high.y)))
            guard x1 >= x0, y1 >= y0 else { return }
            for y in y0...y1 {
                for x in x0...x1 {
                    let d = V2(Float(x), Float(y)) - A
                    let s = cross2(d, v) / area, t = cross2(u, d) / area
                    if min(s, t, 1 - s - t) < -1e-5 { continue }
                    let z = a.z + (b.z - a.z) * s + (c.z - a.z) * t, i = y * width + x
                    if eye {
                        ball[i] = max(ball[i], z)
                    } else if z > skin[i] {
                        skin[i] = z
                        if height > 201 && x % 5 == 0 && y % 5 == 0 {
                            if let (a, b, c) = data {
                                let r = 1 - s - t
                                samples[i] = LidSample(
                                    point: a.point * r + b.point * s + c.point * t,
                                    normal: a.normal * r + b.normal * s + c.normal * t, v: a.v * r + b.v * s + c.v * t)
                            } else {
                                samples[i] = nil
                            }
                        }
                    }
                }
            }
        }
        func visible(_ i: Int) -> Bool { ball[i] > skin[i] && ball[i] > 0 }
    }
}

extension FaceCheck {
    struct Shapes {
        var change = V3.zero
        var counts = SIMD3<Int>.zero
        var eyes: [[Float]] = [[], []]

        mutating func measure(_ w: Persona, _ b: Cast.Base, _ v: UnsafeBufferPointer<PV>, _ eye: V3) {
            let face = Cast.Kind.face.rawValue << 4
            var at: [V2: V3] = [:]
            var width: Float = 0
            for q in v where q.aux >> 24 == face {
                at[V2(q.u, q.v)] = V3(q.px, q.py, q.pz)
                if abs(q.py - eye.y + 0.022) < 0.009 && q.pz > eye.z - 0.060 { width = max(width, abs(q.px)) }
            }
            // Use the final mesh, after the lip weld and any collar repairs.
            for h in b.hinges {
                guard let region = Cast.Base.Hinge.region((b.uv[h.i] + b.uv[h.j]) * 0.5),
                    let a = at[b.uv[h.i]], let c = at[b.uv[h.j]], let d = at[b.uv[h.k]], let e = at[b.uv[h.l]]
                else { continue }
                let angle = Cast.Base.Hinge.angle(a, c, d, e)
                let degrees = abs(angle - h.angle) * 180 / Float.pi
                change[region] = max(change[region], degrees.isFinite ? degrees : 180)
                counts[region] += 1
            }
            for s: Float in [-1, 1] {
                let rim = Lids.rim(b, V3(s * abs(eye.x), eye.y, eye.z)).compactMap { at[b.uv[$0]]?.x }
                if let a = rim.min(), let d = rim.max(), width > 0 { eyes[w.female ? 0 : 1].append((d - a) / (2 * width)) }
            }
        }
    }

    struct Lips {
        let height, depth: V2
        let ratio: Float

        // Cut the posed mesh at the centre of the texture. The red ends halfway through the shader's colour blend.
        init?(
            _ v: UnsafeBufferPointer<PV>, _ edges: [SIMD2<Int>: [Int]], _ rim: Set<Int>, _ eye: Float, _ position: (Int) -> V3
        ) {
            var section: [(uv: Float, point: V3)] = []
            var slit: [(uv: Float, point: V3)] = []
            var boundary: [(V3, V3)] = []
            for edge in edges.keys {
                let i = edge.x, j = edge.y
                guard abs(v[i].v - 0.405) < 0.045 else { continue }
                let open = rim.contains(i) && rim.contains(j) && edges[edge]?.count == 1
                if open { boundary.append((position(i), position(j))) }
                if (v[i].u < 0.5) == (v[j].u < 0.5) { continue }
                let f = (0.5 - v[i].u) / (v[j].u - v[i].u)
                let sample = (mix(v[i].v, v[j].v, f), mix3(position(i), position(j), f))
                section.append(sample)
                if open { slit.append(sample) }
            }
            section.sort { $0.uv < $1.uv }
            func at(_ u: Float) -> V3? {
                guard let a = section.last(where: { $0.uv <= u }), let b = section.first(where: { $0.uv > u }) else { return nil }
                return mix3(a.point, b.point, (u - a.uv) / (b.uv - a.uv))
            }
            guard slit.count == 2, let top = at(0.390), let base = at(0.425) else { return nil }
            slit.sort { $0.uv < $1.uv }
            height = V2(top.y - slit[0].point.y, slit[1].point.y - base.y)
            var front = V2(top.z, base.z)
            for (u, p) in section where (0.390...0.425).contains(u) {
                let side = u <= slit[0].uv ? 0 : 1
                front[side] = max(front[side], p.z)
            }
            depth = front - eye * 1000
            // The widest vertical gap must occur at a vertex of one of the two polylines.
            var gap: Float = 0
            let points = rim.map(position)
            guard let left = points.map(\.x).min(), let right = points.map(\.x).max(), right > left else { return nil }
            for p in points {
                for (a, b) in boundary where (a.x < p.x) != (b.x < p.x) {
                    gap = max(gap, abs(p.y - mix(a.y, b.y, (p.x - a.x) / (b.x - a.x))))
                }
            }
            ratio = gap / (right - left)
        }
    }

    struct Smile {
        var lips: [Lips] = []
        var low = V3(repeating: 100), high = V3(repeating: -100)
        var minDifference: Float = 100, maxDifference: Float = 0, count = 0
        var jawMin: Float = 100, jawMax: Float = 0, gap: Float = 0

        mutating func record(_ a: V3, _ b: V3, _ jaw: Float, _ opening: Float) {
            low = simd_min(low, simd_min(a, b))
            high = simd_max(high, simd_max(a, b))
            if a.x + b.x > 1 {
                let delta = 200 * abs(a.y - b.y) / (a.y + b.y)
                minDifference = min(minDifference, delta)
                maxDifference = max(maxDifference, delta)
            }
            jawMin = min(jawMin, jaw)
            jawMax = max(jawMax, jaw)
            gap = max(gap, opening)
            count += 2
        }
    }

    struct Corners {
        static let moods: [Expression] = [.ease, .polite, .friendly, .laugh]
        var smiles = Array(repeating: Smile(), count: moods.count)

        var angles = V3.zero, heights = V3.zero, sides = 0, pairs = 0

        mutating func measure(
            _ w: Persona, _ k: Cast.Skel, _ g: Rig, _ v: UnsafeBufferPointer<PV>, _ order: [UInt32], _ skin: UnsafeRawPointer, _ near: Bool
        ) {
            var edges: [SIMD2<Int>: [Int]] = [:]
            for t in stride(from: 0, to: order.count, by: 3) where v[Int(order[t])].aux >> 24 == Cast.Kind.face.rawValue << 4 {
                let a = Int(order[t]), b = Int(order[t + 1]), c = Int(order[t + 2])
                for (i, j, z) in [(a, b, c), (b, c, a), (c, a, b)] {
                    edges[SIMD2(min(i, j), max(i, j)), default: []].append(z)
                }
            }
            let rim = edges.filter { $0.value.count == 1 }.flatMap { [$0.key.x, $0.key.y] }.filter {
                abs(v[$0].u - 0.5) < 0.075 && abs(v[$0].v - 0.405) < 0.020
            }
            guard let left = rim.min(by: { v[$0].u < v[$1].u }), let right = rim.max(by: { v[$0].u < v[$1].u }),
                v[left].u < 0.48, v[right].u > 0.52
            else { return }
            if w.streetFace && near {
                let middle = Set(rim).sorted().filter { abs(v[$0].px) < 0.002 }
                guard middle.count >= 2 else { return }
                var rest = [V3.zero, V3.zero]
                for (index, mood) in Self.moods.enumerated() {
                    Visage.say = nil
                    Visage.hold = 0
                    guard let visage = Visage(g, w, 7) else { return }
                    visage.portrait = mood
                    visage.update(g, look: nil, talk: false, listen: false, walking: false, still: 1, 1.5)
                    g.solve()
                    let inv = g.palette[k.at("Head")].inverse
                    func position(_ i: Int) -> V3 {
                        let q = V4(v[i].px, v[i].py, v[i].pz, 1)
                        var x = V4.zero
                        for j in 0..<4 {
                            let bone = Int(skin.load(fromByteOffset: i * 8 + j, as: UInt8.self))
                            let weight = Float(skin.load(fromByteOffset: i * 8 + j + 4, as: UInt8.self))
                            if weight > 0 {
                                let transform = inv * g.palette[bone]
                                x += (transform * q) * (weight / 255)
                            }
                        }
                        return V3(x.x, x.y, x.z) * 1000
                    }
                    if mood != .polite, let sample = Lips(v, edges, Set(rim), k.pos[k.at("LEye")].z, position) {
                        smiles[index].lips.append(sample)
                    }
                    let line = middle.map(position)
                    let centre = line.reduce(V3.zero, +) / Float(line.count)
                    let opening = line.map(\.y).max()! - line.map(\.y).min()!
                    let ends = [position(left), position(right)]
                    if index == 0 { rest = ends }
                    var travel = [V3]()
                    for i in 0...1 {
                        let motion = ends[i] - rest[i]
                        let y = index == 0 ? ends[i].y - centre.y : motion.y
                        travel.append(V3(i == 0 ? -motion.x : motion.x, y, -motion.z))
                    }
                    let lip = v[middle.first!]
                    let hinge = inv * g.palette[k.at("MJaw")]
                    let point = V4(lip.px, lip.py, lip.pz, 1)
                    let jaw = simd_mul(hinge, point)
                    smiles[index].record(travel[0], travel[1], (lip.py - jaw.y) * 1000, opening)
                }
            }
            for (f, open) in [Float(0), 0.5, 1].enumerated() {
                Visage.say = open
                Visage.hold = 0
                guard let visage = Visage(g, w, 7) else { return }
                visage.portrait = .ease
                visage.update(g, look: nil, talk: open > 0, listen: false, walking: false, still: 1, open > 0 ? 0.13 : 0)
                g.solve()
                let inv = g.palette[k.at("Head")].inverse, bones = g.palette.map { inv * $0 }
                var p = [V3](repeating: .zero, count: v.count)
                for i in v.indices where v[i].aux >> 24 == Cast.Kind.face.rawValue << 4 {
                    let q = V4(v[i].px, v[i].py, v[i].pz, 1)
                    var x = V4.zero
                    for j in 0..<4 {
                        let b = skin.advanced(by: i * 8 + j), weight = b.load(fromByteOffset: 4, as: UInt8.self)
                        if weight > 0 { x += (bones[Int(b.load(as: UInt8.self))] * q) * (Float(weight) / 255) }
                    }
                    p[i] = V3(x.x, x.y, x.z) * 1000
                }
                for corner in [left, right] {
                    let before = pairs
                    for (edge, tips) in edges where tips.count >= 2 {
                        let x = p[edge.x], d = p[edge.y] - x
                        let along = clampf(simd_dot(p[corner] - x, d) / simd_length_squared(d), 0, 1)
                        if simd_distance(x + along * d, p[corner]) > 15 { continue }
                        // A section across the shared edge, 3 mm wide or less on the smallest facets.
                        // Measure the crest above the chord, so a long cheek triangle doesn't include the whole jaw.
                        let u = simd_normalize(d)
                        for i in tips.indices {
                            let a = simd_cross(u, p[tips[i]] - x)
                            for j in tips[..<i] {
                                let b = simd_cross(p[j] - x, u)
                                let cosine = simd_dot(simd_normalize(a), simd_normalize(b))
                                guard cosine.isFinite else {
                                    angles[f] = 180
                                    continue
                                }
                                let angle = acos(clampf(cosine, -1, 1))
                                let span = min(1.5, simd_length(a), simd_length(b))
                                heights[f] = max(heights[f], span * sin(angle * 0.5))
                                angles[f] = max(angles[f], angle * 180 / .pi)
                                pairs += 1
                            }
                        }
                    }
                    if pairs > before { sides += 1 }
                }
            }
        }
    }

    struct Eyes {
        var corners = Corners()
        var mouths = 0, rays = 0, escaped = 0
        var poses = [Int](repeating: 0, count: 4), leaks = [Int](repeating: 0, count: 3), inside = 0, empty = 0
        var cover: [Float] = [], tilt: Float = 0, plates = 0, wet = 0, lenses = 0, hits = 0, slots = 0
        var blinkSkin = Array(repeating: Blinks(), count: 3)
        var photos: [String: (LidPaint, LidPaint)] = [:]
        var depthMin: Float = 10, depthMax: Float = 0, white: Float = 1, bright: Float = 0
        var swept = 0, animated = 0, tapered = 0, mixed = 0, grey = 0
        var brows: [Int] = [], widths: [Float] = [], lengths: [Float] = [], lashes = 0, loose = 0, triangles = 0

        mutating func measure(
            _ w: Persona, _ k: Cast.Skel, _ g: Rig, _ level: Int, _ v: UnsafeBufferPointer<PV>,
            _ order: [UInt32], _ cut: [UInt32], _ skin: UnsafeRawPointer
        ) {
            if let scans = Scans.shared {
                for name in [w.head, w.face] where photos[name] == nil {
                    if let a = LidPaint(scans, name, 0), let b = LidPaint(scans, name, 2) { photos[name] = (a, b) }
                }
            }
            func kind(_ i: Int) -> UInt32 { v[i].aux >> 24 }
            func p(_ i: Int) -> V3 { V3(v[i].px, v[i].py, v[i].pz) }
            func byte(_ i: Int, _ j: Int) -> Int { Int(skin.load(fromByteOffset: 8 * i + j, as: UInt8.self)) }
            let face = Cast.Kind.face.rawValue << 4, hair = Cast.Kind.lash.rawValue << 4
            let old = (Visage.hold, Visage.say)
            defer { (Visage.hold, Visage.say) = old }
            corners.measure(w, k, g, v, order, skin, level == 0)
            let lenses = stride(from: 0, to: order.count, by: 3).filter { kind(Int(order[$0])) == Cast.Kind.hard.rawValue << 4 | 3 }
            let glass = lenses.filter { t in
                let q = p(Int(order[t]))
                return abs(q.y - k.pos[k.at("LEye")].y) < 0.04
            }
            if !glass.isEmpty { self.lenses += 1 }
            for side: Float in [1, -1] {
                let lid = Lids(w, k, side), e = lid.centre
                let tris = stride(from: 0, to: order.count, by: 3).filter { t in
                    let i = Int(order[t]), a = kind(i)
                    if a != face && a != face | 2 && a >> 4 != Cast.Kind.eye.rawValue && a != hair | 3 && a != hair | 5 { return false }
                    let d = p(i) - e
                    return abs(d.x) < 0.08 && abs(d.y) < 0.10 && d.z > -0.09
                }
                let detail = v.indices.filter { kind($0) >> 4 == Cast.Kind.lash.rawValue && v[$0].px * side > 0 }
                let cards = cut.filter { kind(Int($0)) == hair | 2 && v[Int($0)].px * side > 0 }
                if level == 0 { brows.append(cards.count / 3) } else if !cards.isEmpty { plates += 1 }
                let browBones = Set(k.name.indices.filter { k.name[$0].contains("Eyebrow") })
                var rise: Float = 0, back: Float = 0, start = 0, tail = 0, follows = false
                if level == 0 && w.grey > 0.4 {
                    grey += 1
                    let silver = cards.filter { v[Int($0)].c >> 16 & 255 > 104 }.count
                    if silver > 0 && silver < cards.count { mixed += 1 }
                }
                if cards.count % 6 != 0 { loose += 1 }
                for j in stride(from: 0, to: cards.count - 2, by: 3) {
                    let a = p(Int(cards[j])), b = p(Int(cards[j + 1])), c = p(Int(cards[j + 2]))
                    widths.append(simd_distance(a, c) * 1000)
                    lengths.append(simd_length((a + c) - b * 2) * 500)
                    let dir = simd_normalize(b * 2 - (a + c))
                    if abs(a.x) < 0.021 {
                        rise += dir.y
                        start += 1
                    } else if abs(a.x) > 0.041 {
                        back += dir.x * side
                        tail += 1
                    }
                    let root = Int(cards[j])
                    if (0..<4).contains(where: { byte(root, 4 + $0) > 0 && browBones.contains(byte(root, $0)) }) { follows = true }
                    let tip = v[Int(cards[j + 1])]
                    if tip.v != 1 || tip.u != 0 || abs(v[root].u) != 1 || v[root].u != -v[Int(cards[j + 2])].u { loose += 1 }
                }
                if start > 0 && tail > 0 && rise > 0.45 * Float(start) && back > 0.25 * Float(tail) { swept += 1 }
                if follows { animated += 1 }
                let roots = detail.filter { kind($0) == hair | 4 && v[$0].u == 0 && v[$0].v == 1 }
                let rim = detail.filter { kind($0) == hair | 3 && v[$0].v == 0 && byte($0, 0) == lid.top }
                if level == 0 {
                    if roots.count == 156 { lashes += 1 }
                    let tips = detail.filter { kind($0) == hair | 4 && v[$0].u == 1 && v[$0].v == 1 }
                    if tips.count == 78 { tapered += 1 }
                    let dark = w.outfit.contains { $0.kind == .shades }
                    if dark ? rim.isEmpty : rim.count >= 10 { wet += 1 }
                    for i in detail where kind(i) == hair | 3 && v[i].v == 0 {
                        guard i + 1 < v.count, kind(i + 1) == hair | 3, v[i + 1].v == 1 else {
                            loose += 1
                            continue
                        }
                        let f = Float(v[i].c >> 8 & 255) / 255
                        let mm = simd_distance(p(i), p(i + 1)) * 1000 * f * f
                        depthMin = min(depthMin, mm)
                        depthMax = max(depthMax, mm)
                    }
                    triangles = max(
                        triangles,
                        cut.filter { kind(Int($0)) >> 4 == Cast.Kind.lash.rawValue }.count / 3 + order.filter { kind(Int($0)) == hair | 3 }
                            .count / 3)
                }
                let points = v.indices.filter { i in
                    let a = kind(i)
                    guard a == face || a == face | 2 || a == hair | 3 || a == hair | 5 || a >> 4 == Cast.Kind.eye.rawValue else {
                        return false
                    }
                    return p(i).x * side > 0 && simd_distance_squared(p(i), e) < 0.030 * 0.030
                }
                for i in points {
                    if kind(i) == face | 2 { plates += 1 }
                    if kind(i) >> 4 == Cast.Kind.eye.rawValue
                        && (byte(i, 2) != lid.top || byte(i, 3) != lid.head || byte(i, 6) + byte(i, 7) != 0)
                    {
                        slots += 1
                    }
                }
                var open: Window?
                for speech in [false, true] {
                    for (j, blink) in [Float(0), 0.3, 0.6, 1].enumerated() {
                        Visage.hold = blink
                        Visage.say = speech ? 1 : 0
                        guard let visage = Visage(g, w, 7) else { continue }
                        visage.portrait = .ease
                        visage.update(g, look: nil, talk: speech, listen: false, walking: false, still: 1, speech ? 0.13 : 1.5)
                        g.solve()
                        // The eyes compensate for the previous solve's head pitch.
                        if !speech {
                            visage.update(g, look: nil, talk: false, listen: false, walking: false, still: 1, 0.3)
                            g.solve()
                        }
                        let inv = g.palette[lid.head].inverse
                        let bones = g.palette.map { inv * $0 }
                        func posed(_ i: Int, _ a: V4) -> V3 {
                            var q = V4.zero
                            for j in 0..<4 where byte(i, j + 4) > 0 {
                                q += (bones[byte(i, j)] * a) * (Float(byte(i, j + 4)) / 255)
                            }
                            return V3(q.x, q.y, q.z)
                        }
                        func moved(_ i: Int) -> V3 { posed(i, V4(p(i), 1)) }
                        func sample(_ i: Int) -> LidSample {
                            let fold = pow(Float(v[i].c & 255) / 255, 2)
                            let donor = 0.26 + pow(Float(v[i].c >> 16 & 255) / 255, 2) / 32
                            let point = V3(v[i].u, mix(v[i].v, donor, fold), fold)
                            let n = simd_normalize(posed(i, V4(Geo.normal(v[i].n), 0)))
                            return LidSample(point: point, normal: n, v: v[i].v)
                        }
                        if level == 0 && speech && j == 0 && side > 0 {
                            let mouth = Cast.Kind.mouth.rawValue
                            let lip = v.indices.filter { kind($0) == face }.min { a, b in
                                let uv = V2(0.5, 0.4075)
                                return simd_distance_squared(uv, V2(v[a].u, v[a].v)) < simd_distance_squared(uv, V2(v[b].u, v[b].v))
                            }
                            if let lip {
                                // At 0.2 mm spacing, the slit is the gap between skin above and below.
                                let origin = p(lip) - V3(0, 0.006, 0.080)
                                var view = Window(false)
                                func project(_ i: Int) -> V3 { (moved(i) - origin) * 0.5 }
                                for t in stride(from: 0, to: order.count, by: 3) {
                                    let a = Int(order[t]), k = kind(a)
                                    let lining = k >> 4 == mouth
                                    if !lining && (k != face || abs(v[a].u - 0.5) > 0.25 || abs(v[a].v - 0.407) > 0.12) { continue }
                                    view.draw(project(a), project(Int(order[t + 1])), project(Int(order[t + 2])), lining, nil)
                                }
                                let before = rays
                                for x in 0..<view.width {
                                    let column = stride(from: x, to: view.skin.count, by: view.width)
                                    guard let a = column.first(where: { view.skin[$0] >= 0 }),
                                        let b = column.reversed().first(where: { view.skin[$0] >= 0 })
                                    else { continue }
                                    for i in stride(from: a, to: b, by: view.width) where view.skin[i] < 0 {
                                        rays += 1
                                        if view.ball[i] < 0 { escaped += 1 }
                                    }
                                }
                                if rays > before { mouths += 1 }
                            }
                        }
                        let globe = g.palette[k.at(side > 0 ? "LEye" : "REye")]
                        if !speech { tilt = max(tilt, abs(globe.columns.2.y)) }
                        let paint = level == 0 && !speech && j > 0
                        var win = Window(paint)
                        for t in tris {
                            let a = Int(order[t]), b = Int(order[t + 1]), c = Int(order[t + 2])
                            let data = paint && kind(a) == face && abs(v[a].v - 0.27) < 0.05 ? (sample(a), sample(b), sample(c)) : nil
                            win.draw(moved(a) - e, moved(b) - e, moved(c) - e, kind(a) >> 4 == Cast.Kind.eye.rawValue, data)
                        }
                        if j == 0 && !speech && level == 0 { open = win }
                        if paint, let open { blinkSkin[j - 1].compare(w, photos, win, open) }
                        if level == 0 && !speech {
                            // Follow eyeAt on the sclera, including the cached openness and the actual turn.
                            for i in points where kind(i) >> 4 == Cast.Kind.eye.rawValue {
                                let d = p(i) - e
                                guard d.z > 0 && abs(d.x) > 0.007 else { continue }
                                let c = v[i].c
                                func channel(_ shift: Int) -> Float {
                                    let x = Float(c >> shift & 255) / 255
                                    return x * x
                                }
                                let rim = V3(d.x, (channel(0) - 0.5) * 0.020, channel(16) * 0.025)
                                let edge = (bones[lid.top] * V4(rim + e, 1)).y - e.y
                                let y = (moved(i) - e).y
                                let gap = smooth(-0.0012, 0.0055, mix(rim.y, edge, channel(8)) - y)
                                let corner = smooth(0.0148, 0.0050, abs(d.x) / w.eye(side).wide)
                                let low = smooth(-1.05, -0.62, y / 0.0062)
                                let ao = Float(v[i].aux >> 16 & 255) / 255
                                let shade = mix(0.46, 1, gap * mix(0.70, 1, corner) * mix(0.78, 1, low) * mix(0.75, 1, ao))
                                white = min(white, shade)
                                bright = max(bright, shade)
                            }
                        }
                        poses[j] += 1
                        let visible = win.ball.indices.reduce(0) { $0 + (win.visible($1) ? 1 : 0) }
                        if j == 3 { leaks[level] += visible }
                        if j == 0 && visible == 0 { empty += 1 }
                        if j == 0 && !speech && level == 0 {
                            // The iris in eyeAt is a circle on the tangent plane, projected back onto the ball.
                            let ray = simd_normalize(V3(0.070 * side, 0.012 + 0.0061 / lid.radius, 1))
                            let x = 200 + Int((ray.x * lid.radius * Window.scale).rounded())
                            let y = (0..<win.height).last { win.visible($0 * win.width + x) } ?? 0
                            cover.append(ray.y * lid.radius * 1000 - Float(y - 100) * 0.1)
                        }
                        for i in points where kind(i) == face || kind(i) == hair | 3 || kind(i) == hair | 5 {
                            let moving = (0..<4).contains { byte(i, $0 + 4) > 0 && [lid.top, lid.bottom].contains(byte(i, $0)) }
                            if moving && simd_distance(moved(i), e) < lid.radius { inside += 1 }
                        }
                        if !rim.isEmpty {
                            for j in stride(from: 0, to: roots.count - 1, by: 2) {
                                let q = (moved(roots[j]) + moved(roots[j + 1])) * 0.5
                                let joined = (1..<rim.count).contains { i in
                                    let a = moved(rim[i - 1]), d = moved(rim[i]) - a
                                    let t = clampf(simd_dot(q - a, d) / max(1e-12, simd_dot(d, d)), 0, 1)
                                    return simd_distance(a + d * t, q) < 0.00015
                                }
                                if !joined { loose += 1 }
                            }
                        }
                        if !glass.isEmpty {
                            for i in detail + points where kind(i) >> 4 != Cast.Kind.eye.rawValue {
                                let q = moved(i)
                                for t in glass {
                                    let a = p(Int(order[t])), ab = p(Int(order[t + 1])) - a, ac = p(Int(order[t + 2])) - a
                                    let normal = simd_cross(ab, ac)
                                    if abs(normal.z) < 1e-10 { continue }
                                    let u = simd_cross(q - a, ac).z / normal.z, v = simd_cross(ab, q - a).z / normal.z
                                    if min(u, v, 1 - u - v) >= 0 && q.z >= a.z + ab.z * u + ac.z * v {
                                        hits += 1
                                        break
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

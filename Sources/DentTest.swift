import Foundation
import Metal
import simd

// CPU copy of dentPlane, dentFold and scuff (29_dents and 30_geometry). Measure the mask before pixel filtering.
private struct DentSurface {
    let dent: Dent, folds: [V4]

    init(_ d: Dent) {
        dent = d
        folds = d.folds
    }

    func plane(_ d: V3) -> V2 {
        let b = dent.inward
        return V2(-d.x * b.z + d.z * b.x, d.y + 0.68 * simd_dot(d, b))
    }

    func fold(_ p: V2, _ f: V4) -> V3 {
        let axis = V2(f.x, f.y), t = simd_dot(p, axis), h = abs(f.w)
        let bow = (t - 0.46) * (t - 0.46) * f.w * 0.72
        let y = simd_dot(p, perp(axis)) / len(axis) + (f.z - 0.08) * 0.65 + bow
        let envelope = smooth(0.012, 0.26, t) * (1 - smooth(0.55, 1, t))
        let fork = t - (0.23 + h)
        let split = abs(y - (f.w < 0 ? -1 : 1) * fork * (0.18 + 2 * h))
        let main = 1 - smooth(0, f.z, abs(y)), branch = 1 - smooth(0, f.z * 0.68, split)
        let lift = main + 0.52 * branch * smooth(0, 0.17, fork)
        return V3(lift * envelope * h, abs(y), envelope)
    }

    func height(_ p: V2) -> Float {
        min(0.24, folds.reduce(Float(0)) { $0 + fold(p, $1).x })
    }

    // As in dentOffset, the first vertex chooses which fold can cross the triangle.
    func ridge(_ p: V3, _ scooter: Bool) -> Int {
        let d = p - dent.at
        if scooter { return abs(d.y) < 0.21 ? 6 : 7 }
        if simd_length_squared(d) >= dent.radius * dent.radius { return 7 }
        var choice = abs(d.y) < 0.31 ? 6 : 7
        var closest: Float = 0.095
        for (i, f) in folds.enumerated() where abs(f.w) > f.z * 1.12 && dent.depth > 0.04 {
            let y = fold(plane(d), f).y
            if y < closest {
                closest = y
                choice = i + 1
            }
        }
        return choice
    }

    private func grain(_ i: Int) -> Float {
        let s = UInt32(truncatingIfNeeded: i) &* 747796405 &+ 2891336453
        let w = ((s >> ((s >> 28) + 4)) ^ s) &* 277803737
        return Float(((w >> 22) ^ w) & 65535) / 65535
    }

    // The second derivative of smoothstep at the crest is six over the squared half-width.
    func chip(_ t: Float, _ f: V4, _ depth: Float, _ material: M) -> Float {
        guard material == .paint, t > 0.26 && t < 0.55, 6 * depth * abs(f.w) * 0.015 > f.z * f.z else { return 0 }
        let length = 1 / len(V2(f.x, f.y)), run = (t - 0.26) * length
        let cell = Int(run / 0.135)
        let grain = grain(cell + Int(abs(f.w) * 1000))
        let start = Float(cell) * 0.135 + 0.014 + 0.034 * grain
        let end = start + 0.016 + 0.017 * grain
        if end > 0.29 * length || run < start || run > end { return 0 }
        return 0.00065 + 0.0015 * grain
    }

    // Exposed steel or primer, total colouring, sliding scuff, split plastic.
    func wear(_ p: V3, _ space: Clearance, _ mat: M, _ ridge: Int, _ lid: Bool = false) -> V4 {
        let d = p - dent.at
        if ridge == 7 || simd_length_squared(d) >= dent.radius * dent.radius { return .zero }
        let uv = plane(d), scooter = space.kind == .scooter, plate = mat == .plate
        let plastic = mat != .paint || scooter || (abs(p.z) > Spec.all[space.kind]!.L * 0.5 - 0.69 && p.y < space.height + 0.14)
        let force = smooth(0.008, 0.19, dent.depth)
        var edge: Float = 0, patch: Float = 0, mark: Float = 0, deep: Float = 0, split: Float = 0
        if ridge <= 5 && !plastic && !lid {
            let f = folds[ridge - 1], g = fold(uv, f)
            let q = simd_length_squared(d) / (dent.radius * dent.radius)
            let depth = min(space.room(p), dent.depth) * (1 - smooth(0.055, 0.74, q))
            let width = chip(simd_dot(uv, V2(f.x, f.y)), f, depth, mat)
            if g.y * 2 < width { edge = 0.64 }
        }
        if abs(d.y) < 0.10 && abs(simd_dot(d, dent.inward)) < (scooter ? 0.24 : 0.16) {
            let r = len(V2(uv.x, d.y * 1.65)), size = 0.016 + 0.035 * force
            if r < size {
                let chip = grain(Int(floor(uv.x * 310)) + 71 * Int(floor(d.y * 310)))
                patch = (1 - smooth(0.37, 0.76 + 0.24 * chip, r / size)) * (0.24 + 0.76 * force)
            }
            let u = dent.slide < 0 ? uv.x : -uv.x, reach = min(0.80 * dent.radius, 0.11 * abs(dent.slide))
            if abs(dent.slide) > 0.35 && u > 0 && u < reach {
                let h = (d.y + 0.10) * 90, i = Int(h)
                let seed = grain(i + 91), t = u / (reach * (0.09 + 0.91 * seed))
                let y = (h - floor(h) - 0.22 - 0.56 * grain(i + 37)) / 90 - 0.0016 * t * (seed - 0.5)
                if abs(y) * 2 < 0.0005 + 0.0025 * grain(i + 56) {
                    mark = smooth(0, 0.14, t) * (1 - smooth(0.58, 1, t))
                    if grain(i + 15) > 0.84 { deep = mark * force }
                }
            }
        }
        if plate {
            if scooter && abs(d.y) > 0.10 { return .zero }
            let y = p.y - space.plates[p.z > 0 ? 0 : 1]
            let rim = smooth(0.047, 0.055, abs(y))
            let scuff = rim * (1 - smooth(0.026, 0.114, abs(uv.x))) * (0.25 + 0.75 * force)
            return V4(0, 0.18 * scuff, 0, 0)
        }
        if plastic && !plate && !scooter && dent.depth > 0.11 && d.y < 0.04 && d.y > -0.26 {
            let x = uv.x - 0.115 * dent.radius + d.y * 0.31 + 0.59 * max(0, -d.y - 0.11)
            if abs(x) < 0.0013 * smooth(-0.26, -0.13, d.y) { split = force }
        }
        let cut = max(edge, deep, patch), wear = max(cut, mark, split)
        return V4(plastic ? 0 : cut, wear, mark, split)
    }

    func structure(_ m: Mesh, _ speed: Int, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        profile(m, speed, space, title, check)
        if speed == 60 { outlines(m, space, title, check) }
        let nose = Panels.nose(space.kind), side: Float = dent.at.x < 0 ? -1 : 1
        var peak: Float = 0, at: Float = 0, screen: Float = 0, lip: Float = 0, retreat: Float = 0
        var angle: Float = 0, wing: Float = 0, lamp: Float = 0, door: Float = 0
        var clip: Float = 0, bars: Float = 0
        let hits = [self]
        for v in m.v where v.pz > 0 && v.py > 0.15 {
            let p = V3(v.px, v.py, v.pz), x = p.x * side
            let tag = Int((v.dirt * 255).rounded()), d = space.offset(p, hits, 0, tag)
            if tag == 1 {
                let t = (nose.y - p.z) / (nose.y - nose.x)
                if d.y > peak {
                    peak = d.y
                    at = t
                }
                if t > 0.7 { screen = max(screen, d.y) }
                if space.leading(x) - p.z < 0.006 {
                    lip = max(lip, d.y)
                    retreat = max(retreat, -d.z)
                }
            }
            if tag == 4 && x > 0 { door = max(door, -d.z) }
            if tag == 2 && x > 0 && simd_distance(V3(x, p.y, p.z), space.front) < 0.105 { lamp = max(lamp, -d.z) }
            if tag == 5 && abs(x) < 0.038 && p.z > nose.y { bars = max(bars, -d.z) }
            if x < 0.5 || p.z < space.tyre.z + 0.21 { continue }
            if p.y > nose.z - 0.10 && p.y < nose.z + 0.18 { wing = max(wing, d.x * side) }
            if p.y < nose.z - 0.08 && p.y > nose.z - 0.24 && p.z > space.tyre.z + 0.35 {
                angle = max(angle, atan2(-d.y, x - 0.235) * 180 / .pi)
            }
            if abs(p.y - nose.z) < 0.014 { clip = max(clip, -d.y) }
        }
        let scale: Float = speed == 60 ? 1 : speed == 35 ? 0.25 : 0
        func fits(_ x: Float, _ a: Float, _ b: Float) -> Bool { x >= a * scale && x <= b * scale + 0.0001 }
        check(
            fits(peak, 0.08, 0.16) && screen <= 0.12 && (speed == 15 || (0.28...0.39).contains(at)),
            "\(title) crest \(peak * 100) cm at \(100 * at)% from front, screen end \(screen * 100) cm")
        check(
            fits(lip, 0.03, speed == 60 ? 0.09 : 0.08) && retreat >= 0.06 * scale && fits(angle, 5, 9) && clip >= 0.014 * scale
                && bars > 0.008 * scale - 0.0001,
            "\(title) lid up \(lip * 100) cm back \(retreat * 100) cm bumper \(angle)° clip gap \(clip * 100) cm grille \(bars * 100) cm")
        check(
            fits(wing, 0.02, 0.05) && fits(lamp, 0.04, 0.08) && door >= 0.001 * scale,
            "\(title) wing \(wing * 100) cm door gap reduced \(door * 1000) mm lamp back \(lamp * 100) cm")
    }

    // Compare the displaced shut lines at the same millimetre marks, including the short van bonnet.
    func outlines(_ mesh: Mesh, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        let nose = Panels.nose(space.kind)
        let strength = clampf((dent.depth / (dent.inward.z * dent.inward.z) - 0.030) / 0.217, 0, 1)
        let corner = dent.cornerLip
        let half = Dent.lipHalf(space.kind)
        var positions = [Int](), narrow: Float = 1, wide: Float = 0, trough: Float = 1, fraction: Float = 1
        var slope: Float = 0, shoulder: Float = 100, end = 2000, tip: Float = 0, radius: Float = 1
        var carry: Float = 1, drift: Float = 1, tail: Float = 0, bad = 0
        let edge = mesh.v.compactMap { v -> V3? in
            guard Int((v.dirt * 255).rounded()) == 1 && abs(space.leading(v.px) - v.pz) < 0.006 else { return nil }
            return V3(v.px, v.py, v.pz)
        }
        var lines = [[Float]](), vertices = [[Float]](), counts = SIMD3<Int>.zero
        var lowest: Float = 1, highest: Float = 0
        for seed in 0..<12 {
            var hit = dent
            hit.lipSeed = UInt32(seed)
            let strikes = [DentSurface(hit)]
            func height(_ x: Float, _ back: Float = 0) -> Float {
                let p = V3(x, nose.z + 0.16, space.leading(x) - 0.003 - back)
                return space.offset(p, strikes, 0, 1).y
            }
            let step: Float = 0.001
            let line = (-half...half).map { height(Float($0) * step) }
            lines.append(line)
            vertices.append(edge.map { (space.offset($0, strikes, 0, 1).y * 3400).rounded() / 3400 })
            var rising = false, peaks = [Int]()
            for i in 1..<line.count {
                let dy = line[i] - line[i - 1]
                slope = max(slope, abs(dy) / step)
                if dy > 0 { rising = true }
                if rising && dy < 0 {
                    peaks.append(i - 1)
                    rising = false
                }
            }
            guard let start = line.firstIndex(where: { $0 > 0 }), let finish = line.lastIndex(where: { $0 > 0 }),
                start > 0, finish < 2 * half, (1...3).contains(peaks.count), peaks.count == (Int(hit.buckles(space.kind).w) & 3)
            else {
                bad += 1
                continue
            }
            counts[peaks.count - 1] += 1
            let width = Float(finish - start + 2) / Float(2 * half)
            narrow = min(narrow, width)
            wide = max(wide, width)
            let tallest = peaks.max { line[$0] < line[$1] }!
            positions.append(tallest - half)
            highest = max(highest, line[tallest])
            tip = max(tip, line[start], line[finish])
            end = min(end, peaks[0] - start + 1, finish + 1 - peaks.last!)
            if start + finish == 2 * half || line[start...finish].contains(0) { bad += 1 }
            if corner && (start >= half || finish <= half || peaks.contains(where: { Float($0 - half) * hit.at.x <= 0 })) {
                bad += 1
            }
            var previous = start - 1
            for (i, peak) in peaks.enumerated() {
                var next = finish + 1
                if i + 1 < peaks.count {
                    let other = peaks[i + 1]
                    next = (peak...other).min { line[$0] < line[$1] }!
                    trough = min(trough, line[next])
                    fraction = min(fraction, line[next] / min(line[peak], line[other]))
                }
                let h = line[peak], x = Float(peak - half) * step
                lowest = min(lowest, h)
                shoulder = min(shoulder, Float(min(peak - previous, next - peak)) * step / h)
                previous = next
                let bend = 2 * h - height(x - 0.005) - height(x + 0.005)
                radius = min(radius, 0.000025 / max(0.000001, bend))
                // Subtract the main fold so its own slope cannot pass for a crease.
                func residual(_ u: Float, _ back: Float) -> Float {
                    let p = V3(u, nose.z + 0.16, space.leading(u) - 0.003 - back)
                    let base = space.bonnetFold(p, 1, hit, folds[0], strength, closed: true)
                    // Check the start on the displaced sheet. Farther back the wheel stop can mask both folds.
                    let raised = back == 0.12 ? height(u, back) : space.bonnetFold(p, 1, hit, folds[0], strength).y
                    return raised - base.y
                }
                let direction: Float = x < 0 ? -1 : 1
                let centre = x + direction * 0.021
                let sides = max(residual(centre - 0.085, 0.12), residual(centre + 0.085, 0.12))
                carry = min(carry, (residual(centre, 0.12) - sides) / h)
                let outward = residual(x + direction * 0.045, 0.25)
                drift = min(drift, outward - residual(x, 0.25))
                tail = max(tail, abs(residual(x + direction * 0.08, 0.45)))
            }
        }
        var minimum: Float = 1, distinct = 0, packedMinimum: Float = 1, packedPairs = 0
        for i in lines.indices {
            for j in 0..<i {
                var delta: Float = 0
                for x in lines[i].indices { delta = max(delta, abs(lines[i][x] - lines[j][x])) }
                minimum = min(minimum, delta)
                if delta >= 0.025 { distinct += 1 }
                var packed: Float = 0
                for x in edge.indices { packed = max(packed, abs(vertices[i][x] - vertices[j][x])) }
                packedMinimum = min(packedMinimum, packed)
                if packed >= 0.025 { packedPairs += 1 }
            }
        }
        check(
            distinct >= 60 && counts.x > 0 && counts.y > 0 && counts.z > 0 && lowest >= 0.030 && highest <= 0.09001,
            "\(title) 12 seeds, \(distinct)/66 pairs differ by at least 2.5 cm, minimum \(minimum * 100) cm, "
                + "one/two/three waves \(counts), heights \(lowest * 100)...\(highest * 100) cm")
        check(
            packedPairs >= 60,
            "\(title) at \(edge.count) lip vertices, \(packedPairs)/66 packed pairs differ by ≥2.5 cm, minimum \(packedMinimum * 100) cm"
        )
        let spread = (positions.max() ?? 0) - (positions.min() ?? 0)
        check(
            bad == 0 && spread >= 250 && narrow >= 0.45 && wide <= 1 && trough >= 0.012 && fraction >= 0.30,
            "\(title) \(bad) malformed outlines, peak spread \(spread) mm, widths \(narrow*100)...\(wide*100)%, "
                + "minimum trough \(trough*100) cm, \(fraction*100)% of lower crest")
        check(
            slope <= tan(24 * Float.pi / 180) && shoulder >= 2.2 && end >= 120 && radius >= 0.04 && tip < 0.0001,
            "\(title) steepest \(atan(slope)*180/Float.pi)°, shortest shoulder \(shoulder) heights, ends \(end) mm, "
                + "min radius \(radius*100) cm, end rise in 1 mm \(tip*1000) mm")
        check(
            carry > 0.08 && drift > 0 && tail < 0.0001,
            "\(title) least crease contrast at 12 cm \(carry*100)%, "
                + "outward rise at 25 cm \(drift*1000) mm, remaining at 45 cm \(tail*1000) mm")
    }

    func profile(_ m: Mesh, _ speed: Int, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        let nose = Panels.nose(space.kind), length = nose.y - nose.x
        let corner = abs(dent.at.x) > 0.52, side: Float = dent.at.x < 0 ? -1 : 1
        let hits = [self]
        var lo: Float = 1, hi: Float = 0, far: Float = 0, hinges: Float = 0, recess: Float = 1
        var run = 0, longest = 0, contacts = 0, peaks = 0
        var prev: Float = -1, ascending = false
        let half = Dent.lipHalf(space.kind) / 10
        for i in -half...half {
            let x = Float(i) * 0.01 * side
            let p = V3(x, nose.z + 0.16, space.leading(x) - 0.003)
            let lip = space.offset(p, hits, 0, 1), gap = lip.y
            lo = min(lo, gap)
            hi = max(hi, gap)
            if gap > 0.002 {
                recess = min(recess, lip.z - space.offset(p, hits, 0, 8).z)
            }
            if i < 0 {
                if gap == 0 { far = max(far, simd_length(lip)) }
                far = max(far, prev - gap)
            }
            if gap <= 0.0005 && prev > 0.0005 { contacts += 1 }
            if gap > prev { ascending = true }
            if gap < prev && ascending {
                peaks += 1
                ascending = false
            }
            run = abs(gap - prev) < 0.0001 ? run + 1 : 0
            longest = max(longest, run)
            prev = gap
        }
        for sign in [Float(-1), 1] {
            let p = V3(sign * 0.56, space.screen, nose.x)
            hinges = max(hinges, simd_length(space.offset(p, hits, 0, 1)))
        }
        let limit: Float = speed == 15 ? 0 : speed == 35 ? 0.010 : 0.09001
        let expected = speed == 15 ? 0 : (Int(dent.buckles(space.kind).w) & 3)
        let broken = contacts == 1 && peaks == expected && (!corner || far == 0)
        check(
            hinges == 0 && lo == 0 && hi <= limit && (speed != 60 || (hi >= 0.04 && broken)),
            "\(title) lip \(lo*100)...\(hi*100) cm hinges \(hinges) m touches \(contacts) flat \(longest) cm ridges \(peaks)/\(expected)"
        )
        if corner {
            check(far == 0, "\(title) reverse rise or movement beyond far taper \(far*1000) mm")
        }
        if speed > 15 {
            check(recess >= 0.03 && recess < 1, "\(title) least recess behind opening \(100*recess) cm")
        }
        if speed == 60 && !corner {
            var left: Float = 0, right: Float = 0, first: Float = 1, last: Float = 0
            for i in -25...25 {
                let x = Float(i) * 0.01
                var peak: Float = 0, at: Float = 0, previous: Float = 0
                // Find the highest rising section behind the edge. The edge itself can now stand higher.
                for j in 0...200 {
                    let back = length * Float(j) / 400
                    let p = V3(x, space.screen, space.leading(x) - back)
                    let y = space.offset(p, hits, 0, 1).y
                    if j > 0 && y > previous && y > peak {
                        peak = y
                        at = back
                    }
                    previous = y
                }
                if i < -18 { left = max(left, peak) }
                if i > 18 { right = max(right, peak) }
                first = min(first, at)
                last = max(last, at)
            }
            let ratio = max(left, right) / min(left, right)
            check(
                (1.3...2.5).contains(ratio) && min(left, right) >= 0.06 && max(left, right) <= 0.13,
                "\(title) left \(left*100) right \(right*100) cm crest ratio \(ratio), need both 6...13 cm and ratio 1.3...2.5")
            check(
                first >= 0.25 * length && last <= 0.4 * length && (0.04...0.09).contains(last - first),
                "\(title) crest \(first/length)...\(last/length) of length, wander \(100*(last-first)) cm")
        }
        let k = clampf((dent.depth / (dent.inward.z * dent.inward.z) - 0.030) / 0.217, 0, 1)
        var width: Float = 0, end: Float = 0, wider = 0
        for i in 0...75 {
            let distance = Float(i) / 100
            let gap = space.clipGap(nose.w - distance, k)
            if i > 0 && gap > width { wider += 1 }
            if gap > 0 { end = distance }
            width = gap
        }
        let tip = space.clipGap(nose.w, k)
        check(
            wider == 0 && width == 0 && tip <= 0.030 && (speed == 15 ? tip == 0 : (0.40...0.70).contains(end)),
            "\(title) bumper wedge \(100*tip) to \(100*width) cm, run \(100*end) cm, increases \(wider)")
        badge(m, space, title, check)
    }

    func badge(_ m: Mesh, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        if space.kind == .van { return }
        let hits = [self], pins = m.v.filter { $0.dirt == Panels.badge }
        if space.lostBadge(dent) {
            check(!pins.isEmpty, "\(title) badge off, \(pins.count) vertices clipped")
            return
        }
        var faces = [DentFace]()
        func point(_ v: Vtx) -> V3 {
            let p = V3(v.px, v.py, v.pz)
            return p + space.offset(p, hits, 0, Int((v.dirt * 255).rounded()))
        }
        for mat in [M.paint, .trim, .chrome, .flat] {
            let list = m.idx[mat.rawValue]
            for i in stride(from: 0, to: list.count, by: 3) {
                let v = m.v[Int(list[i])]
                if abs(v.px) > 0.16 || v.pz < space.front.z - 0.1 || v.dirt == Panels.badge { continue }
                faces.append(DentFace(point(v), point(m.v[Int(list[i + 1])]), point(m.v[Int(list[i + 2])])))
            }
        }
        var nearest: Float = 1, supported = 0
        for pin in pins {
            let p = point(pin), d = V3(0, 0, -1)
            var gap: Float = 1
            for face in faces { gap = face.hit(p - d * 0.01, d, gap) }
            gap = abs(gap - 0.01)
            nearest = min(nearest, gap)
            if gap < 0.009 { supported += 1 }
        }
        check(nearest < 0.005 && supported > 6, "\(title) badge seat \(nearest*1000) mm, \(supported)/\(pins.count) supported")
        if space.kind == .sport {
            var bend: Float = 0
            for i in -6...6 {
                var last = V3.zero
                for j in -41...41 {
                    var q = SportCar.hull.front(Float(abs(j)) * 0.01, 0.50 + Float(i) * 0.005)
                    if j < 0 {
                        q.p.x = -q.p.x
                        q.n.x = -q.n.x
                    }
                    let turn = space.normal(q.p, q.n, space.offset(q.p, hits), hits) - q.n
                    if j > -41 { bend = max(bend, simd_distance(last, turn)) }
                    last = turn
                }
            }
            check(bend < 0.05, "\(title) sports nose largest change in normal bend per cm \(bend)")
        }
    }

    // Mean-centred autocorrelation across a 1.5 m swath. Pool parallel cuts before finding secondary maxima.
    func repetition() -> (Float, Float) {
        let n = 300
        var values = [Float](repeating: 0, count: n)
        for j in -14...14 {
            var row = (0..<n).map { height(V2(Float($0 - n / 2) * 0.005, Float(j) * 0.05)) }
            let mean = row.reduce(0, +) / Float(n)
            for i in row.indices { row[i] -= mean }
            for lag in values.indices {
                var sum: Float = 0
                for i in lag..<n { sum += row[i] * row[i - lag] }
                values[lag] += sum
            }
        }
        var peak: Float = 0, wavelength: Float = 0
        for i in 1..<(n - 1) where values[i] > values[i - 1] && values[i] >= values[i + 1] && values[i] > peak {
            peak = values[i]
            wavelength = Float(i) * 0.005
        }
        return (peak / max(values[0], 1e-8), wavelength)
    }
}

// CPU copy of dentOffset and dentNormal in Shaders/29_dents.metal. Both sample the surface 2 mm along each tangent.
private extension Clearance {
    // As in bonnetFold in 29_dents.metal, measure back from the curved shut line.
    func leading(_ x: Float) -> Float {
        let u = min(abs(x) * 20, 15), i = min(14, Int(u)), j = i + 1
        return mix(edge[i / 4][i % 4], edge[j / 4][j % 4], u - Float(i))
    }

    func bonnetFold(_ p: V3, _ tag: Int, _ hit: Dent, _ seed: V4, _ k: Float, closed: Bool = false) -> V3 {
        let nose = Panels.nose(kind), length = nose.y - nose.x
        let side: Float = abs(hit.at.x) > 0.08 ? (hit.at.x < 0 ? -1 : 1) : (seed.w < 0 ? -1 : 1)
        let u = p.x * side, x = abs(u), phase = (seed.z - 0.081) * 22
        let corner = smooth(0.28, 0.52, abs(hit.at.x))
        let reach = mix(1, smooth(0, 0.051, u), corner)
        let edge = leading(x), back = max(0, edge - p.z - 0.005)
        // Leave enough room for the recessed return in front of the wheel.
        let room = smooth(0.055, 0.197, edge - core.z)
        let width = length < 0.5 ? Float(0.78) : nose.z < 0.5 ? 0.605 : 0.68
        let panel = reach * (1 - smooth(width - 0.11, width, x)) * smooth(0, 0.10, p.z - nose.x)
        let span = room * panel
        let crest = length * (length < 0.5 ? 0.298 : 0.32) + min(0.031, length * 0.056) * sin(12 * u + 0.65 * phase)
        let t = min(1, back / crest)
        let roof = max(0, min(t, 1 - (back - crest) / (length * (0.18 + 0.19 * k))))
        let high = mix(0.071, 0.116, smooth(-0.19, 0.18, u)) * (1 - 0.13 * smooth(0.18, 0.33, x))
        // Match bonnetFold in 29_dents. Share the trough in proportion to the two heights.
        let lobes = hit.buckles(kind)
        let ends = Int(lobes.w)
        var left = Float((ends >> 13) - 1024) * 0.001
        var right = Float(((ends >> 2) & 2047) - 1024) * 0.001
        var a: Float = 0, b: Float = 0, crease: Float = 0, tallest: Float = 0
        for i in 0..<(ends & 3) {
            let bits = Int(lobes[i])
            let centre = Float((bits >> 7) - 1024) * 0.001
            let height = Float(bits & 127) * 0.001
            tallest = max(tallest, height)
            if centre <= p.x {
                left = centre
                a = height
            } else if b == 0 {
                right = centre
                b = height
            }
            let drift = (centre < 0 ? Float(-0.18) : 0.18) * back
            crease += (0.006 + 0.08 * height) * (1 - smooth(0, 0.088, abs(p.x - centre - drift)))
        }
        let lip: Float
        if min(a, b) == 0 {
            lip = mix(a, b, smooth(left, right, p.x))
        } else {
            let valley = mix(left, right, a / (a + b))
            let low = max(0.0135, 0.37 * min(a, b), 0.26 * max(a, b))
            lip = p.x < valley ? mix(a, low, smooth(left, valley, p.x)) : mix(low, b, smooth(valley, right, p.x))
        }
        let ridge = closed ? 0 : lip / 0.09
        let carry = (1 - t) * (1 - t) * (1 - smooth(0, 0.12, back))
        let trail = smooth(0, 0.09, back) * (1 - smooth(0.14, min(0.42, length * 0.75), back))
        let rise = lip * mix(0.055 / tallest, 1, smooth(0.3, 1, k)) * carry + crease * trail
        let lift = (high * roof * span + (closed ? 0 : rise) * (0.44 + 0.56 * k) * smooth(0, 0.10, p.z - nose.x)) * k
        let retreat = (0.063 + 0.046 * ridge + 0.008 * sin(18 * u + phase) * roof) * (1 - 0.68 * t)
        let push = retreat * (1 - smooth(crest, crest + 0.19 * length, back)) * k
        if tag == 8 || tag == 9 {
            let sink = smooth(0, 0.14, k) * smooth(0, 0.025, max(span, ridge)) * (1 - smooth(0.36, 0.55, back / length))
            return V3(0, tag == 8 ? lift : -0.023 * sink, -push * span - 0.041 * sink)
        }
        return V3(0, lift, -push * span)
    }

    func clipGap(_ u: Float, _ k: Float) -> Float {
        0.029 * k * clampf(1 - (Panels.nose(kind).w - u) / 0.56, 0, 1)
    }

    func frontFold(_ p: V3, _ tag: Int, _ hit: Dent, _ move: V3, _ seed: V4) -> V3 {
        let nose = Panels.nose(kind), side: Float = hit.at.x < 0 ? -1 : 1
        let force = hit.depth / (hit.inward.z * hit.inward.z)
        let k = clampf((force - 0.030) / 0.217, 0, 1)
        let recess: Float = p.x * side > 0 ? 0.062 : 0.012
        if tag == 2 && p.z > 0 { return V3(0, 0, -recess * k) }
        if tag == 1 || tag == 8 || tag == 9 { return bonnetFold(p, tag, hit, seed, k) }
        if k == 0 { return simd_dot(move, hit.inward) < 0 ? .zero : move }
        let x = abs(p.x), u = p.x * side
        var m = move
        let f = smooth(0.030, 0.061, force) * smooth(0, 0.098, simd_distance(hit.at, p))
        let along = smooth(tyre.z + 0.04, tyre.z + 0.35, p.z)
        let top = smooth(nose.z - 0.055, nose.z + 0.034, p.y)
        let high = smooth(nose.y - 0.46, nose.y - 0.08, p.z)
        let lamp = V3(x, p.y, p.z) - front
        let socket = 1 - smooth(0.085, 0.285, simd_length(lamp))
        let push = high * 0.056 + socket * (recess - high * 0.056)
        let mount = max(top * high, socket) * f
        m = mix3(m, V3(0, 0, -push * k), mount)
        // The bumper turns about the last fastener. The other wing stays clipped.
        let height = p.y - nose.z, gap = clipGap(u, k)
        let lower = max(0, u - 0.235) * 0.120 * k
        let drop = mix(gap, lower, smooth(0.026, 0.088, -height)) * (1 - smooth(-0.016, 0.016, height))
        m.y = mix(m.y, -drop, f * along * (1 - smooth(0.018, 0.046, height)))
        m.z -= 0.043 * smooth(0, 0.006, gap) * (1 - smooth(0.014, 0.058, abs(height))) * along * f
        let swell = smooth(nose.w - 0.23, nose.w - 0.085, u) * along * smooth(nose.z - 0.18, nose.z, p.y)
        m.x = mix(m.x, side * 0.038 * k, swell * f)
        if tag == 4 && u > 0 { m.z = -0.0029 * k }
        if tag == 5 && p.z > nose.y {
            let snap = (1 - smooth(0.012, 0.145, x)) * k
            m.z -= 0.044 * snap
            m.y -= (p.x < 0 ? 0.024 : 0.007) * snap
        }
        return m
    }

    // The face, frame and fasteners share one bend. Keep the bumper behind even the long triangles of the holder.
    func plateFold(_ p: V3, _ tag: Int, _ hit: Dent, _ move: V3) -> V3 {
        let front = p.z > 0, sign: Float = front ? 1 : -1
        let centre = V3(front ? 0 : mounts.z, front ? plates.x : plates.y, front ? mounts.x : mounts.y)
        let q = p - centre
        let band = max(abs(q.x) - 0.28, abs(q.y) - 0.070, abs(q.z) - 0.072)
        var seat = 1 - smooth(0, 0.082, band)
        // Blend the painted bridge into both wings without a rectangular shoulder.
        if kind == .sport && front && q.y > 0 {
            let bridge = (1 - smooth(0.095, 0.588, abs(q.x))) * (1 - smooth(0.14, 0.282, q.y))
            seat = mix(seat, bridge * smooth(-0.255, -0.154, q.z), smooth(0.065, 0.124, q.y))
        }
        if seat == 0 || hit.inward.z * sign > -0.60 { return move }
        let weight = 1 - smooth(0.06, 0.84, simd_distance_squared(centre, hit.at) / (hit.radius * hit.radius))
        let reserve: Float = tag == 3 || tag == 6 ? 0.048 : 0
        let depth = min(hit.depth, max(0, room(centre) - reserve)) * weight
        let bend = q.x * (0.12 * hit.at.x + 0.34 * q.x)
        let clear: Float = tag == 6 ? 0.111 : tag == 3 ? 0.074 : 0
        let z = sign * ((tag == 6 ? 0.0035 : 0) - depth * (0.99 - bend - clear))
        return mix3(move, V3(0, 0, z), seat)
    }

    func lostBadge(_ hit: Dent) -> Bool {
        kind != .sport && hit.at.z > tyre.z && hit.inward.z < -0.70 && hit.depth > 0.030 * hit.inward.z * hit.inward.z
    }

    func offset(_ p: V3, _ dents: [DentSurface], _ role: Int = 0, _ tag: Int = 0) -> V3 {
        var total = V3.zero
        for surface in dents {
            var delta = V3.zero
            let a = surface.dent
            if tag == 10 && lostBadge(a) { return .zero }
            let d = p - a.at, s = simd_dot(d, d), side: Float = a.at.x < 0 ? -1 : 1
            if kind == .scooter {
                let k = smooth(0.005, 0.13, a.depth)
                if role == 2 && a.at.z > -0.12 && p.x * side > 0.15 {
                    delta += V3(-side * 0.052, -0.061, -0.09) * k * smooth(1.08, 1.21, p.y)
                }
                if role == 3 && a.at.z > 0.4 && abs(p.x) < 0.07 {
                    delta += V3(0.027, 0.038, -0.028) * k * smooth(0.64, 0.81, p.z) * smooth(0.29, 0.36, p.y)
                }
                total += delta
                continue
            }
            let nose = kind != .bus && a.inward.z < -0.70 && a.at.z > tyre.z && p.z > 0
            if s >= a.radius * a.radius && !nose && tag != 6 && tag != 3 { continue }
            let b = a.inward, q = s / (a.radius * a.radius)
            let bowl = 1 - smooth(0.055, 0.74, q), rim = smooth(0.55, 0.76, q) * (1 - smooth(0.76, 1, q))
            let fold = surface.height(surface.plane(d))
            let hard = smooth(0.085, 0.21, a.depth), end = smooth(0.5, 0.92, abs(b.z))
            let depth = mix(min(0.30, room(p), a.depth), a.depth, end)
            let crush: Float = tag == 7 ? 0.99 - fold * end : 0.89 + 0.10 * end - fold
            delta += b * (depth * (bowl * crush - 0.042 * rim))
            delta.y -= depth * (1 - end) * bowl * clampf(d.y, -0.35, 0.35) * 0.43
            if kind != .bus && b.z < 0 {
                delta.y += a.depth * bowl * end * smooth(0.015, 0.22, d.y) * (0.39 - fold)
            }
            let loose = smooth(-0.16, 0.31, p.x * side)
            delta.y -= a.depth * bowl * end * hard * loose * (1 - smooth(-0.17, 0.01, d.y)) * 0.34
            if nose {
                delta = frontFold(p, tag, a, delta, surface.folds[0])
                if tag == 1 || tag == 8 || tag == 9 {
                    total += delta
                    continue
                }
            }
            total += plateFold(p, tag, a, delta)
        }
        let delta = total
        let length = simd_length(delta)
        if length == 0 { return .zero }
        let free: Float = kind == .scooter ? 0.124 : min(0.30, room(p))
        if (tag == 1 || tag == 8) && delta.y > 0 && p.z + delta.z > mounts.w {
            let height = p.y + min(delta.y, 0.118) - tyre.y - 0.15
            let wheel = len(V2(height, p.z + delta.z - tyre.z))
            if abs(p.x + delta.x) < tyre.x || wheel > core.w + 0.004 {
                var lift = delta * min(1, 0.30 / length)
                lift.y = min(lift.y, p.z < mounts.w + 0.22 ? 0.118 : 0.137)
                return lift
            }
        }
        return delta * min(1, free / length)
    }

    func normal(_ p: V3, _ n: V3, _ move: V3, _ dents: [DentSurface], _ role: Int = 0, _ tag: Int = 0) -> V3 {
        if move == .zero { return n }
        // The badge sits on a broad bow. Ignore the tight folds of the fasteners under the paint.
        if kind == .sport && tag == 0 && p.z > 1.87 && p.y > 0.39 && abs(p.x) < 0.65 {
            var slope: Float = 0
            for surface in dents where surface.dent.inward.z < -0.70 {
                let a = surface.dent
                let w = 1 - smooth(0.06, 0.84, simd_distance_squared(V3(0, plates.x, mounts.x), a.at) / (a.radius * a.radius))
                slope += a.depth * w * (0.12 * a.at.x + 0.68 * p.x)
            }
            let bow = simd_normalize(n - V3(n.z * clampf(slope, -0.28, 0.28), 0, 0))
            let blend = smooth(1.87, 1.96, p.z) * smooth(0.39, 0.455, p.y) * (1 - smooth(0.43, 0.65, abs(p.x)))
            if blend == 1 { return bow }
            return simd_normalize(mix3(tangentNormal(p, n, move, dents, role, tag), bow, blend))
        }
        return tangentNormal(p, n, move, dents, role, tag)
    }

    func tangentNormal(_ p: V3, _ n: V3, _ move: V3, _ dents: [DentSurface], _ role: Int, _ tag: Int) -> V3 {
        let u = simd_normalize(simd_cross(n, abs(n.y) < 0.9 ? V3(0, 1, 0) : V3(1, 0, 0))) * 0.002
        let v = simd_cross(n, u), x = u + (offset(p + u, dents, role, tag) - move), y = v + (offset(p + v, dents, role, tag) - move)
        var w = simd_cross(x, y) * 250000
        let z = simd_dot(w, n)
        w += n * (max(z, 0.15, 0.68 * simd_length(w - n * z)) - z)
        return simd_normalize(w)
    }
}

// Two-sided like lamp shadows. Keep the segment finite so the other side of the car cannot mask a miss.
private struct DentFace {
    let a: V3, u: V3, v: V3
    init(_ a: V3, _ b: V3, _ c: V3) {
        self.a = a
        u = b - a
        v = c - a
    }

    func hit(_ p: V3, _ d: V3, _ far: Float) -> Float {
        let h = simd_cross(d, v), det = simd_dot(u, h)
        if abs(det) < 1e-11 { return far }
        let s = p - a, x = simd_dot(s, h) / det
        if x < 0 || x > 1 { return far }
        let q = simd_cross(s, u), y = simd_dot(d, q) / det
        if y < 0 || x + y > 1 { return far }
        let t = simd_dot(v, q) / det
        return t > 0.0001 ? min(t, far) : far
    }
}

private extension DentSurface {
    // Check that the cut tips and a single light crack actually land on the curved cover (lampGlass).
    static func covers(_ m: Mesh, _ k: Kind, _ check: (Bool, String) -> Void) {
        let indices = m.idx[M.glass.rawValue]
        for end in [Float(1), -1] {
            if k == .bus && end < 0 { continue }
            var faces = [DentFace]()
            func uv(_ index: UInt32) -> V3 {
                let v = m.v[Int(index)]
                return V3(v.u, end > 0 ? v.v : 1 - v.v, 0)
            }
            for i in stride(from: 0, to: indices.count, by: 3) {
                let a = m.v[Int(indices[i])]
                if a.dirt != Panels.cover || a.px <= 0 || a.pz * end <= 0 { continue }
                faces.append(DentFace(uv(indices[i]), uv(indices[i + 1]), uv(indices[i + 2])))
            }
            func covered(_ x: Float, _ y: Float) -> Bool {
                faces.contains { $0.hit(V3(x, y, 1), V3(0, 0, -1), 2) < 2 }
            }
            let tips = [V2(0.133, 0.43), V2(0.236, 0.72), V2(0.471, 0.22), V2(0.688, 0.49), V2(0.829, 0.36)]
            let shards = tips.filter { covered($0.x, $0.y) }.count
            var crack = 0
            for i in 1...19 {
                let x = Float(i) * 0.05
                let y = 0.32 + x * 0.57 - 0.22 * abs(x - 0.38) - 0.04 * sin(x * 31)
                if covered(x, end > 0 ? y : 1 - y) { crack += 1 }
            }
            check((3...7).contains(shards) && crack >= 14, "\(k) lamp z sign \(end) shard tips \(shards) crack samples \(crack)/19")
        }
    }

    // Look straight at both taxi doors. A few millimetres of lining through the skin read as black patches.
    func doors(_ mesh: Mesh, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        let hits = [self]
        var outer = [DentFace](), inner = [DentFace]()
        func point(_ index: UInt32) -> V3 {
            let v = mesh.v[Int(index)], p = V3(v.px, v.py, v.pz)
            return p + space.offset(p, hits, 0, Int((v.dirt * 255).rounded()))
        }
        for mat in [M.paint, .leather, .trim] {
            let list = mesh.idx[mat.rawValue]
            for i in stride(from: 0, to: list.count, by: 3) {
                let v = mesh.v[Int(list[i])]
                if v.px > -0.45 || abs(v.pz) > 1 || v.py > 1.1 { continue }
                let t = DentFace(point(list[i]), point(list[i + 1]), point(list[i + 2]))
                if mat == .paint { outer.append(t) } else { inner.append(t) }
            }
        }
        var samples = 0, blocked = 0
        for j in -46...46 {
            for i in 46...87 {
                let eye = V3(-1.2, Float(i) * 0.01, Float(j) * 0.01), d = V3(1, 0, 0)
                var t: Float = 0.75
                for face in outer { t = face.hit(eye, d, t) }
                if t == 0.75 { continue }
                samples += 1
                if inner.contains(where: { $0.hit(eye, d, t) < t }) { blocked += 1 }
            }
        }
        check(samples > 3500 && blocked == 0, "\(title) lining through doors \(blocked)/\(samples) rays")
    }

    func rays(_ m: Mesh, _ trace: Mesh, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        let hits = [self], tag = Damage.rayTag(37, [dent]), limit = dent.depth + 0.06
        func skipped(_ origin: UInt32, _ t: Float) -> Bool {
            origin == tag & 65535 && t <= Float(tag >> 16) * 0.001
        }
        func rest(_ v: Vtx) -> V3 { V3(v.px, v.py, v.pz) }
        var probes = [(V3, V3)]()
        let paint = m.idx[M.paint.rawValue]
        for i in stride(from: 0, to: paint.count, by: 3) {
            let v = m.v[Int(paint[i])], p = rest(v)
            if simd_distance_squared(p, dent.at) > dent.radius * dent.radius || simd_length_squared(V3(v.nx, v.ny, v.nz)) < 0.5 { continue }
            let tag = Int((v.dirt * 255).rounded()), move = space.offset(p, hits, 0, tag)
            if simd_length_squared(move) < 0.000025 { continue }
            let n = space.normal(p, simd_normalize(V3(v.nx, v.ny, v.nz)), move, hits, 0, tag)
            if simd_dot(n, dent.inward) < -0.32 { probes.append((p + move, n)) }
        }
        let proxy = space.traceTransform(matrix_identity_float4x4, [dent])
        var rays = 0, blocked = 0, close = 0
        var counts = [0, 0, 0]
        for model in counts.indices {
            let mesh = model == 2 ? m : trace
            let points = mesh.v.map { v -> V3 in
                let p = rest(v)
                if model == 0 { return p }
                if model == 1 {
                    let q = proxy * V4(p, 1)
                    return V3(q.x, q.y, q.z)
                }
                return p + space.offset(p, hits, 0, Int((v.dirt * 255).rounded()))
            }
            var faces = [DentFace]()
            for mat in M.allCases where !M.blends.contains(mat) {
                let list = mesh.idx[mat.rawValue]
                for i in stride(from: 0, to: list.count, by: 3) {
                    let a = points[Int(list[i])]
                    if simd_distance_squared(a, dent.at) > 3.24 { continue }
                    faces.append(DentFace(a, points[Int(list[i + 1])], points[Int(list[i + 2])]))
                }
            }
            for i in stride(from: 0, to: probes.count, by: max(1, probes.count / 24)) {
                let (p, n) = probes[i]
                let tangent = simd_cross(n, abs(n.y) > 0.9 ? V3(1, 0, 0) : V3(0, 1, 0))
                for d in [n, simd_normalize(n * 0.18 + tangent), simd_normalize(n * 0.18 - tangent)] where simd_dot(d, n) > 0 {
                    rays += 1
                    var near = limit
                    for face in faces { near = face.hit(p + n * 0.012, d, near) }
                    if near < limit {
                        counts[model] += 1
                        if near <= 0.06 { close += 1 }
                        if !skipped(37, near) || skipped(38, near) { blocked += 1 }
                    }
                }
            }
        }
        check(
            rays > 0 && blocked == 0 && skipped(37, limit) && !skipped(38, 0.02) && !skipped(37, limit + 0.002),
            "\(title) \(rays) lit rays, rest/proxy/moved \(counts) within 6 cm \(close), blocked \(blocked), skip \(tag >> 16) mm")
    }

    // Shoot through the opening, halfway between the two sides of the cut. The black return must span the opening.
    func backing(_ mesh: Mesh, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        let nose = Panels.nose(space.kind), hits = [self]
        var faces = [DentFace]()
        let list = mesh.idx[M.flat.rawValue]
        func point(_ i: UInt32) -> V3 {
            let v = mesh.v[Int(i)], p = V3(v.px, v.py, v.pz)
            return p + space.offset(p, hits, 0, Int((v.dirt * 255).rounded()))
        }
        for i in stride(from: 0, to: list.count, by: 3) {
            let a = mesh.v[Int(list[i])]
            guard abs(a.pz - nose.y) < 0.032 && a.py > nose.z + (space.kind == .van ? 0.195 : 0.064) && abs(a.px) < 0.27 else { continue }
            faces.append(DentFace(point(list[i]), point(list[i + 1]), point(list[i + 2])))
        }
        var closed = 0
        for j in -8...8 {
            let x = Float(j) * 0.026 + 0.001
            var a: Float = 10, b: Float = -10
            for face in faces {
                let p = face.a, q = p + face.u, r = p + face.v
                for (u, v) in [(p, q), (q, r), (r, p)] where (u.x < x) != (v.x < x) {
                    let y = mix(u.y, v.y, (x - u.x) / (v.x - u.x))
                    a = min(a, y)
                    b = max(b, y)
                }
            }
            if b - a < 0.005 { continue }
            let eye = V3(x, mix(a, b, 0.54), nose.y + 0.22), d = V3(0, 0, -1)
            if faces.contains(where: { $0.hit(eye, d, 0.50) < 0.50 }) { closed += 1 }
        }
        check(closed == 17, "\(title) inner return behind lid \(closed)/17 rays on \(faces.count) dark triangles")
    }

    func plateSight(_ mesh: Mesh, _ space: Clearance, _ title: String, _ check: (Bool, String) -> Void) {
        let hits = [self], front = dent.at.z > 0
        let sign: Float = front ? 1 : -1
        let centre = V3(front ? 0 : space.mounts.z, front ? space.plates.x : space.plates.y, front ? space.mounts.x : space.mounts.y)
        var face = [DentFace](), body = [DentFace]()
        func point(_ i: UInt32) -> V3 {
            let v = mesh.v[Int(i)], p = V3(v.px, v.py, v.pz)
            return p + space.offset(p, hits, 0, Int((v.dirt * 255).rounded()))
        }
        for mat in [M.plate, .paint, .flat, .trim, .chrome, .lens] {
            let list = mesh.idx[mat.rawValue]
            for i in stride(from: 0, to: list.count, by: 3) {
                let a = mesh.v[Int(list[i])]
                guard abs(a.pz - centre.z) < 0.36 && abs(a.py - centre.y) < 0.22 && abs(a.px - centre.x) < 0.52 else { continue }
                let t = DentFace(point(list[i]), point(list[i + 1]), point(list[i + 2]))
                if mat == .plate { face.append(t) } else { body.append(t) }
            }
        }
        var blocked = 0, worst: Float = 0
        for j in -18...18 {
            for i in -4...4 {
                let p = centre + V3(Float(j) * 0.0105, Float(i) * 0.010, 0)
                let eye = p + V3(0, 0, 0.48 * sign), d = V3(0, 0, -sign)
                var z: Float = 1
                for t in face { z = t.hit(eye, d, z) }
                if z == 1 || body.contains(where: { $0.hit(eye, d, z) < z }) { blocked += 1 }
                worst = max(worst, wear(p, space, .plate, ridge(p, false)).y)
            }
        }
        check(blocked == 0 && worst == 0, "\(title) plate letters \(333-blocked)/333 clear, maximum mask \(worst)")
    }

    func chips(_ title: String, _ check: (Bool, String) -> Void) {
        var share: Float = 0, longest: Float = 0, shortest: Float = 1, width: Float = 0, radius: Float = 0
        var count = 0, stray = 0
        for f in folds {
            let length = 1 / len(V2(f.x, f.y)), step = length / 4096
            var run: Float = 0, total: Float = 0
            for i in 0...4096 {
                let t = Float(i) / 4096, w = chip(t, f, dent.depth, .paint)
                if w > 0 {
                    for m in [M.trim, .glass, .head, .tail, .chrome, .flat, .lens, .plate] where chip(t, f, dent.depth, m) != 0 {
                        stray += 1
                    }
                    if w < 0.0005 { stray += 1 }
                    radius = max(radius, f.z * f.z / (6 * dent.depth * abs(f.w)))
                    width = max(w, width)
                    run += step
                    total += step
                } else if run > 0 {
                    count += 1
                    shortest = min(shortest, run)
                    longest = max(longest, run)
                    run = 0
                }
            }
            share = max(share, total / length)
        }
        let span = count == 0 ? 0 : shortest * 100
        check(
            share <= 0.30 && stray == 0 && shortest >= 0.01 && longest <= 0.08 && width <= 0.003 && radius < 0.015,
            "\(title) \(count) chips \(span)...\(longest*100) cm w \(width*1000) mm R \(radius*1000) mm share \(100*share)% stray \(stray)"
        )
    }
}

extension SelfTest {
    /// drive dents. One wall outside the city, with the same 120 Hz steps and pairs as in play.
    static func dents() {
        begin()
        g.missions.clean()
        g.missions.cooldown = 9999
        GameRig.ground(g)
        empty()
        furnish(nil)
        let wall = GameRig.site
        g.city.solids.add([wall - V2(24, 0), wall + V2(24, 0)], 0)
        g.player.pos = wall
        g.camPos = v3(wall, 2)
        let names = ["front", "angle", "side", "pair", "rear"]
        var bytes = Damage.capacity * 16 * 3 + DentCache.bytes + 163840 + Fragments.limit * MemoryLayout<Particle>.stride
        bytes += DentCache.scratch + 3 * 32
        var pictures = 0
        for k in Kind.allCases {
            var samples: [Dent] = [], photos: [(Int, Dent)] = [], strikes: [(String, Dent)] = []
            for mode in names.indices {
                for speed in [15, 35, 60] {
                    let title = "\(k) \(names[mode]) \(speed)"
                    let angle: Float = [Float(0), 0.46, Float.pi / 2, 0, Float.pi][mode], dir = headingVec(angle)
                    let u = Float(speed) / 3.6, paired = mode == 3
                    let outline = Chassis.Outline.of(k)
                    let reach = outline.p.map { $0.x * dir.x + $0.y * dir.y }.max()!
                    let place = wall - V2(0, paired ? 80 : 0)
                    let back = paired ? -Chassis.Outline.of(.sedan).p.map(\.y).min()! : 0
                    let start = place - V2(0, reach + back + 0.036)
                    empty()
                    g.player.pos = start
                    g.camPos = v3(start, 2)
                    let v = set(k, start, angle, u)
                    v.vel = mode == 2 ? V2(u * 0.35, u) : mode == 4 ? V2(0, u) : v.fwd * u
                    let other = paired ? g.spawnCar(.sedan, 3, place, 0, parked: true) : nil
                    for _ in 0..<12 {
                        g.traffic(Chassis.h, mirrors: false)
                        if v.shell.damage != nil { break }
                    }
                    guard let damage = v.shell.damage, let d = damage.dents.first, let h = v.c.near.blow else {
                        check(false, "\(title) 0 contacts recorded")
                        continue
                    }
                    let projection = d.at.z * dir.y - d.at.x * dir.x
                    let side = mode == 2 ? d.at.x < 0 : mode == 4 ? d.at.z < 0 : d.at.z > 0
                    let facing = simd_dot(d.inward, V3(dir.x, 0, -dir.y))
                    let error = abs(projection - reach)
                    let expected = u * (mode == 1 ? cos(angle) : 1)
                    let depth = simd_dot(damage.space.offset(d.at, [DentSurface(d)]), d.inward)
                    let limit = k == .scooter ? 0 : min(damage.space.room(d.at), 0.00091 * h.speed * h.speed)
                    check(
                        error < 0.16 && side && facing > 0.85 && (mode != 1 || d.at.x < 0),
                        "\(title) contact \(d.at) support error \(error) m normal dot \(facing)")
                    check(
                        abs(h.speed - expected) < 0.9 && abs(depth - limit) < 0.005 + 0.12 * limit && (mode != 1 || abs(d.slide) > 0.5),
                        "\(title) closing \(h.speed) slide \(d.slide) m/s crush \(depth * 100) / \(limit * 100) cm")
                    if let other {
                        let q = other.shell.damage?.dents.first
                        check(
                            q != nil && q!.at.z < 0 && q!.inward.z > 0.8 && abs(q!.depth - d.depth) < 0.0001
                                && q!.transfer == v.shell.tint && d.transfer == other.shell.tint,
                            "\(title) other rear z \(q?.at.z ?? 0) m depth \(q?.depth ?? 0) paint \(d.transfer)")
                    }
                    strikes.append((title, d))
                    if mode == 1 && speed < 60 { photos.append((speed, d)) }
                    if speed == 60 && !paired { samples.append(d) }
                }
            }
            dentSparse(g.models.clearances[k]!, samples)
            let size = dentMesh(k, samples, strikes)
            bytes += size
            dentReplay(k, wall)
            if !blind && !out.isEmpty && out != "-" { pictures += dentPhotos(k, samples, photos) }
        }
        dentShaders()
        dentLife(wall)
        bytes += 256 * (16 * MemoryLayout<Dent>.stride + 256)
        check(bytes <= 6_000_000, "damage storage estimate \(bytes) bytes with 256 damaged cars and all close meshes")
        if !blind && !out.isEmpty && out != "-" {
            check(pictures == 8 * Kind.allCases.count + 14, "\(pictures) day and night pictures")
        }
        dentTiming()
    }

    // A missing record uses the clean vertex in every pass. Check the actual packed street mesh.
    private static func dentSparse(_ space: Clearance, _ samples: [Dent]) {
        let mesh = g.models.bodies[space.kind.rawValue * 2]!.lods[1]
        let vertices = mesh.corners
        var stored = 0, skipped = 0, errors = 0
        for hit in samples {
            let strikes = [DentSurface(hit)], blocks = DentCache.blocks(vertices, space, [hit])
            var next = blocks.count
            for (i, v) in vertices.enumerated() {
                let block = blocks[i / 32], bit = UInt32(1) << (i & 31)
                if block.x & bit != 0 {
                    if Int(block.y) + (block.x & (bit - 1)).nonzeroBitCount != next { errors += 1 }
                    next += 1
                    stored += 1
                    continue
                }
                let tag = 255 - Int(v.c >> 24), p = V3(v.px, v.py, v.pz)
                if space.offset(p, strikes, 0, tag) != .zero || v.aux & 255 == M.glass.rawValue { errors += 1 }
                skipped += 1
            }
        }
        check(
            errors == 0 && stored + skipped == vertices.count * samples.count,
            "\(space.kind) street cache \(stored) records, \(skipped) clean vertices, \(errors) indexing or displacement errors")
    }

    private static func dentReplay(_ kind: Kind, _ wall: V2) {
        let saved = g.rng
        func drive(_ on: Bool) -> ([UInt32], UInt64, Int) {
            empty()
            g.rng = saved
            g.showDamage = on
            let v = set(kind, wall - V2(0, Spec.all[kind]!.L * 0.5 + 1), 0, 11)
            g.player.pos = v.pos
            g.camPos = v3(v.pos, 1)
            var trace = [UInt32]()
            for i in 0..<240 {
                v.turn = i < 26 ? 0.13 : -0.27
                v.throttle = i < 40 ? 0.55 : -0.64
                g.traffic(Chassis.h, mirrors: false)
                for x in [v.pos.x, v.pos.y, v.y, v.heading, v.vel.x, v.vel.y, v.yaw, v.c.pitch, v.c.roll] { trace.append(x.bitPattern) }
            }
            return (trace, g.rng.s, v.shell.damage?.dents.count ?? 0)
        }
        let a = drive(false), b = drive(true)
        let differences = zip(a.0, b.0).filter { $0 != $1 }.count
        check(
            a.2 == 0 && b.2 > 0 && differences == 0 && a.1 == b.1,
            "\(kind) \(differences) different words of \(a.0.count), random state equal \(a.1 == b.1), \(b.2) dents")
    }

    private static func dentMesh(_ k: Kind, _ samples: [Dent], _ strikes: [(String, Dent)]) -> Int {
        let m = CarModels.shape(k, 0, false), initial = m.faces
        let space = g.models.clearances[k]!
        func edges() -> V4 {
            var longest = V4.zero
            for mat in [M.paint, .plate] {
                let a = m.idx[mat.rawValue]
                for i in stride(from: 0, to: a.count, by: 3) {
                    for j in 0..<3 {
                        let x = m.v[Int(a[i + j])], y = m.v[Int(a[i + (j + 1) % 3])]
                        if x.py > 1.3 { continue }
                        let z = x.pz, end = abs(z) > Spec.all[k]!.L * 0.5 - 0.35
                        let wing = abs(z - space.tyre.z) < 0.4 || abs(z - space.tyre.w) < 0.4
                        let band = end ? 0 : z > 0 && x.ny > 0.55 ? 3 : wing ? 1 : 2
                        longest[band] = max(longest[band], simd_length(V3(x.px - y.px, x.py - y.py, x.pz - y.pz)))
                    }
                }
            }
            return longest
        }
        let before = edges()
        if k != .scooter { Panels.refine(m, k) }
        Panels.stamp(m, k)
        if k != .scooter { DentSurface.covers(m, k, check) }
        let after = edges(), extra = m.faces - initial
        check(
            extra <= initial / 10 && (after - before).max() <= 0.001,
            "\(k) bumper wing door bonnet max edges m \(before) to \(after), +\(extra) / \(initial) triangles")
        var rounding: Float = 0
        var bad = 0, changed = 0, peak: Float = 0, low: Float = 1, rise: Float = 0, drop: Float = 0, ridge: Float = 0
        let surfaces = samples.map(DentSurface.init)
        func inspect(_ m: Mesh, _ role: Int = 0) {
            for x in m.v {
                let p = V3(x.px, x.py, x.pz) + (role == 0 ? .zero : Scooter.axle)
                let n = V3(x.nx, x.ny, x.nz)
                if simd_length_squared(n) < 0.01 { continue }
                for surface in surfaces {
                    let d = surface.dent
                    let tag = Int((x.dirt * 255).rounded())
                    let move = space.offset(p, [surface], role, tag)
                    if move == .zero { continue }
                    changed += 1
                    let normal = simd_normalize(n), turn = space.normal(p, normal, move, [surface], role, tag)
                    let dot = simd_dot(turn, normal)
                    low = min(low, dot)
                    peak = max(peak, simd_length(move))
                    rise = max(rise, move.y)
                    drop = max(drop, -move.y)
                    if !dot.isFinite || abs(simd_length(turn) - 1) > 0.001 { bad += 1 }
                    if k == .scooter {
                        if role == 0 || simd_length(move) > 0.125 { bad += 1 }
                        continue
                    }
                    // Check the rounded displacement actually fetched by vsBaked as well as the direct path.
                    let units = V3(6800, 3400, 6800)
                    let packed = (move * units).rounded(.toNearestOrAwayFromZero) / units
                    rounding = max(rounding, simd_distance(move, packed))
                    let q = p + packed, c = space.core, t = space.tyre
                    let dy = q.y - t.y - clampf(q.y - t.y, -0.11, 0.15)
                    let wheel = min(len(V2(dy, q.z - t.z)), len(V2(dy, q.z - t.w)))
                    let lifting = (tag == 1 || tag == 8) && move.y > 0
                    let cabin = abs(q.x) < c.x && q.z > c.y && q.z < (lifting ? space.mounts.w : c.z)
                    if cabin || (abs(q.x) > t.x && wheel < c.w) || (!lifting && simd_length(move) > space.room(p) + 0.00001) { bad += 1 }
                    ridge = max(ridge, -simd_dot(move, d.inward))
                }
            }
        }
        inspect(m)
        if k == .scooter {
            inspect(Scooter.fork(0, 1), 2)
            inspect(Scooter.fork(0, 2), 3)
        }
        let tilt = acos(clampf(low, -1, 1)) * 180 / .pi
        check(
            samples.count == 4 && changed > 0 && bad == 0 && peak <= 0.301 && tilt < 56,
            "\(k) \(changed) vertices moved, \(bad) clearance or normal errors, max \(peak) m, max normal turn \(tilt) degrees")
        check(rounding < 0.00019, "\(k) cached displacement max error \(rounding * 1000) mm")
        check(
            ridge < 0.014 && rise < 0.14 && drop < 0.105 && (rise > 0.005 || k == .bus) && drop > 0.005,
            "\(k) outward ridge \(ridge) m lift \(rise) m drop \(drop) m")
        let trace = CarModels.make(.trace(k))
        for (title, d) in strikes {
            let surface = DentSurface(d)
            surface.chips(title, check)
            if k == .taxi && title.hasSuffix(" side 60") { surface.doors(m, space, title, check) }
            if k != .scooter && title.hasSuffix(" 60") && !title.contains(" pair ") {
                surface.rays(m, trace, space, title, check)
            }
            if k != .scooter && (title.contains(" front ") || title.contains(" angle ") || title.contains(" rear ")) {
                surface.plateSight(m, space, title, check)
            }
            if k != .scooter && k != .bus && (title.contains(" front ") || title.contains(" angle ")) {
                if !title.hasSuffix(" 15") { surface.backing(m, space, title, check) }
                surface.structure(m, Int(title.split(separator: " ").last!)!, space, title, check)
            }
            var rng = RNG(93472)
            var area: Double = 0, exposed: Double = 0, covered: Double = 0
            var plate = SIMD2<Double>.zero, lost = SIMD2<Double>.zero
            var letters = 0, masked = 0
            var peak: Float = 0, outside: Double = 0, leaks: Double = 0, slide: Double = 0, stray: Double = 0
            func measure(_ mesh: Mesh, _ origin: V3) {
                func point(_ index: UInt32) -> V3 {
                    let p = mesh.v[Int(index)]
                    return V3(p.px, p.py, p.pz) + origin
                }
                for mat in [M.paint, .plate, .trim, .flat, .chrome, .lens] {
                    let list = mesh.idx[mat.rawValue]
                    for i in stride(from: 0, to: list.count, by: 3) {
                        let a = point(list[i]), u = point(list[i + 1]) - a, v = point(list[i + 2]) - a
                        let weight = simd_length(simd_cross(u, v)) * 0.5
                        if weight == 0 { continue }
                        let reach = d.radius + max(simd_length(u), simd_length(v)) + 0.02
                        if mat != .plate && simd_distance_squared(a, d.at) > reach * reach {
                            outside += Double(weight)
                            continue
                        }
                        let gate = surface.ridge(a, k == .scooter)
                        // Stratify by triangle area. Give the small plate more samples to catch thin scratches.
                        let n = max(1, Int(ceil(weight * (mat == .plate ? 150000 : 35000))))
                        let w = Double(weight) / Double(n)
                        for _ in 0..<n {
                            let x = rng.f(), y = rng.f()
                            let p = a + (x + y > 1 ? u * (1 - x) + v * (1 - y) : u * x + v * y)
                            let mark = surface.wear(p, space, mat, gate, mesh.v[Int(list[i])].dirt == Panels.lid)
                            if mat == .plate {
                                let end = p.z > 0 ? 0 : 1
                                plate[end] += w
                                if abs(p.y - space.plates[end]) <= 0.047 {
                                    letters += 1
                                    if mark.y != 0 { masked += 1 }
                                }
                                if mark.y > 0 { lost[end] += w }
                                peak = max(peak, mark.y)
                            }
                            if simd_distance_squared(p, d.at) >= d.radius * d.radius {
                                outside += w
                                if mark != .zero { leaks += w }
                            } else if mat == .paint {
                                area += w
                                if mark.x > 0 { exposed += w }
                                if mark.y > 0 { covered += w }
                            }
                            if mark.z > 0 {
                                slide += w
                                let uv = surface.plane(p - d.at)
                                if abs(d.slide) <= 0.35 || abs(p.y - d.at.y) > 0.10 || uv.x * d.slide > 0
                                    || abs(uv.x) > abs(d.slide) * 0.11
                                {
                                    stray += w
                                }
                            }
                            if k == .scooter && (mark.x > 0 || (abs(p.y - d.at.y) > 0.10 && mark.y > 0)) { stray += w }
                        }
                    }
                }
            }
            measure(m, .zero)
            if k == .scooter {
                measure(Scooter.fork(0, 1), Scooter.axle)
                measure(Scooter.fork(0, 2), Scooter.axle)
            }
            let limit = abs(d.slide) > 0.35 ? 0.08 : 0.04
            let bare = exposed / max(area, 1e-10), wear = covered / max(area, 1e-10)
            check(bare <= limit && wear < 0.10, "\(title) paint \(area) m² primer or steel \(100 * bare)% all marks \(100 * wear)%")
            // The largest side hit can enclose the whole scooter. Probe just beyond the radius even then.
            var escapes = 0
            for _ in 0..<1024 {
                let axis = simd_normalize(V3(rng.r(-1, 1), rng.r(-1, 1), rng.r(-1, 1)))
                let p = d.at + axis * (d.radius + 0.0001)
                if surface.wear(p, space, .paint, 6) != .zero { escapes += 1 }
            }
            check(
                escapes == 0 && leaks == 0 && stray == 0,
                "\(title) outside \(leaks)/\(outside) m² + \(escapes)/1024 probes slide \(slide) m² off band or backwards \(stray) m²")
            check(letters > 0 && masked == 0, "\(title) plate ink band masked \(masked)/\(letters)")
            let centred = k != .scooter && abs(d.at.x) < 0.015 && d.inward.z < -0.99 && d.depth > 0.20
            let worst = max(lost.x / max(plate.x, 1e-10), lost.y / max(plate.y, 1e-10))
            check(
                plate.max() > 0 && (!centred || lost.x > 0) && worst <= 0.25 && peak <= 0.25,
                "\(title) worst plate masked \(100 * worst)% peak opacity \(peak)")
            if k != .scooter {
                let (peak, wavelength) = surface.repetition()
                check(
                    (2...5).contains(surface.folds.count) && peak <= 0.35,
                    "\(title) \(surface.folds.count) folds, peak autocorrelation \(peak) at \(wavelength) m over 1.5 m")
            }
        }
        if samples.count == 4 && k != .scooter {
            let hit = samples[2], surface = DentSurface(hit)
            var depth: Float = 0, sill: Float = 0, belt: Float = 0, lo: Float = 1, hi: Float = -1
            for i in m.idx[M.paint.rawValue] {
                let v = m.v[Int(i)], p = V3(v.px, v.py, v.pz)
                if v.nx > -0.65 || simd_distance_squared(p, hit.at) > hit.radius * hit.radius { continue }
                let move = space.offset(p, [surface])
                if p.y < 0.45 { sill = max(sill, move.y) }
                if p.y > space.height + 0.23 { belt = max(belt, -move.y) }
                if abs(p.y - space.height) < 0.13 {
                    depth = max(depth, move.x)
                    let n = simd_normalize(V3(v.nx, v.ny, v.nz))
                    let bend = space.normal(p, n, move, [surface]).z - n.z
                    lo = min(lo, bend)
                    hi = max(hi, bend)
                }
            }
            let doors = k == .taxi || k == .sedan || k == .police || k == .hatch || k == .sport
            check(
                depth > 0 && (!doors || (depth > 0.065 && sill > 0.002 && belt > 0.002 && lo < -0.06 && hi > 0.06)),
                "\(k) side hollow \(depth) m sill up \(sill) m belt down \(belt) m normal z change \(lo)...\(hi)")
        }
        return extra * (MemoryLayout<PV>.stride + 12)
    }

    private static func dentLife(_ p: V2) {
        empty()
        let p = p - V2(0, 30)
        let v = g.spawnCar(.sedan, 3, p, 0), d = Damage(v)
        v.fitDamage(d)
        func tap(_ x: Float, _ z: Float, _ kmh: Float, side: Bool = false) {
            let h = Blow(V2(x, z), side ? V2(1, 0) : V2(0, -1), kmh / 3.6, 4, .zero, V2(0, 1))
            d.press(h, V3(0.3, 0.2, 0.1))
        }
        tap(0, v.hl, 7)
        check(d.dents.isEmpty, "7 km/h makes \(d.dents.count) dents")
        let values = [Float(15), 35, 60].map { Dent.crush($0 / 3.6) * 100 }
        check(
            (1...2).contains(values[0]) && (6...10).contains(values[1]) && (20...30).contains(values[2]),
            "15 35 60 km/h wall depth cm \(values)")
        tap(0, v.hl, 15)
        tap(0.02, v.hl, 15)
        check(d.dents.count == 1 && d.dents[0].depth > 0.03, "merged \(d.dents.count) dents at \(d.dents.first?.depth ?? 0) m")
        for i in 0..<8 { tap(-v.hw, Float(i) * 0.49 - 1.8, 35, side: true) }
        check(d.dents.count == 8 && d.dents.allSatisfy { $0.depth > 0.06 }, "\(d.dents.count) dents after replacing weakest")
        let a = d.space.front
        tap(-a.x, a.z, 60)
        let light = GLight.pair(.zero, 42, V3(repeating: 1), V3(0, 0, 1), apart: 0.6, back: false)
        let live = v.surviving(light, back: false)
        check(
            d.lamps & 3 == 1 && (live?.pos.x ?? 0) > 0 && d.steam > 0,
            "broken mask \(d.lamps), surviving lamp x \(live?.pos.x ?? 0), steam \(d.steam) s")
        var buffer = [V4](repeating: .zero, count: 1 + Damage.header + 16 * Damage.rowsPerDent)
        buffer.withUnsafeMutableBufferPointer { rows in
            var next = 1
            let i = d.write(v.shell, 1, rows.baseAddress!, &next)
            let first = rows[1]
            next = 1
            let j = d.write(v.shell, 2, rows.baseAddress!, &next)
            let still = rows[1]
            tap(-a.x, a.z, 15)
            next = 1
            _ = d.write(v.shell, 3, rows.baseAddress!, &next)
            check(
                i == j && i == 8 && first.y == 0 && still.y == -1 && rows[1].y == 8,
                "motion history counts first \(first.y) unchanged \(still.y) changed \(rows[1].y), \(next-1) rows")
        }
        let proxy = d.traceTransform(matrix_identity_float4x4)
        let face = proxy * V4(a, 1)
        check(face.z < a.z - 0.20, "ray proxy behind broken lamp by \(a.z - face.z) m")
        let saved = SavedCar(v)
        let raw = try? JSONEncoder().encode(saved)
        empty()
        g.player.pos = p + V2(5, 0)
        if let raw, let car = try? JSONDecoder().decode(SavedCar.self, from: raw) { car.restore(g) }
        check(
            g.lastDriven?.shell.damage?.dents == d.dents && g.lastDriven?.shell.damage?.lamps == d.lamps,
            "saved and parked \(g.lastDriven?.shell.damage?.dents.count ?? 0) dents in \(raw?.count ?? 0) bytes")
        let fresh = g.spawnCar(.sedan, 3, p + V2(8, 0), 0, parked: true)
        check(fresh.shell.damage == nil, "replacement has \(fresh.shell.damage?.dents.count ?? 0) dents")
        let old = Game.Save(money: 1, mission: 0, x: 0, y: 0, hour: 10, ammo: 1, pistol: true, snails: [], kills: 0, stolen: 0, km: 0)
        let oldData = try? JSONEncoder().encode(old)
        let read = oldData.flatMap { try? JSONDecoder().decode(Game.Save.self, from: $0) }
        check(read != nil && read?.car == nil, "old save without car \(oldData?.count ?? 0) bytes")
        g.camPos = v3(p, 2)
        let h = Blow(p, V2(0, -1), 18, 3, p, V2(0, 1))
        for _ in 0..<10 { g.fragments.scatter(g.scene, v3(p, 0.7), d, h, v.shell.tint, glass: true) }
        let peak = g.scene.splinters.count
        for _ in 0..<180 { g.fragments.step(g, 1 / 60) }
        let resting = g.scene.splinters.filter { $0.drag < 0 }.count
        for _ in 0..<1200 { g.fragments.step(g, 1 / 60) }
        check(
            peak == 60 && resting > 0 && g.scene.splinters.isEmpty,
            "\(peak) fragments, \(resting) resting at 3 s, \(g.scene.splinters.count) left at 23 s")
    }

    private static func dentPhotos(_ k: Kind, _ samples: [Dent], _ photos: [(Int, Dent)]) -> Int {
        guard samples.count == 4 else { return 0 }
        empty()
        noHud = true
        g.fixedRain = 0
        g.scene.splinters = []
        g.player.fig.node.isHidden = true
        let spot = g.roadSpot(V2(-95, 118)), v = g.spawnCar(k, 4, spot.0, spot.1)
        g.player.vehicle = v
        g.player.pos = v.pos
        g.models.settle([v], v3(v.pos, v.y))
        let size = max(0.7, v.spec.H / 1.55), h = v.spec.H
        var count = 0
        for (name, i) in [("front", 0), ("front_corner", 1), ("side", 2), ("rear_three_quarter", 3)] {
            let d = Damage(v)
            d.dents = [samples[i]]
            d.lamps = d.space.broken(samples[i])
            v.fitDamage(d)
            let side = name == "side", front = name.hasPrefix("front")
            let ahead = side ? 0 : (v.hl + 2.05 * size) * (front ? 1 : -1)
            let across: Float = i == 0 ? 0 : side ? v.hw + 2.38 * v.hl : v.hw + (front ? 0.66 : 2) * size
            let p = v.pos + v.fwd * ahead + perp(v.fwd) * across
            g.scene.cam.pos = v3(p, v.y + (side ? 1.04 : 1.35) * size)
            g.scene.cam.look = v3(v.pos + v.fwd * (side ? 0 : ahead * 0.27), v.y + h * 0.43)
            g.camPos = g.scene.cam.pos
            g.scene.cam.fieldOfView = 44
            for night in [false, true] {
                g.sky.hour = night ? 23 : 14
                g.sky.stale = true
                g.scene.cut = true
                let file = "dent_\(k)_\(name)_60_\(night ? "night" : "day")"
                shot(file, 28)
                if FileManager.default.fileExists(atPath: out + "/" + file + ".jpg") { count += 1 }
            }
            if i == 0 && (k == .hatch || k == .sedan) {
                g.sky.hour = 14
                g.sky.stale = true
                for seed: UInt32 in [0, 1, 2] {
                    d.dents[0].lipSeed = seed
                    v.fitDamage(d)
                    g.scene.cut = true
                    let file = "dent_\(k)_front_60_day_seed_\(seed)"
                    shot(file, 28)
                    if FileManager.default.fileExists(atPath: out + "/" + file + ".jpg") { count += 1 }
                }
            }
        }
        if k == .hatch || k == .sedan {
            g.sky.hour = 14
            g.sky.stale = true
            for (speed, hit) in photos + (k == .hatch ? [(60, samples[1])] : []) {
                let d = Damage(v)
                d.dents = [hit]
                d.lamps = d.space.broken(hit)
                v.fitDamage(d)
                let close = speed == 60
                let corner = v.pos + v.fwd * hit.at.z - perp(v.fwd) * hit.at.x
                let target = v3(corner, v.y + hit.at.y)
                let eye = v3(v.fwd * 0.84 + perp(v.fwd) * 0.6, 0.46)
                g.scene.cam.pos = target + simd_normalize(eye) * (close ? 1.2 : 2.75)
                g.scene.cam.look = close ? target : target - v3(perp(v.fwd) * 0.42, -0.05)
                g.camPos = g.scene.cam.pos
                g.scene.cut = true
                let file = "dent_\(k)_front_corner_\(speed)_day" + (close ? "_close_1_2m" : "")
                shot(file, 28)
                if FileManager.default.fileExists(atPath: out + "/" + file + ".jpg") { count += 1 }
            }
        }
        if k == .hatch || k == .sedan || k == .taxi {
            let taxi = k == .taxi, d = Damage(v)
            d.dents = [samples[taxi ? 2 : 1]]
            d.lamps = d.space.broken(d.dents[0])
            v.fitDamage(d)
            g.sky.hour = 14
            g.sky.stale = true
            g.scene.cut = true
            if taxi {
                let target = v3(v.pos + perp(v.fwd) * v.hw, v.y + 0.71)
                g.scene.cam.look = target
                g.scene.cam.pos = target + v3(perp(v.fwd) * 3, 0)
                g.scene.cam.fieldOfView = 48
            } else {
                let seat = CarDriver.seats[k]!
                let eye = v.pos + v.fwd * (seat.z + 0.052) - perp(v.fwd) * seat.x
                g.scene.cam.pos = v3(eye, v.y + seat.y + 0.70)
                g.scene.cam.look = v3(v.pos + v.fwd * (v.hl + 0.5) + perp(v.fwd) * 0.13, v.y + 0.97)
                g.scene.cam.fieldOfView = 60
            }
            g.camPos = g.scene.cam.pos
            let file = taxi ? "dent_taxi_side_60_day_3m" : "dent_\(k)_front_corner_60_day_driver"
            shot(file, 28)
            if FileManager.default.fileExists(atPath: out + "/" + file + ".jpg") { count += 1 }
        }
        return count
    }

    // Count work before rejection in the shaders built by build.sh.
    private static func dentShaders() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) -> String {
            let path = root.appendingPathComponent("Shaders/\(name).metal")
            return (try? String(contentsOf: path, encoding: .utf8)) ?? ""
        }
        let geometry = source("30_geometry"), filters = source("41_filters"), forward = source("50_forward")
        func section(_ text: String, _ start: String, _ stop: String) -> String {
            guard let a = text.range(of: start), let b = text[a.upperBound...].range(of: stop) else { return "" }
            return String(text[a.upperBound..<b.lowerBound])
        }
        let slot = section(geometry, "if (slot || clip || bars)", "return;")
        func input(_ name: String) -> Float {
            Float(section(slot, "s.\(name) = ", ";")) ?? -1
        }
        let colour = input("alb"), ao = input("ao"), rough = input("rough"), mode = input("type")
        check(
            (0...0.02).contains(colour) && (0...0.15).contains(ao) && rough >= 0.9 && mode == 14 && slot.contains("s.coat = s.metal"),
            "inner return colour \(colour) occlusion \(ao) roughness \(rough) indoor lighting \(mode)")
        let owner = section(filters, "uint panelOwner(", "uint2 q =")
        let start = section(filters, "float panelStart(", "Isect it")
        let ray = section(filters, "float4 panelRay(", "static inline void bounceAt")
        let before = section(ray, "float skip = 0;", "if (owner)")
        let glass = section(forward, "kernel void panePanel(", "panelRay(")
        func count(_ text: String, _ key: String) -> Int { text.components(separatedBy: key).count - 1 }
        let gates = owner + start + before + glass
        let branches = count(gates, "if (") + count(gates, " ? ")
        let reads = count(gates, ".read("), loops = count(gates + ray, "while (") + count(gates + ray, "for (")
        let traces = count(ray, "traceRadiance(")
        let flags = geometry.contains("rows && (mask & 64)") && forward.contains("if (mask & 64)") && glass.contains("a.w & 2")
        check(
            flags && owner.contains("return 0") && start.contains("if (!owner) return") && ray.contains("if (owner)")
                && branches <= 5 && reads <= 1 && loops == 0 && traces == 1,
            "clean ray guards \(branches) branches \(reads) texture reads \(loops) loops \(traces) radiance calls")
    }

    private static func dentTiming() {
        empty()
        let centre = g.roadSpot(V2(-95, 118)).0
        let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: big, height: tall, mipmapped: false)
        texture.usage = [.renderTarget, .shaderRead]
        texture.storageMode = .private
        let target = r.dev.makeTexture(descriptor: texture)!
        r.resize(big, tall, sharp)
        g.sky.hour = 14
        g.sky.stale = true
        g.player.pos = centre
        g.scene.cam.pos = v3(centre + V2(0, 13), 6)
        g.scene.cam.look = v3(centre, 0.6)
        g.camPos = g.scene.cam.pos
        g.scene.cam.fieldOfView = 48
        var marks = [Damage]()
        for i in 0..<10 {
            let p = centre + V2(Float(i % 5 - 2) * 2.4, i < 5 ? -2.6 : 2.6)
            let v = g.spawnCar(.hatch, 4, p, 0), d = Damage(v)
            d.press(Blow(p + V2(-0.4, v.hl), V2(0, -1), 16, 2, p, v.fwd), V3(repeating: 0.4))
            marks.append(d)
        }
        g.atmosphere(0)
        g.models.settle(g.vehicles, g.camPos)
        // Count a whole shadow cycle on the second pair, after every cascade has had a chance to fill.
        let counts = (0..<2).map { _ in (0..<4).map { _ in Renderer.CarCount(marks[7].car!.node, g.vehicles) } }
        func sample(_ count: [Renderer.CarCount]? = nil) -> [Double] {
            var pair = [Double]()
            for i in 0..<8 {
                autoreleasepool {
                    r.carCount = (2...5).contains(i) ? count?[i - 2] : nil
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: target, wait: true)
                    if i >= 6 { pair.append(r.gpuMS) }
                }
            }
            return pair
        }
        var times = [[Double]](repeating: [], count: 2)
        for blockIndex in 0..<96 {
            let block = blockIndex & 1
            for d in marks { d.car?.fitDamage(block == 1 ? d : nil) }
            times[block] += sample((2...3).contains(blockIndex) ? counts[block] : nil)
        }
        func bestQuarter(_ a: [Double]) -> Double {
            let best = a.sorted().prefix(a.count / 4)
            return best.reduce(0, +) / Double(best.count)
        }
        let a = bestQuarter(times[0]), b = bestQuarter(times[1])
        for (i, frames) in counts.enumerated() {
            let c = frames[3]
            let direct = frames.reduce(0) { $0 + $1.direct }
            let fills = frames.reduce(0) { $0 + $1.fills }
            let filtered = frames.filter(\.filtered).count
            let label = i == 0 ? "clean" : "dented"
            check(
                c.triangles > 0 && c.draws > 0 && c.vertices > 0 && direct == 0 && fills == 0 && filtered == 0,
                "\(label) hatch \(i == 0 ? a : b) ms for ten, centre car \(c.vertices) body vertices, "
                    + "\(c.triangles) triangles in \(c.draws) draws, \(c.shadowTriangles) shadow triangles in \(c.shadows) shadow draws, "
                    + "four frames across ten cars, \(direct) direct draws, \(fills) cache fills, \(filtered) with separate ray filters")
        }
        let pairs = zip(counts[0], counts[1])
        let same = pairs.filter { $0.versions.count == 10 && $0.versions == $1.versions }.count
        let draws = pairs.filter { $0.surfaces == $1.surfaces && $0.casters == $1.casters }.count
        check(
            same == 4 && draws == 4,
            "10 bodies, identical surface and three shadow versions on \(same)/4 frames, equal draw counts on \(draws)/4")
        // The budget for ten dented cars is 0.25 ms above the clean run.
        check(
            times.allSatisfy { $0.count == 96 && $0.allSatisfy { $0 > 0 } } && b - a <= 0.25,
            "10 cars 48 pairs best quarter clean \(a) ms dented \(b) ms delta \(b-a) ms")
        // Keep the benchmark independent of the diagnosis. The last block leaves all ten cars dented.
        defer { r.dentProbe = .full }
        let paths: [Renderer.DentProbe] = [.full, .filteredRays, .direct]
        var probes = [[Double]](repeating: [], count: paths.count)
        for round in 0..<12 {
            for i in paths.indices {
                let j = (i + round) % paths.count
                r.dentProbe = paths[j]
                probes[j] += sample()
            }
        }
        let ms = probes.map(bestQuarter)
        check(
            probes.allSatisfy { $0.count == 24 && $0.allSatisfy { $0 > 0 } },
            "10 dented cars 12 rounds full \(ms[0]) ms, ray filters add \(ms[1]-ms[0]) ms, vertex cache saves \(ms[2]-ms[0]) ms")
        if !blind && !out.isEmpty && out != "-" {
            var files = 0
            for (path, name) in [(Renderer.DentProbe.full, "street"), (.filteredRays, "filtered")] {
                r.dentProbe = path
                g.scene.cut = true
                let file = "dent_hatch_ten_day_\(name)"
                shot(file, 28)
                if FileManager.default.fileExists(atPath: out + "/" + file + ".jpg") { files += 1 }
            }
            check(files == 2, "\(files) street distance ray comparison pictures")
        }
    }
}

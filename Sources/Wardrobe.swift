import simd
import Foundation

/// One thing to wear. `len` and `open` are 0...1; `col2` lines, trims or prints.
struct Wear {
    enum Kind {
        case coat, puffer, jacket, knit, hood, skirt, scarf, beret, cap, beanie, police, helmet, glasses, shades, phones, pack, tote, cross,
            trainers, apron
    }
    // soil: what an apron has got on it, 0 nothing, 1 flour, 2 sauce and grease, 3 meat, 4 earth, 5 coffee
    var kind = Kind.coat, col = V3(0.05, 0.055, 0.07), weave = 0, len: Float = 0.5, open: Float = 0, col2 = V3(0.5, 0.5, 0.5), soil = 0
    var hat: Bool { [.beret, .cap, .beanie, .police, .helmet].contains(kind) }
    var over: Bool { [.coat, .puffer, .jacket, .knit].contains(kind) }
}

extension Wear {
    /// cloth is never as pure as paint: how strong its colour may be depends on the hue. Wine and mustard keep more of it than green or
    /// turquoise
    static func calm(_ w: Wear) -> Wear {
        if [.shades, .glasses, .trainers].contains(w.kind) { return w }
        var q = w
        q.col = quiet(w.col)
        if w.kind != .skirt { q.col2 = quiet(w.col2) }
        return q
    }
    static func quiet(_ c: V3) -> V3 {
        let weight = V3(0.2126, 0.7152, 0.0722), hi = max(c.x, c.y, c.z), lo = min(c.x, c.y, c.z), y = simd_dot(c, weight)
        var o = c
        if hi >= 0.02 {
            let s = (hi - lo) / hi, most: Float = c.x == hi ? (c.y > c.z * 1.4 ? 0.60 : 0.72) : 0.44
            if s > most {
                o = V3(repeating: y) + (c - V3(repeating: y)) * (most / s)
                o *= y / max(simd_dot(o, weight), 1e-4)
                o = simd_max(o, V3(repeating: 0.008))
            }
        }
        // Even black wool and leather throw back two or three hundredths of the light. With less, every fold drowns in shade.
        let light = simd_dot(o, weight), least: Float = 0.022
        return light < 1e-3 ? V3(repeating: least) : o * (sqrt(light * light + least * least) / light)
    }
}

extension Persona {
    /// room that thick sleeves need beside the body
    var wrapped: Float {
        outfit.contains { $0.kind == .puffer } ? 0.13 : (outfit.contains { $0.kind == .coat || $0.kind == .jacket } ? 0.05 : 0)
    }
}

/// Clothes made in code and fitted to one body: tubes wound round what the person is made of, with hems, collars, folds and lining.
enum Wardrobe {
    /// how far the body stands out from its axis, for every height and direction, and the same along each arm
    final class Fit {
        static let bins = 40, arms = 14, dy: Float = 0.02, y0: Float = 0.24
        var r: [[Float]] = [], arm: [[[Float]]] = [[], []], pts: [V3] = [], sk: [(UInt32, UInt32)] = [], side: [UInt8] = [],
            legs: [Bool] = [], k: Cast.Skel, neckY: Float, hipY: Float, bucket: [SIMD3<Int32>: [Int32]] = [:]
        struct Arm {
            var s: V3, e: V3, h: V3, la: Float, lb: Float
            func at(_ t: Float) -> V3 {
                let L = la + lb, d = t * L
                if d <= la { return s + (e - s) * (d / la) }
                return e + (h - e) * ((d - la) / lb)
            }
            func dir(_ t: Float) -> V3 {
                let f = smooth(la / (la + lb) - 0.10, la / (la + lb) + 0.10, t)
                return simd_normalize(simd_normalize(e - s) * (1 - f) + simd_normalize(h - e) * f)
            }
        }
        var limb: [Arm] = []
        private let neckZ: Float
        func zc(_ y: Float) -> Float { mix(0, neckZ, smooth(hipY + 0.15, neckY, y)) }
        init(_ p: [V3], _ b: Cast.Base, _ k: Cast.Skel) {
            self.k = k
            let neck = k.pos[k.at("Neck")]
            neckY = neck.y
            neckZ = neck.z * 0.8
            hipY = k.pos[1].y
            let
                arm0 = Set(
                    k.name.indices.filter {
                        let n = k.name[$0]
                        return n.contains("UpperArm") || n.contains("Forearm") || n.contains("Hand") || n.contains("Finger")
                    }), rows = Int((neckY + 0.10 - Fit.y0) / Fit.dy) + 1, B = Fit.bins
            for s in ["L", "R"] {
                let a = k.pos[k.at("\(s) UpperArm")], e = k.pos[k.at("\(s) Forearm")], h = k.pos[k.at("\(s) Hand")]
                limb.append(Arm(s: a, e: e, h: h, la: simd_distance(a, e), lb: simd_distance(e, h)))
            }
            r = Array(repeating: Array(repeating: 0, count: B), count: rows)
            arm = [
                Array(repeating: Array(repeating: 0, count: 12), count: Fit.arms),
                Array(repeating: Array(repeating: 0, count: 12), count: Fit.arms)
            ]
            let isArm: [Bool] = p.indices.map { i in
                b.role[i] == 0 && b.bones(i).reduce(Float(0)) { $0 + (arm0.contains($1.0) ? $1.1 : 0) } > 0.5
            }
            var below = [Bool](repeating: false, count: p.count)
            for t in 0..<(b.tri.count / 3) where b.triRole[t] == 0 && b.code[t] == 2 {
                for j in 0..<3 { below[Int(b.tri[t * 3 + j])] = true }
            }
            for i in p.indices where b.role[i] == 0 {
                let q = p[i]
                legs.append(below[i])
                pts.append(q)
                sk.append(b.sk[i])
                side.append(isArm[i] ? 2 : 1)
                bucket[SIMD3(Int32(floor(q.x * 12)), Int32(floor(q.y * 12)), Int32(floor(q.z * 12))), default: []].append(
                    Int32(pts.count - 1))
            }
            for t in 0..<(b.tri.count / 3) where b.triRole[t] < 2 {
                let ia = Int(b.tri[t * 3]), ib = Int(b.tri[t * 3 + 1]), ic = Int(b.tri[t * 3 + 2]), A = p[ia], U = p[ib] - A, V = p[ic] - A
                if b.triRole[t] == 1 && A.y > neckY + 0.075 { continue }
                let onArm = isArm[ia] && isArm[ib] && isArm[ic], n = min(9, Int(max(simd_length(U), simd_length(V)) / 0.011) + 1)
                for iu in 0...n {
                    for iv in 0...(n - iu) {
                        let q = A + U * (Float(iu) / Float(n)) + V * (Float(iv) / Float(n))
                        if onArm {
                            let s = q.x > 0 ? 0 : 1, l = limb[s], up = simd_normalize(l.e - l.s), d1 = simd_dot(q - l.s, up),
                                t = d1 <= l.la ? d1 / (l.la + l.lb) : (l.la + simd_dot(q - l.e, simd_normalize(l.h - l.e))) / (l.la + l.lb)
                            if t < -0.03 || t > 1.02 { continue }
                            let c = l.at(max(t, 0)), d = l.dir(max(t, 0)), (x, y) = Fit.frame(d), v = q - c,
                                u = V2(simd_dot(v, x), simd_dot(v, y)), g = Int((atan2(u.x, u.y) / (2 * .pi) + 1) * 12 + 0.5) % 12,
                                k = max(0, min(Fit.arms - 1, Int(t * Float(Fit.arms - 1) + 0.5))), m = simd_length(u)
                            if m < 0.12 { arm[s][k][g] = max(arm[s][k][g], m) }
                        } else {
                            let k = Int((q.y - Fit.y0) / Fit.dy + 0.5)
                            if k < 0 || k >= rows { continue }
                            let z = zc(q.y), m = simd_length(V2(q.x, q.z - z)),
                                g = Int((atan2(q.x, q.z - z) / (2 * .pi) + 1) * Float(B) + 0.5) % B
                            r[k][g] = max(r[k][g], m)
                        }
                    }
                }
            }
            for n in r.indices { Fit.fill(&r[n]) }
            for n in 1..<rows where r[n].max()! == 0 { r[n] = r[n - 1] }
            for s in 0..<2 {
                for n in arm[s].indices { Fit.fill(&arm[s][n]) }
                for n in 1..<Fit.arms where arm[s][n].max()! == 0 { arm[s][n] = arm[s][n - 1] }
            }
            for _ in 0..<2 { r = r.map { Fit.soft($0) } }
        }
        /// the same body with a garment on: things that lie on top of clothes ask this one
        init(_ f: Fit, over g: Garment) {
            r = f.r
            arm = f.arm
            pts = f.pts
            sk = f.sk
            side = f.side
            k = f.k
            neckY = f.neckY
            neckZ = f.neckZ
            hipY = f.hipY
            bucket = f.bucket
            limb = f.limb
            let base = f.collarR
            collarR = base
            var hi = r
            for i in 0..<g.rows {
                for j in 0..<g.cols where !g.gone(i, j) {
                    let a = g.p[g.at(i, j)], b = g.p[g.at(i, j + 1)], c = g.p[g.at(i + 1, j)], d = g.p[g.at(i + 1, j + 1)]
                    for u in [Float(0), 0.33, 0.67] {
                        for v in [Float(0), 0.33, 0.67] {
                            let q = mix3(mix3(a, b, v), mix3(c, d, v), u), n = Int((q.y - Fit.y0) / Fit.dy + 0.5)
                            if n < 0 || n >= r.count { continue }
                            let z = zc(q.y), m = simd_length(V2(q.x, q.z - z)),
                                x = Int((atan2(q.x, q.z - z) / (2 * .pi) + 1) * Float(Fit.bins) + 0.5) % Fit.bins
                            hi[n][x] = max(hi[n][x], m)
                        }
                    }
                }
            }
            r = hi
        }
        lazy var collarR: [Float] = {
            let q: [Float] = (0..<36).map { i in
                let a = Float(i) / 36 * 2 * .pi
                return clampf(min(out(neckY + 0.012, a), out(neckY + 0.028, a), out(neckY + 0.044, a)), 0.050, 0.078)
            }
            return q.indices.map { (q[($0 + 35) % 36] + q[$0] * 2 + q[($0 + 1) % 36]) / 4 }
        }()
        static func frame(_ d: V3) -> (V3, V3) {
            let x = simd_normalize(simd_cross(d, V3(0, 0, 1)))
            return (x, simd_cross(x, d))
        }
        private static func fill(_ a: inout [Float]) {
            let n = a.count
            if a.max()! == 0 { return }
            for i in 0..<n where a[i] == 0 {
                var l = 1, m = 1
                while a[(i - l + n) % n] <= 0 { l += 1 }
                while a[(i + m) % n] <= 0 { m += 1 }
                a[i] = -(a[(i - l + n) % n] * Float(m) + a[(i + m) % n] * Float(l)) / Float(l + m)
            }
            for i in 0..<n { a[i] = abs(a[i]) }
        }
        private static func soft(_ a: [Float]) -> [Float] {
            let n = a.count
            var o = a
            for i in 0..<n {
                let l: Float = a[(i + n - 1) % n], r: Float = a[(i + 1) % n], m: Float = (l + a[i] * 2 + r) / 4
                o[i] = max(a[i] * 0.985, m)
            }
            return o
        }
        /// distance from the axis at a height and an angle, 0 in front, growing to the left of the person
        func out(_ y: Float, _ a: Float) -> Float {
            let f = clampf((y - Fit.y0) / Fit.dy, 0, Float(r.count) - 1.01), n = Int(f), u = f - Float(n),
                g = (a / (2 * .pi) + 2) * Float(Fit.bins), j = Int(floor(g)), v = g - Float(j), B = Fit.bins
            return mix(mix(r[n][j % B], r[n][(j + 1) % B], v), mix(r[n + 1][j % B], r[n + 1][(j + 1) % B], v), u)
        }
        func sleeve(_ s: Int, _ t: Float, _ a: Float) -> Float {
            let f = clampf(t, 0, 1) * (Float(Fit.arms) - 1.01), n = Int(f), u = f - Float(n), g = (a / (2 * .pi) + 2) * 12,
                j = Int(floor(g)), v = g - Float(j)
            return mix(mix(arm[s][n][j % 12], arm[s][n][(j + 1) % 12], v), mix(arm[s][n + 1][j % 12], arm[s][n + 1][(j + 1) % 12], v), u)
        }
        /// the neck, and where a garment lies on the shoulders `off` away from it: height for every direction
        func neckR(_ a: Float) -> Float {
            let g = (a / (2 * .pi) + 2) * 36, j = Int(floor(g))
            return mix(collarR[j % 36], collarR[(j + 1) % 36], g - Float(j))
        }
        func seam(_ a: Float, _ off: Float) -> Float {
            let R = neckR(a) + off
            func rise(_ a: Float) -> Float {
                var y = neckY - 0.13
                while y < neckY + 0.045 && out(y, a) > R { y += 0.004 }
                return y
            }
            return (rise(a - 0.16) + rise(a) * 2 + rise(a + 0.16)) / 4
        }
        func at(_ a: Float, _ R: Float, _ y: Float) -> V3 { V3(sin(a) * R, y, zc(y) + cos(a) * R) }
        /// takes the bones of the flesh underneath, so that cloth goes where the body goes
        func bind(_ p: V3, _ only: Int = 0) -> (UInt32, UInt32) {
            let c = SIMD3(Int32(floor(p.x * 12)), Int32(floor(p.y * 12)), Int32(floor(p.z * 12)))
            var best: [(Float, Int)] = []
            for x in Int32(-1)...1 {
                for y in Int32(-1)...1 {
                    for z in Int32(-1)...1 {
                        for i in bucket[c &+ SIMD3(x, y, z)] ?? [] {
                            if only == 3 { if !legs[Int(i)] { continue } } else if only > 0 && side[Int(i)] != UInt8(only) { continue }
                            let d = simd_distance_squared(pts[Int(i)], p)
                            if best.count < 5 {
                                best.append((d, Int(i)))
                                best.sort { $0.0 < $1.0 }
                            } else if d < best[4].0 {
                                best[4] = (d, Int(i))
                                best.sort { $0.0 < $1.0 }
                            }
                        }
                    }
                }
            }
            if best.isEmpty { return only > 0 ? bind(p, 0) : (1, 255) }
            var w: [UInt32: Float] = [:]
            for (d, i) in best {
                let f = 1 / (d + 1e-5)
                for j in 0..<4 {
                    let x = Float(sk[i].1 >> (8 * UInt32(j)) & 255)
                    if x > 0 { w[sk[i].0 >> (8 * UInt32(j)) & 255, default: 0] += x * f }
                }
            }
            return Fit.pack(w)
        }
        static func pack(_ w: [UInt32: Float]) -> (UInt32, UInt32) {
            let t = w.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(4),
                s = t.reduce(Float(0)) { $0 + $1.value }
            var a: UInt32 = 0, b: UInt32 = 0, left: UInt32 = 255
            for (i, e) in t.enumerated().reversed() {
                let q = i == 0 ? left : min(left, UInt32(e.value / s * 255))
                left -= q
                a |= e.key << (8 * UInt32(i))
                b |= q << (8 * UInt32(i))
            }
            return (a, b)
        }
        /// skirts and coat tails swing between the legs
        func tail(_ p: V3) -> (UInt32, UInt32) {
            let l = UInt32(k.at("L Thigh")), r = UInt32(k.at("R Thigh")), lc = UInt32(k.at("L Calf")), rc = UInt32(k.at("R Calf")),
                f = smooth(hipY + 0.10, hipY - 0.14, p.y) * 0.72, c = smooth(0.56, 0.36, p.y) * 0.45, s = smooth(-0.12, 0.12, p.x)
            return Fit.pack([1: 1 - f + 0.001, l: f * s * (1 - c), r: f * (1 - s) * (1 - c), lc: f * s * c, rc: f * (1 - s) * c])
        }
    }
    /// down to which height a jacket, a long jumper or an apron keeps the light off the trousers below; 0 if nothing does
    static func shades(_ w: Persona, _ k: Cast.Skel) -> Float {
        let h = k.pos[1].y
        return w.outfit.filter { $0.over || $0.kind == .apron }.map { hem($0, h) }.filter { $0 < h + 0.06 }.min() ?? 0
    }
    /// how far that garment stands open: in front above 0, behind (an apron) below
    static func bare(_ w: Persona, _ k: Cast.Skel) -> Float {
        let h = k.pos[1].y
        guard let o = w.outfit.filter({ $0.over || $0.kind == .apron }).min(by: { hem($0, h) < hem($1, h) }) else { return 0 }
        return o.kind == .apron ? -1 : min(o.open * 2.2, 1)
    }
    static func hatY(_ w: Persona) -> Float {
        guard let h = w.outfit.first(where: { $0.hat }) else { return 9 }
        return h.kind == .helmet ? -0.030 : h.kind == .beanie ? -0.004 : (h.kind == .beret ? 0.004 : 0.018)
    }

    /// parts of the scanned body that a garment covers for good: how far inside the covered part a point lies, in metres; what is above 0
    /// is cut away along the line, 3 to 4 cm up inside the garment. `low` is where the scanned top ends
    static func hidden(_ w: Persona, _ k: Cast.Skel, low: Float) -> (Cast.Kind, Int, V3) -> Float {
        let over = w.outfit.first { $0.over }, skirt = w.outfit.first { $0.kind == .skirt },
            shod = w.outfit.contains { $0.kind == .trainers }, hip = k.pos[1].y, neck = k.pos[k.at("Neck")].y,
            A = ["L", "R"].map { s in (k.pos[k.at("\(s) Forearm")], k.pos[k.at("\(s) Hand")]) },
            la = simd_distance(k.pos[k.at("L UpperArm")], A[0].0) + simd_distance(A[0].0, A[0].1)
        // a shirt that would only peep out by a finger's width goes altogether
        let y0 = over.map { hem($0, hip) } ?? 0, all = low > y0 - 0.030
        let openFront = over?.kind == .jacket && (over?.open ?? 0) > 0 && !w.outfit.contains { $0.kind == .scarf }
        return { kind, slot, c in
            if shod && kind == .cloth && slot == 3 { return 1 }
            var h: Float = -1
            if let s = skirt, kind == .cloth, slot == 2 || slot == 5 {
                let edge = mix(hip - 0.28, 0.22, s.len)
                h = max(h, min(c.y - edge - 0.06, hip + 0.05 - c.y))
            }
            // A scanned jacket ends just inside the apron tied over it, or its flaps come through at every step.
            if skirt != nil, over == nil, kind == .cloth, slot != 2, slot != 3, slot != 5 { h = max(h, hip + 0.015 - c.y) }
            guard let o = over else { return h }
            // Leave the shirt free of the suit's tie under an open coat.
            if w.body == "b03", kind == .cloth, slot == 6, o.kind == .coat, o.open > 0, c.y > hip + 0.10 { return 1 }
            let side = abs(atan2(c.x, c.z + 0.03))
            if abs(c.x) > 0.24 && c.y < neck && !(kind == .cloth && slot == 2) {
                if kind == .face { return h }
                let a = A[c.x > 0 ? 0 : 1], d = simd_normalize(a.1 - a.0)
                return max(h, simd_dot(a.1 - c, d) - la * 0.025 - 0.034)
            }
            // skin of the upper arm up to the shoulder: a jacket's sleeve lags behind the arm there, and the arm would come through it
            if kind == .hand, o.kind == .jacket || o.kind == .coat { h = max(h, min(abs(c.x) - 0.13, neck - 0.045 - c.y)) }
            let g = gap(o, c.y, neck, hip)
            if kind == .cloth && slot == 6 { h = max(h, min(c.y - y0 + 0.05, (side - g - 0.1) * 0.13)) }
            if kind != .face { h = max(h, min(c.y - neck + 0.06, neck + 0.11 - c.y, (side - 1) * 0.1)) }
            // bare shoulders under a jacket: an arm held forward, as on a scooter, would push them out through the cloth where the sleeve
            // is set in
            if kind == .hand { h = max(h, min(neck - 0.045 - c.y, (side - g - 0.35) * 0.13)) }
            // the sewn hem hangs 3 to 8 cm lower than `y0`
            if kind == .cloth, slot != 3 {
                let cut =
                    slot == 2
                    ? c.y - y0 - (y0 >= hip - 0.13 ? (o.kind == .puffer ? 0.012 : (o.kind == .knit ? -0.014 : -0.004)) : 0.030)
                    : (all ? 1 : c.y - y0 - 0.036)
                h = max(h, min(cut, neck - (g < 0.04 ? 0.02 : 0.05) - c.y, g < 0.04 ? 1 : (side - g - 0.30) * 0.13))
                // Keep both corners of broad shirt triangles spanning the opening on the coarsest scan.
                if openFront && slot == 0 && c.z > 0 && c.y > neck - 0.14 { h = min(h, abs(c.x) - 0.090) }
            }
            return h
        }
    }
    static func hem(_ w: Wear, _ hip: Float) -> Float {
        switch w.kind {
        case .apron: return mix(hip - 0.20, 0.30, w.len)
        case .coat: return mix(hip - 0.16, 0.40, w.len)
        case .puffer: return mix(hip + 0.02, hip - 0.30, w.len)
        case .jacket: return mix(hip + 0.06, hip - 0.10, w.len)
        default: return mix(hip + 0.03, hip - 0.12, w.len)
        }
    }
    /// half the angle by which the front stands open
    static func gap(_ w: Wear, _ y: Float, _ neck: Float, _ hip: Float) -> Float {
        let v: Float = w.kind == .coat ? 0.20 : (w.kind == .knit ? 0.045 : 0.07)
        let top = smooth(neck - 0.03 - v, neck + 0.01, y) * (w.kind == .coat ? 0.75 : (w.kind == .knit ? 0.0 : 0.55))
        return max(w.open > 0 ? 0.10 + w.open * (0.30 + 0.25 * smooth(hip - 0.1, neck, y)) : 0, top)
    }

    /// a sheet of points: rows along, columns across; `loop` closes it round
    struct Sheet { var rows: Int, cols: Int, loop: Bool, p: [V3] = [], uv: [V2] = [], ao: [Float] = [], sk: [(UInt32, UInt32)] = [] }
    static func emit(
        _ g: Sheet, _ l: Int, _ s: inout Cast.Soup, col: V3, weave: Int, kind: Cast.Kind = .made, flip: Bool = false, both: Bool = false,
        coarse: Int = 1, like: [V3] = [], source: String = #function, line: Int = #line
    ) {  // `like`: which way the cloth faces it is sewn to, point by point; then the sheet finds its own right side
        s.trace?.mark(s.v.count, source, line)
        let q = l == 0 ? 1 : (l == 1 ? 2 : 4) * coarse
        func pickN(_ n: Int, _ loop: Bool) -> [Int] {
            if n < 5 { return Array(0..<n) }
            var a = Array(stride(from: 0, to: n, by: q))
            if !loop && a.last != n - 1 { a.append(n - 1) }
            return a
        }
        let R = pickN(g.rows, false), C = pickN(g.cols, g.loop), nc = C.count, wrap = g.loop ? nc : nc - 1
        func P(_ i: Int, _ j: Int) -> V3 { g.p[R[i] * g.cols + C[(j + nc) % nc]] }
        var nor = Array(repeating: V3(0, 0, 0), count: R.count * nc)
        for i in 0..<(R.count - 1) {
            for j in 0..<wrap {
                let a = P(i, j), b = P(i, j + 1), c = P(i + 1, j), d = P(i + 1, j + 1), n = simd_cross(d - a, b - c)
                let e = (j + 1) % nc
                nor[i * nc + j] += n
                nor[i * nc + e] += n
                nor[(i + 1) * nc + j] += n
                nor[(i + 1) * nc + e] += n
            }
        }
        var flip = flip
        if !like.isEmpty {
            var t: Float = 0
            for i in R.indices { for j in 0..<nc { t += simd_dot(nor[i * nc + j], like[R[i] * g.cols + C[j]]) } }
            flip = t < 0
        }
        for back in both ? [false, true] : [flip] {
            var id: [UInt32] = []
            let extra = g.loop ? nc + 1 : nc  // the seam needs its own column, so that the weave does not run backwards
            for i in 0..<R.count {
                for j in 0..<extra {
                    let c = j % nc, k = R[i] * g.cols + C[c]
                    var n = nor[i * nc + c]
                    let ln = simd_length(n)
                    n = ln > 1e-12 ? n / ln : V3(0, 1, 0)
                    if back { n = -n }
                    var uv = g.uv[k]
                    if j == nc {
                        uv.x =
                            g.uv[R[i] * g.cols + C[nc - 1]].x
                            + (g.uv[R[i] * g.cols + C[nc - 1]].x - g.uv[R[i] * g.cols + C[max(nc - 2, 0)]].x)
                    }
                    id.append(
                        s.add(
                            g.p[k] - (back && both ? n * -0.003 : V3(0, 0, 0)), n, uv, col: back && both ? col * 0.6 : col,
                            ao: (g.ao.isEmpty ? 1 : g.ao[k]) * (back && both ? 0.5 : 1), mat: M.cloth.rawValue, kind: kind, sub: weave,
                            sk: g.sk[k]))
                }
            }
            for i in 0..<(R.count - 1) {
                for j in 0..<(extra - 1) {
                    let a = id[i * extra + j], b = id[i * extra + j + 1], c = id[(i + 1) * extra + j], d = id[(i + 1) * extra + j + 1]
                    s.o += back ? [a, b, c, b, d, c] : [a, c, b, b, c, d]
                }
            }
        }
    }
    /// winds a sheet round a line of centres: a tube, a strap, a roll
    static func tube(
        _ c: [V3], _ up: [V3], _ rx: (Float) -> Float, _ ry: (Float) -> Float, _ n: Int, sk: (V3) -> (UInt32, UInt32),
        wob: (Int, Int) -> Float = { _, _ in 0 }
    ) -> Sheet {
        var g = Sheet(rows: c.count, cols: n, loop: true)
        var L: Float = 0
        for i in c.indices {
            let t = simd_normalize(c[min(i + 1, c.count - 1)] - c[max(i - 1, 0)]), x = simd_normalize(simd_cross(t, up[i])),
                y = simd_cross(x, t), u = Float(i) / Float(max(c.count - 1, 1))
            if i > 0 { L += simd_distance(c[i], c[i - 1]) }
            for j in 0..<n {
                let a = Float(j) / Float(n) * 2 * .pi, w = 1 + wob(i, j), p = c[i] + x * (cos(a) * rx(u) * w) + y * (sin(a) * ry(u) * w)
                g.p.append(p)
                g.uv.append(V2(a * 0.04, L))
                g.ao.append(1)
                g.sk.append(sk(c[i]))
            }
        }
        return g
    }
    static func rigid(_ b: Int) -> (V3) -> (UInt32, UInt32) { { _ in (UInt32(b), 255) } }
    /// a closed rounded box or ball
    static func blob(
        _ c: V3, _ r: V3, n: Float, seg: Int = 14, rot: simd_quatf = simd_quatf(angle: 0, axis: V3(0, 1, 0)), sk: (UInt32, UInt32),
        squash: (V3) -> V3 = { $0 }
    ) -> Sheet {
        func pw(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 2 / n) }
        var g = Sheet(rows: seg / 2 + 1, cols: seg, loop: true)
        for i in 0...(seg / 2) {
            let b = (Float(i) / Float(seg / 2) - 0.5) * .pi
            for j in 0..<seg {
                let a = Float(j) / Float(seg) * 2 * .pi, v = squash(V3(pw(cos(b)) * pw(cos(a)), pw(sin(b)), pw(cos(b)) * pw(sin(a))))
                g.p.append(c + rot.act(v * r))
                g.uv.append(V2(a * r.x, v.y * r.y))
                g.ao.append(1)
                g.sk.append(sk)
            }
        }
        return g
    }

    // Fit is made before the head is reshaped. Take the throat from the two skins after they have been joined.
    private struct Neck {
        static let count = 64
        var skin = [Float](repeating: 0, count: count)
        var section = [[V2]](repeating: [], count: count)
        var edge = [Float](repeating: -9, count: count)
        var reach = [Float](repeating: 0, count: count)

        init(_ s: Cast.Soup, _ f: Fit, shirt: Bool, needed: Bool) {
            guard needed else { return }
            let n = Self.count
            for t in stride(from: 0, to: s.o.count, by: 3) {
                let v = s.v[Int(s.o[t])], code = v.aux >> 24, cloth = code < 16
                if !(cloth && shirt || code == 16 || code == 130) || abs(v.py - f.neckY) > 0.14 || abs(v.px) > 0.18 { continue }
                func point(_ j: Int) -> V3 {
                    let q = s.v[Int(s.o[t + j])]
                    return V3(q.px, q.py, q.pz)
                }
                let p = point(0), u = point(1) - p, v1 = point(2) - p
                let steps = min(24, 1 + Int(max(simd_length(u), simd_length(v1)) / 0.004))
                for i in 0...steps {
                    for j in 0...(steps - i) {
                        let q = p + (Float(i) * u + Float(j) * v1) / Float(steps), z = q.z - f.zc(q.y)
                        let a = atan2(q.x, z), r = simd_length(V2(q.x, z))
                        let b = Int((a / (2 * .pi) + 1) * Float(n) + 0.5) % n
                        if cloth {
                            if r < f.neckR(a) + 0.022 && q.y > edge[b] {
                                edge[b] = q.y
                                reach[b] = r
                            }
                        } else if q.y < f.neckY + 0.080 {
                            section[b].append(V2(q.y, r))
                        }
                    }
                }
            }
            // The two skins overlap and their turned-under edges can reach almost to the axis.
            // Find the outside of each 8 mm slice first, then the narrowest part between shoulders and jaw.
            for j in 0..<n {
                var rings = [Float](repeating: 0, count: 4)
                for p in section[j] {
                    let h = (p.x - f.neckY - 0.012) / 0.008
                    if h >= 0 && h < 4 { rings[Int(h)] = max(rings[Int(h)], p.y) }
                }
                skin[j] = rings.filter { $0 > 0 }.min() ?? f.neckR(Float(j) * 2 * .pi / Float(n))
            }
            for _ in 0..<3 {
                let p = skin
                for j in 0..<n { skin[j] = (p[(j + n - 1) % n] + 2 * p[j] + p[(j + 1) % n]) / 4 }
            }
        }

        func at(_ a: Float) -> (r: Float, y: Float, out: Float) {
            let n = Self.count, t = (a / (2 * .pi) + 2) * Float(n), j = Int(t)
            func read(_ p: [Float]) -> Float { mix(p[j % n], p[(j + 1) % n], t - Float(j)) }
            return (read(skin), read(edge), read(reach))
        }

        // A recessed facing. Keep it below the lowest local lip, including at the front of a hood.
        func line(_ s: inout Cast.Soup, _ f: Fit, _ col: V3, inset: Float) {
            let neck = UInt32(f.k.at("Neck")), spine = UInt32(f.k.at("Spine2"))
            var g = Sheet(rows: 4, cols: 36, loop: true)
            for i in 0...3 {
                let t = Float(i) / 3
                for j in 0..<36 {
                    let a = Float(j) * 2 * .pi / 36, q = at(a)
                    let y = min(q.y, at(a - 0.1).y, at(a + 0.1).y) - 0.011 - 0.021 * t
                    let samples = section[(j * Self.count + 18) / 36]
                    let skin = samples.filter { abs($0.x - y) < 0.004 }.map(\.y).max() ?? q.r
                    let r = max(skin + 0.001, mix(q.r + 0.001, q.out - 0.002, t))
                    g.p.append(f.at(a, r - inset, y))
                    g.sk.append(Fit.pack([neck: 1 - t, spine: t]))
                    g.ao.append(0.15)
                    g.uv.append(V2(a * q.r, t * 0.025))
                }
            }
            let first = s.o.count
            emit(g, 0, &s, col: col * 0.38, weave: 10)
            s.o += s.o[first...].reversed()
        }
    }

    // Find the inner edge after the scanned shirt has been cut and rolled. An atlas seam has two copies of each point.
    struct Lining {
        let coat: Wear?
        let rows: Int, cols: Int, level: Int
        var edge: [(Int, Int)] = []
        var triangles: Int { (rows - 1) * cols * 2 + edge.count * (level == 0 ? 3 : 1) }

        init(_ w: Persona, _ l: Int, _ centre: V3, _ v: [PV], _ ix: [UInt32]) {
            coat = w.outfit.first { $0.over }
            level = l
            rows = coat == nil && l < 2 ? 2 : 4
            cols = rows == 2 ? 12 : l == 0 ? 32 : l == 2 && coat == nil ? 7 : 16
            guard coat == nil else { return }
            var rim: [SIMD2<Int>: (Int, Int)] = [:], weld: [SIMD3<Int32>: Int] = [:]
            func point(_ i: Int) -> V3 { V3(v[i].px, v[i].py, v[i].pz) - centre }
            func join(_ i: Int, _ p: V3) -> Int {
                let key = SIMD3<Int32>((p * 20000).rounded(.toNearestOrAwayFromZero))
                if let j = weld[key] { return j }
                weld[key] = i
                return i
            }
            for t in stride(from: 0, to: ix.count, by: 3) where v[Int(ix[t])].aux >> 28 == Cast.Kind.cloth.rawValue {
                for j in 0..<3 {
                    let a = Int(ix[t + j]), b = Int(ix[t + (j + 1) % 3])
                    let p = point(a), q = point(b)
                    if min(p.y, q.y) < -0.145 || max(abs(p.x), abs(q.x)) > 0.125 { continue }
                    let x = join(a, p), y = join(b, q)
                    let key = SIMD2(min(x, y), max(x, y))
                    if x != y && rim.removeValue(forKey: key) == nil { rim[key] = (b, a) }
                }
            }
            edge = rim.values.sorted { $0 < $1 }
        }

        func sew(_ w: Persona, _ k: Cast.Skel, _ s: inout Cast.Soup) {
            let neck = UInt32(k.at("Neck")), spine = UInt32(k.at("Spine2")), centre = k.pos[Int(neck)]
            let col = coat?.col ?? w.dye[0] ?? V3(repeating: 0.2), mat = M.cloth.rawValue
            let first = s.o.count, start = s.v.count
            var throatEnd = start
            let open = coat.map { ($0.kind == .coat || $0.kind == .jacket) && $0.open > 0 } ?? false
            s.cut = 0
            if !edge.isEmpty {
                s.trace?.mark(s.v.count, "Lining.sew rim")
                // Turn the edge down into the shirt with its own weights. Bury the far end inside the neck.
                let up = V3(0, 1, 0)
                let throat = s.add(
                    centre + V3(0, 0.008, 0.008), up, .zero, col: col * 0.42, ao: 0.25, mat: mat, kind: .made, sub: 10, sk: (neck, 255))
                var ids: [Int: UInt32] = [:]
                func strip(_ i: Int) -> UInt32 {
                    if let id = ids[i] { return id }
                    let v = s.v[i], p = V3(v.px, v.py, v.pz), r = p - centre, uv = V2(r.x, r.z)
                    let sk = s.sk.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 8, as: (UInt32, UInt32).self) }
                    let a = s.add(p, up, uv, col: col * 0.60, ao: 0.55, mat: mat, kind: .made, sub: 10, sk: sk)
                    if level == 0 {
                        let u = v3(norm(uv - V2(0, 0.012)), 0)
                        let b = p - u * 0.007 - up * 0.009
                        _ = s.add(
                            b, simd_normalize(up + u * 0.45), uv * 0.88, col: col * 0.50, ao: 0.4, mat: mat, kind: .made, sub: 10, sk: sk)
                    }
                    ids[i] = a
                    return a
                }
                func join(_ i: Int, _ j: Int, _ tip: UInt32) {
                    let a = strip(i), b = strip(j)
                    if level == 0 { s.o += [a, b, a + 1, b, b + 1, a + 1, a + 1, b + 1, tip] } else { s.o += [a, b, tip] }
                }
                // The rolled lapels sit ahead of the shirt. A stitch across to the throat would cover it.
                var left: [(Int, Int)] = [], right: [(Int, Int)] = []
                for (i, j) in edge {
                    if w.body == "m05", min(s.v[i].pz, s.v[j].pz) > centre.z + 0.100 {
                        if s.v[i].px < 0 { left.append((i, j)) } else { right.append((i, j)) }
                    } else {
                        join(i, j, throat)
                    }
                }
                throatEnd = s.v.count
                // The turn under each lapel has its own normal and material at the neck seam.
                for (side, rim) in [(Float(-1), left), (Float(1), right)] where !rim.isEmpty {
                    ids.removeAll(keepingCapacity: true)
                    s.trace?.mark(s.v.count, "Lining.sew lapel")
                    let tip = s.add(
                        centre + V3(0.065 * side, -0.045, 0.040), up, .zero,
                        col: col * 0.42, ao: 0.25, mat: mat, kind: .made, sub: 10, sk: (spine, 255))
                    for (i, j) in rim { join(i, j, tip) }
                }
            }

            // The cut chest needs an inside layer. Bring it up under the shoulders where the coarse mesh loses the collar.
            let closed = coat?.open == 0, scarf = w.outfit.contains { $0.kind == .scarf }
            let high = coat?.kind == .puffer && !scarf
            let far = level == 2 && coat != nil
            let lift: Float, depth: Float
            if coat == nil {
                lift = 0
                depth = 0
            } else if far {
                lift = closed || scarf ? 0.068 : 0.040
                depth = closed ? (scarf ? 0.014 : 0.004) : 0
            } else if high {
                lift = 0.076
                depth = 0.009
            } else {
                lift = closed ? 0.027 : 0.020
                depth = -0.003
            }
            // The front drops below the throat unless it supports a scarf.
            let dip: Float = coat == nil ? 0 : (far || high) && !scarf ? lift : 0.005
            var g = Sheet(rows: rows, cols: cols, loop: true)
            for i in 0..<rows {
                let t: Float = rows == 2 ? 0 : i == 0 ? 0.8 : i == 1 ? 0.18 : 0
                let sk = Fit.pack([neck: t, spine: 1 - t])
                for j in 0..<cols {
                    let a = Float(j) * 2 * Float.pi / Float(cols), x = sin(a), z = cos(a), front = max(z, 0)
                    let y = lift - dip * pow(front, 6)
                    let p: V3
                    if rows == 2 {
                        p = V3(0.067 * x, i == 0 ? -0.050 : -0.132, 0.067 * z + 0.005)
                    } else if i == 0 {
                        p = V3(0.026 * x, 0.068, 0.024 * z + 0.010)
                    } else if i == 1 {
                        p = V3(((closed ? 0.078 : 0.068) + 0.024 * z * z) * x, 0.012 + y - 0.051 * front, 0.050 * z + 0.007 + depth * front)
                    } else if i == 2 {
                        p = V3((0.112 + 0.055 * z * z) * x, -0.030 + y - 0.061 * front * front, 0.073 * z + 0.010 + depth * front)
                    } else {
                        p = V3((0.125 + 0.040 * z * z) * x, far && open ? -0.20 : -0.17, 0.080 * z + 0.014)
                    }
                    g.sk.append(sk)
                    // Tuck the shirt behind the cut edge and bring it up to the underside of a scarf.
                    let underWrap: Float = scarf && i > 0 ? (w.female && !far ? 0.018 : 0.009) * smooth(0, 0.050, p.z) : 0
                    // The hidden back follows the ribs alone. Keep it inside the moving armholes.
                    var inner = p
                    if open, i >= 1 {
                        let tuck = smooth(0.26, 0, z)
                        inner.x *= 1 - (i == 1 ? 0.42 : 0.38) * tuck
                        inner.z += (0.007 - inner.z) * 0.82 * tuck
                    }
                    g.p.append(centre + inner + V3(0, 0, open ? underWrap - max(0, p.z) * 0.03 : 0))
                    g.uv.append(V2(a * 0.060, p.y))
                    g.ao.append(open ? 0.82 : 0.44)
                }
            }
            if open {
                let slot = w.body == "b03" || w.body == "f05" ? 4 : 0
                emit(g, 0, &s, col: w.dye[slot] ?? V3(repeating: 0.55), weave: 0, source: "Lining.sew shirt")
            } else {
                emit(g, 0, &s, col: col * 0.54, weave: coat?.weave ?? 10, source: "Lining.sew ring")
            }
            // In the scanned jackets the rim meets bare skin. Continue the donor neck across the join.
            if coat == nil && (w.body == "m05" || w.body == "f05") {
                for i in start..<(level == 2 ? s.v.count : throatEnd) {
                    let v = s.v[i]
                    s.v[i].aux = ((Cast.Kind.hand.rawValue << 4 | 2) << 24) | (212 << 16)
                    s.v[i].n = Geo.packed(simd_normalize(V3(v.px, 0.035, v.pz - centre.z)))
                }
            }
            assert(s.o.count - first == triangles * 3)
        }
    }

    static func dress(_ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel, _ f: Fit, _ d: Dressed) {
        var r = RNG(Hair.seed(w.name) &+ 991)
        let ph = r.f() * 100
        var over: [Range<Int>] = []
        let wrap = w.outfit.first { $0.kind == .scarf }
        let closed = wrap != nil || d.top?.wrap == true
        let shirt = d.top == nil && wrap == nil
        let needed = wrap != nil || (l < 2 && (closed || shirt || w.outfit.contains { $0.kind == .hood }))
        var neck = Neck(s, f, shirt: shirt, needed: needed)
        for (i, o) in w.outfit.enumerated() {
            s.trace?.garment = o.kind
            s.trace?.mark(s.v.count, "dress")
            switch o.kind {
            case .coat, .puffer, .jacket, .knit:
                if let g = d.top {
                    let first = s.v.count
                    show(g, w, l, &s, f, d.fit, ph)
                    // Sink the margins of the raised shoulder stitching into the shell.
                    if l == 0 && o.kind == .jacket && o.weave == 4 {
                        for i in first..<s.v.count where s.v[i].aux >> 24 == 0x4e && s.v[i].py > f.neckY && s.v[i].u != 0 {
                            let inset = Geo.normal(s.v[i].n) * 0.0014
                            s.v[i].px -= inset.x
                            s.v[i].py -= inset.y
                            s.v[i].pz -= inset.z
                        }
                    }
                }
            case .skirt: if let g = d.skirt { show(g, w, l, &s, f, d.fit, ph) }
            case .scarf:
                let a = s.v.count
                let ready = !w.outfit.dropFirst(i + 1).contains { $0.over }
                assert(ready, "A scarf goes on after the coat")
                if ready { scarf(o, w, l, &s, k, d.fit, ph, &neck) }
                over.append(a..<s.v.count)
            case .hood:
                let a = s.v.count
                hood(o, w, l, &s, k, d.fit, neck)
                over.append(a..<s.v.count)
            case .police:
                hat(o, w, l, &s, k)
                let first = s.v.count
                duty(o, w, l, &s, k, d.fit)
                // The vest panels use height as their second texture coordinate.
                // Carry the top corners under the straps and clear the shirt between them.
                for i in first..<s.v.count where s.v[i].v == s.v[i].py && s.v[i].pz > f.zc(s.v[i].py) {
                    let lift = smooth(f.neckY - 0.16, f.neckY - 0.11, s.v[i].py)
                    s.v[i].px += 0.045 * s.v[i].u * lift
                    s.v[i].pz += 0.005 * lift
                }
            case .beret, .cap, .beanie: hat(o, w, l, &s, k)
            case .helmet: helmet(o, w, l, &s, k)
            case .glasses, .shades: if l < 2 { glasses(o, w, l, &s, k) }
            case .phones: phones(o, w, l, &s, k)
            case .pack, .tote, .cross: bag(o, w, l, &s, k, d.fit, d, over)
            case .trainers: trainers(o, w, l, &s, k)
            case .apron: if let g = d.apron { apron(o, w, l, &s, d.fit, ph, g) }
            }
        }
        s.trace?.garment = nil
        guard l < 2 else { return }
        if wrap == nil, let g = d.top, closed {
            for j in neck.edge.indices {
                let a = Float(j) * 2 * .pi / Float(Neck.count), p = g.place(0, a).p
                neck.edge[j] = p.y
                neck.reach[j] = simd_length(V2(p.x, p.z - f.zc(p.y)))
            }
        }
        if (closed && neck.edge.min()! > -9) || (shirt && neck.edge.min()! > f.neckY - 0.040) {
            // On the scanned jacket the high lip belongs to the lapel, well outside the neck.
            neck.line(&s, f, wrap?.col ?? d.top?.o.col ?? w.dye[0] ?? V3(repeating: 0.1), inset: w.body == "m05" ? 0.012 : 0)
        }
    }
    static func wave(_ x: Float, _ y: Float) -> Float { sin(x) * 0.5 + sin(x * 1.7 + y * 1.3 + 1) * 0.3 + sin(x * 2.9 - y * 2.1 + 4) * 0.2 }

    /// the front edges of a coat, folded back over the chest
    static func lapel(_ o: Wear, _ l: Int, _ s: inout Cast.Soup, _ f: Fit, _ ring: [[V3]], _ rows: Int, _ cols: Int, _ low: Float) {
        for sd in [0, 1] {
            let end = ring.firstIndex { $0[0].y < low } ?? 8, n = 11, m = 5
            var g = Sheet(rows: n, cols: m, loop: false)
            for i in 0..<n {
                let t = Float(i) / Float(n - 1), fi = t * Float(end), a = min(Int(fi), rows - 2), u = fi - Float(a),
                    notch = smooth(0.20, 0.26, t),
                    wide = (0.050 * smooth(-0.10, 0.18, t) * (1 - notch) + 0.078 * notch) * pow(max(1 - t, 0), 0.55) + 0.002
                for c in 0..<m {
                    let v = Float(c) / Float(m - 1), e0 = ring[a][sd == 0 ? 0 : cols], e1 = ring[a + 1][sd == 0 ? 0 : cols],
                        e = e0 + (e1 - e0) * u, ang = atan2(e.x, e.z - f.zc(e.y)), R0 = simd_length(V2(e.x, e.z - f.zc(e.y))),
                        turn = (sd == 0 ? 1 : -1) * wide * v / max(R0, 0.05),
                        R =
                            min(max(f.out(e.y, ang + turn), R0 - 0.004), R0 + wide * v * mix(0.35, 1.2, notch)) + 0.004 + 0.007
                            * sin(min(v * 2.2, 1) * .pi / 2) - 0.004 * smooth(0.7, 1, v)
                    g.p.append(f.at(ang + turn, R, e.y + v * wide * 0.15))
                    g.uv.append(V2(v * wide + e.y * 0.3, e.y))
                    g.ao.append(v == 1 ? 0.75 : 1)
                    g.sk.append(f.bind(e))
                }
            }
            emit(g, l, &s, col: o.col, weave: o.weave, flip: sd == 1)
        }
    }
    private static func blendSkin(_ a: (UInt32, UInt32), _ b: (UInt32, UInt32), _ t: Float) -> (UInt32, UInt32) {
        var d: [UInt32: Float] = [:]
        for (s, f) in [(a, 1 - t), (b, t)] {
            for j in 0..<4 {
                let x = Float(s.1 >> (8 * UInt32(j)) & 255) / 255
                if x > 0 { d[s.0 >> (8 * UInt32(j)) & 255, default: 0] += x * f }
            }
        }
        return Fit.pack(d)
    }

    // Sample the turned collar by distance along the cloth. The fall is longer than the stand,
    // so use the longest row to set a common grid with at most 6 mm between stitches.
    private static func turned(_ pattern: Sheet, _ coat: Garment) -> Sheet {
        var t = pattern
        let n = t.cols - 1, hem = t.rows - 2
        // End the leaf on the front seam. Its tip otherwise curls back out of the
        // opening below the lapel, leaving a second point on the inside.
        for side in [0, n] {
            let tip = t.p[hem * t.cols + side], col = side == 0 ? 0 : coat.cols
            let seam = coat.spot(coat.row(tip.y, col), Float(col)).p
            let start = coat.p[coat.at(0, col)]
            let sign: Float = side == 0 ? 1 : -1
            for i in 4...hem {
                let p = pattern.p[i * t.cols + side]
                let u = clampf((start.y - p.y) / max(1e-5, start.y - tip.y), 0, 1)
                let edge = mix3(start, seam, u)
                let clearance: Float = coat.o.kind == .jacket ? 0.014 : 0.006
                let offset = V3(edge.x - p.x + sign * mix(-0.005, 0.004, u), 0, edge.z - p.z + clearance)
                for j in 0..<5 {
                    let x = i * t.cols + (side == 0 ? j : n - j)
                    t.p[x] += offset * smooth(5, 0, Float(j))
                }
            }
        }
        var lengths = [Float](repeating: 0, count: t.p.count)
        for i in 0...hem {
            for j in 1...n {
                let x = i * t.cols + j
                lengths[x] = lengths[x - 1] + simd_distance(t.p[x - 1], t.p[x])
            }
        }
        // A multiple of four keeps both distant versions evenly spaced.
        let steps = max(4, 4 * Int(ceil(lengths.max()! / (4 * 0.006))))
        var g = Sheet(rows: t.rows, cols: steps + 1, loop: false)
        for i in 0...hem {
            let last = i * t.cols + n
            var x = i * t.cols
            for j in 0...steps {
                let u = Float(j) / Float(steps), d = u * lengths[last]
                while x + 1 < last && lengths[x + 1] < d { x += 1 }
                let f = (d - lengths[x]) / max(1e-8, lengths[x + 1] - lengths[x])
                g.p.append(mix3(t.p[x], t.p[x + 1], f))
                g.uv.append(V2(u * 0.46, t.uv[x].y))
                g.sk.append(blendSkin(t.sk[x], t.sk[x + 1], f))
                g.ao.append(t.ao[x])
            }
        }
        // Continue the roll down both ends as one curve. Keep the two lapel points fixed.
        let left = (5...hem).reversed().map { $0 * g.cols }
        let right = (5...hem).map { $0 * g.cols + steps }
        let edge = left + Array((4 * g.cols)..<(5 * g.cols)) + right
        let old = g.p
        for _ in 0..<24 {
            let p = g.p
            for j in 1..<(edge.count - 1) {
                g.p[edge[j]] = (p[edge[j - 1]] + 2 * p[edge[j]] + p[edge[j + 1]]) / 4
            }
        }
        // Sew the stand to the falling leaf at both ends. Shared weights keep the seam
        // together as the neck turns. Fade the displacement back into the body of the collar.
        for side in [0, steps] {
            let sign = side == 0 ? 1 : -1
            for i in 0..<hem where i != 4 {
                let end = i * g.cols + side
                if i < 4 {
                    let other = (8 - i) * g.cols + side
                    g.p[end] = g.p[other]
                    g.sk[end] = g.sk[other]
                }
                for j in 1...min(10, steps / 2) {
                    let x = end + sign * j, weight = smooth(10, 0, Float(j))
                    g.p[x] += (g.p[end] - old[end]) * weight
                    if i < 4 { g.sk[x] = blendSkin(g.sk[x], g.sk[end], weight) }
                }
            }
        }
        // Round the small corners left at the original sample positions.
        for _ in 0..<6 {
            let p = g.p
            for i in 0...hem where i != 4 {
                for j in 1..<steps {
                    let x = i * g.cols + j
                    g.p[x] = (p[x - 1] + 2 * p[x] + p[x + 1]) / 4
                }
            }
        }
        // Offset the underside along the local normal after resampling so the fold stays 4 mm thick.
        for j in 0...steps {
            let x = hem * g.cols + j
            let tangent = g.p[x + (j == steps ? 0 : 1)] - g.p[x - (j == 0 ? 0 : 1)]
            let normal = simd_normalize(simd_cross(g.p[x] - g.p[x - g.cols], tangent))
            g.p.append(g.p[x] - normal * 0.004)
            g.sk.append(g.sk[x])
            g.uv.append(V2(g.uv[x].x, 0.12))
            g.ao.append(0.45)
        }
        return g
    }

    /// stand-up, turned-down or rib collars, sewn to the neckline of the garment and lying on its shoulders
    static func collar(_ g: Garment, _ l: Int, _ s: inout Cast.Soup, _ f: Fit) {
        let o = g.o, rib = o.kind == .knit, closed = g.wrap, stand = o.kind == .puffer || (o.kind == .jacket && o.weave == 4),
            nb = UInt32(f.k.at("Neck")), high: Float = o.kind == .puffer ? 0.062 : (o.kind == .coat ? 0.024 : 0.013),
            fall: Float = o.kind == .coat ? 0.062 : 0.056, n = stand ? g.cols : (closed ? 48 : 40), C = Float(g.cols), sky = V3(0, 1, 0)
        // On the open collar rows 4 and 20 are the roll and hem. Both survive strides of two and four.
        let count = rib ? 6 : (stand ? 8 : (closed ? 13 : 22))
        var t = Sheet(rows: count, cols: closed ? n : n + 1, loop: closed), like: [V3] = []
        for i in 0..<count {
            for m in 0..<t.cols {
                let u = Float(m) / Float(n), j = closed || stand ? u * C : mix(0.15, C - 0.15, u), b = g.spot(0, j),
                    along = simd_normalize(
                        g.spot(0, closed ? j + 1.4 : min(j + 1.4, C)).p - g.spot(0, closed ? j - 1.4 : max(j - 1.4, 0)).p),
                    away = simd_normalize(V3(b.n.x, 0, b.n.z) + V3(b.p.x, 0, b.p.z - f.zc(f.neckY)) * 4),
                    front = 0.5 + 0.5 * cos(atan2(b.p.x, b.p.z - f.zc(f.neckY)))
                // Follow the slope of the neckline so the band meets the cloth all the way to the point.
                let up = simd_normalize(sky - along * simd_dot(sky, along) * 0.96),
                    end: Float = closed ? 1 : smooth(-0.2, 1.6, min(Float(m), Float(n - m)))
                var p: V3, q = away, hold: Float = 0, own = g.sk[b.k]
                if rib {
                    let v: [V2] = [
                        V2(0.004, -0.006), V2(0.0065, 0.004), V2(0.004, 0.014), V2(-0.003, 0.018), V2(-0.008, 0.014), V2(-0.009, 0.000)
                    ]
                    p = b.p + away * mix(-0.001, v[i].x, end) + up * v[i].y
                    hold = 0.30 * smooth(0.002, 0.018, v[i].y)
                    if i > 2 { q = -away }
                } else if stand {
                    let v: [V2] = [
                        V2(0.004, -0.004), V2(0.010, 0.18), V2(0.007, 0.42), V2(0.009, 0.68), V2(0.004, 0.96), V2(-0.004, 1.0),
                        V2(-0.010, 0.7), V2(-0.010, 0.0)
                    ]
                    p =
                        b.p + away * (mix(-0.001, v[i].x * (o.kind == .puffer ? 1.6 : 0.8), end) + front * 0.006 * v[i].y) + up
                        * (v[i].y * high * (1 - 0.15 * front) - (i == 7 ? 0.004 : 0))
                    hold = 0.30 * v[i].y
                    if i > 4 { q = -away }
                    // The foot and the jacket share every stitch, including the coarse chords across the shoulders.
                    if i == 0 {
                        let x = g.at(0, m)
                        p = g.p[x]
                        own = l == 2 ? g.far[x] : g.sk[x]
                    }
                } else {
                    let h = high * (1 - 0.40 * front * front), lie = fall * (1 + 0.55 * smooth(0.55, 1, front)), inside = V3(0, 0, 0) - away
                    if i < 4 {
                        let v = Float(i) / 3
                        p = b.p + up * (h * v - 0.002 * (1 - v)) + inside * (0.002 + 0.005 * v)
                        q = inside
                        hold = 0.30 * v
                    } else if i == 4 {
                        p = b.p + up * (h + 0.0045) + inside * 0.002
                        q = up
                        hold = 0.30
                    } else {
                        let v = min(Float(i - 5) / Float(count - 7), 1), d = v * (h + lie), top = b.p + up * (h - 0.001) + away * 0.006
                        hold = 0.30 * smooth(h, 0, d)
                        if d < h * 0.75 {
                            p = top - up * d + away * (0.006 * d / h)
                        } else {
                            let on = g.spot(max((d - h * 0.75) / 0.0150, 0), j), w = smooth(0, 0.016, d - h * 0.75)
                            if w > 0.5 { own = g.sk[on.k] }
                            p = mix3(top - up * d + away * 0.006, on.p + on.n * (0.0085 + 0.0045 * v * v), w)
                            q = on.n
                        }
                    }
                    p -= away * ((1 - end) * (simd_dot(p - b.p, away) + 0.001))
                }  // the edge stands off the cloth and has a thickness
                t.p.append(p)
                like.append(q)
                let v = i <= 4 || rib || stand || closed ? Float(i) * 0.010 : mix(0.04, 0.11, Float(i - 4) / Float(count - 6))
                t.uv.append(V2(u * 0.46, v))
                t.ao.append((rib || stand) && i >= count - 2 ? 0.45 : (!rib && !stand && (i < 3 || i == count - 1) ? 0.45 : 1))
                t.sk.append(stand && i == 0 ? own : mixIn(own, nb, hold))
            }
        }
        if stand {
            // Keep the attachment row fixed while easing the roll over the shoulder seams.
            for _ in 0..<3 {
                let p = t.p
                for i in 1..<count {
                    for m in 1..<n {
                        let x = i * t.cols + m
                        t.p[x] = (p[x - 1] + 2 * p[x] + p[x + 1]) / 4
                    }
                }
            }
        } else if !rib {
            // Smooth the whole leaf with its roll. Keep the two tips on the front seams.
            for _ in 0..<4 {
                let p = t.p
                for i in 0..<(count - 1) {
                    for j in 0..<t.cols {
                        let x = i * t.cols + j
                        func at(_ d: Int) -> V3 {
                            let c = closed ? (j + t.cols + d) % t.cols : max(0, min(n, j + d))
                            return p[i * t.cols + c]
                        }
                        let near = (at(-1) + at(1)) * 4 + p[x] * 6
                        let m = (at(-2) + at(2) + near) / 16
                        if closed || (j > 0 && j < n) {
                            t.p[x] = m
                        } else if i > 3 {
                            t.p[x] = mix3(p[x], m, 0.45)
                        }
                    }
                }
            }
            if !closed {
                t = turned(t, g)
            } else {
                for j in 0..<t.cols {
                    let x = (count - 1) * t.cols + j
                    let a = x - t.cols
                    let left = like[a - (j == 0 ? 0 : 1)], right = like[a + (j == t.cols - 1 ? 0 : 1)]
                    t.p[x] = t.p[a] - simd_normalize(left + 2 * like[a] + right) * 0.004
                    t.sk[x] = t.sk[x - t.cols]
                }
            }
        }
        // The open stand and fall are already the two faces of the fold. A second
        // normal offset pushes the back of the stand through their shared edge.
        emit(
            t, l, &s, col: rib ? o.col * 0.96 : o.col, weave: rib ? 2 : o.weave, both: closed && !rib && !stand && l == 0,
            like: rib || stand ? like : [])
        // Back the top of the zip where the shirt ends before the two fronts meet.
        if (stand || o.kind == .jacket) && o.open == 0 {
            var facing = Sheet(rows: 0, cols: 2, loop: false)
            for i in stride(from: l == 2 ? 0 : 4, through: g.pit, by: 1 << l) {
                for j in [g.cols, 0] {
                    let x = g.at(i, j)
                    facing.p.append(g.p[x])
                    facing.sk.append(l == 2 ? g.far[x] : g.sk[x])
                    facing.uv.append(g.uv[x])
                }
                facing.rows += 1
            }
            emit(facing, 0, &s, col: o.col * 0.65, weave: o.weave)
        }
    }
    private static func mixIn(_ a: (UInt32, UInt32), _ b: UInt32, _ f: Float) -> (UInt32, UInt32) {
        var w: [UInt32: Float] = [b: f]
        for j in 0..<4 {
            let x = Float(a.1 >> (8 * UInt32(j)) & 255) / 255
            if x > 0 { w[a.0 >> (8 * UInt32(j)) & 255, default: 0] += x * (1 - f) }
        }
        return Fit.pack(w)
    }

    /// how far everything worn so far stands out from the axis of the body, round the neck and on the chest: a scarf lies on this
    struct Relief {
        static let A = 96, dy: Float = 0.008
        let f: Fit, y0: Float, rows: Int
        var r: [Float], rim = [Float](repeating: -9, count: Relief.A)  // rim: how high a collar or a neckline reaches
        init(_ s: Cast.Soup, _ f: Fit, pressed: Bool = false) {
            self.f = f
            let y0 = f.neckY - 0.50, rows = Int(0.60 / Relief.dy), A = Relief.A
            self.y0 = y0
            self.rows = rows
            var r = [Float](repeating: 0, count: rows * A)
            for l in [s.o, s.c] {
                for t in stride(from: 0, to: l.count, by: 3) {
                    let v = (0..<3).map { s.v[Int(l[t + $0])] }, kind = v[0].aux >> 28, p = v.map { V3($0.px, $0.py, $0.pz) }
                    if kind == 2 || kind == 6 || kind == 7 || abs(p[0].x) > 0.24 || max(p[0].y, p[1].y, p[2].y) < y0
                        || min(p[0].y, p[1].y, p[2].y) > f.neckY + 0.09
                    {
                        continue
                    }
                    let n = min(
                        max(Int(max(simd_distance(p[0], p[1]), simd_distance(p[1], p[2]), simd_distance(p[2], p[0])) / 0.005), 1), 24)
                    for i in 0...n {
                        for j in 0...(n - i) {
                            let q = (p[0] * Float(n - i - j) + p[1] * Float(i) + p[2] * Float(j)) / Float(n),
                                k = Int((q.y - y0) / Relief.dy)
                            if k < 0 || k >= rows { continue }
                            let z = q.z - f.zc(q.y), m = simd_length(V2(q.x, z)), a = atan2(q.x, z)
                            if (kind == 1 && m > 0.085) || m > f.out(q.y, a) + 0.075 + 0.05 * smooth(0.3, 0.7, cos(a)) { continue }
                            let g = k * A + min(Int((a / (2 * .pi) + 0.5) * Float(A)), A - 1)
                            r[g] = max(r[g], m)
                            if kind != 1 && m < f.neckR(a) + 0.055 { rim[g % A] = max(rim[g % A], q.y) }
                        }
                    }
                }
            }
            self.r = r
            if !pressed { fill() }
        }
        mutating func fill() {
            let A = Relief.A
            for k in 0..<rows {
                for g in 0..<A where r[k * A + g] == 0 {
                    r[k * A + g] = f.out(y0 + (Float(k) + 0.5) * Relief.dy, ((Float(g) + 0.5) / Float(A) - 0.5) * 2 * .pi)
                }
            }
        }
        func at(_ y: Float, _ a: Float) -> Float {
            let A = Relief.A, u = clampf((y - y0) / Relief.dy - 0.5, 0, Float(rows) - 1.01),
                w = (a / (2 * .pi) + 0.5) * Float(A) - 0.5 + Float(A), k = Int(u), g = Int(w), x = w - Float(g), v = u - Float(k)
            func q(_ k: Int, _ g: Int) -> Float { r[k * A + g % A] }
            return mix(mix(q(k, g), q(k, g + 1), x), mix(q(k + 1, g), q(k + 1, g + 1), x), v)
        }
    }

    // Tuck the rim under the rolled edge. Out on the shoulder it folds down instead of bunching up at the throat.
    private static func tuck(_ s: inout Cast.Soup, _ g: Sheet, _ f: Fit, _ l: Int, padded: Bool, _ weight: (Float) -> Float) -> [Float] {
        let C = g.cols - 1, step = 1 << l, neck = UInt32(f.k.at("Neck")), spine = UInt32(f.k.at("Spine2"))
        var hidden = [Bool](repeating: false, count: s.v.count)
        var rim: [(Int, V3, Float)] = []
        var collar = [Float](repeating: 0, count: C + 1)
        for x in s.v.indices {
            let v = s.v[x], kind = v.aux >> 28
            if kind != 0 && kind != 4 || v.py < f.neckY - 0.17 || v.py > f.neckY + 0.13 { continue }
            let z = v.pz - f.zc(v.py), r = simd_length(V2(v.px, z)), a = atan2(v.px, z)
            let t = (a / (2 * .pi) + 0.5) * Float(C), j = min(Int(t) / step * step, C - step)
            func at(_ i: Int) -> V2 {
                let k = i * g.cols + j
                func value(_ p: V3) -> V2 { V2(simd_length(V2(p.x, p.z - f.zc(p.y))), p.y) }
                return mix2(value(g.p[k]), value(g.p[k + step]), (t - Float(j)) / Float(step))
            }
            let top = at(3), hem = at(g.rows - 1)
            let high = top.y, low = hem.y, outside = max(r - hem.x, low - v.py)
            if low - v.py >= 0.040 { continue }
            var limit = top.x
            for i in stride(from: 4, to: g.rows - 1, by: step) {
                let q = at(i)
                if q.y >= v.py { limit = max(limit, q.x) }
            }
            // Deep quilted folds under the loop can reappear below its lip after pressing.
            hidden[x] = min(v.py - low, high - v.py) > 0.010 && limit - r > 0.006 && !(padded && kind == 4)
            let blend = smooth(0.040, 0, low - v.py) * smooth(0.092, 0.052, outside)
            let lip = smooth(top.x, max(top.x + 0.010, hem.x - (l == 2 ? 0.026 : 0.007)), r)
            // Leave room for the chords across the lower fold on coarse meshes.
            let under = low - (l == 2 ? 0.026 : 0.015)
            let y = min(v.py, mix(high - (l == 2 ? 0.047 : 0.014), under, lip))
            let inset = mix(max(top.x, limit - 0.004), r, smooth(low + 0.003, under, y))
            let radius = min(r, inset, mix(r, hem.x - 0.004, smooth(0.040, 0, outside)))
            if blend == 0 && y == v.py { continue }
            rim.append((x, f.at(a, radius, y), blend))
            if y >= low - 0.010 && r <= hem.x + 0.015 {
                for c in j...(j + step) { collar[c] = max(collar[c], radius) }
            }
        }
        // Keep vertex numbers stable for straps and loose cloth.
        var cut = Set<Int>()
        func trim(_ indices: inout [UInt32]) {
            var end = 0
            for i in stride(from: 0, to: indices.count, by: 3) {
                if hidden[Int(indices[i])] && hidden[Int(indices[i + 1])] && hidden[Int(indices[i + 2])] {
                    for j in 0..<3 { cut.insert(Int(indices[i + j])) }
                    continue
                }
                for j in 0..<3 { indices[end + j] = indices[i + j] }
                end += 3
            }
            indices.removeLast(indices.count - end)
        }
        trim(&s.o)
        trim(&s.c)
        for (x, p, blend) in rim {
            // Shade the cut edge like the other hidden cuts in Cast.soup.
            if cut.contains(x) { s.v[x].aux = (s.v[x].aux & 0xff00ffff) | (153 << 16) }
            s.v[x].px = p.x
            s.v[x].py = p.y
            s.v[x].pz = p.z
            if blend == 0 { continue }
            let h = weight(p.y)
            var w = [neck: h * blend, spine: (1 - h) * blend]
            for j in 0..<4 {
                let b = x * 8 + j
                w[UInt32(s.sk[b]), default: 0] += Float(s.sk[b + 4]) / 255 * (1 - blend)
            }
            let pair = Fit.pack(w)
            for j in 0..<4 {
                s.sk[x * 8 + j] = UInt8(truncatingIfNeeded: pair.0 >> (8 * j))
                s.sk[x * 8 + j + 4] = UInt8(truncatingIfNeeded: pair.1 >> (8 * j))
            }
        }
        collar[0] = max(collar[0], collar[C])
        return collar
    }

    /// A scarf winds over the collar in overlapping folds. Its ends hang loose, pass through a loop or tie in a knot.
    private static func scarf(
        _ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel, _ f: Fit, _ ph: Float, _ throat: inout Neck
    ) {
        let neck = f.neckY, nb = UInt32(k.at("Neck")), sb = UInt32(k.at("Spine2")), knit = o.weave == 3,
            me = w.name.prefix { $0 != "~" } == "zelie"
        var map = Relief(s, f)
        var q = RNG(Hair.seed(w.name) &+ 4242)
        let hand: Float = me || q.chance(0.5) ? 1 : -1, pick = q.f(), way = me ? 0 : (pick < 0.40 ? 0 : (pick < 0.75 ? 1 : 2)),
            wraps: Float = way == 0 ? (me ? 2.3 : q.r(1.9, 2.7)) : (way == 1 ? 1.9 : 1.5),
            T: Float = (knit ? 0.028 : 0.021) * (way == 2 ? 0.80 : 1) * q.r(0.92, 1.12),
            loose: Float = (way == 0 ? (me ? 0.8 : q.r(0.2, 1)) : 0.1), a0: Float = way == 0 ? 0 : hand * q.r(0.08, 0.34)
        func turn(_ a: Float) -> Float {
            var x = (a - a0).truncatingRemainder(dividingBy: 2 * .pi)
            if x > .pi { x -= 2 * .pi }
            if x < -.pi { x += 2 * .pi }
            return x
        }
        func dip(_ a: Float) -> Float { way == 0 ? 0 : exp(-pow(turn(a) / 0.62, 2)) }
        // for every direction: the upper edge near the skin, the lower one where the shoulder or the chest carries it
        let C = 64, N = 22, ang = (0...C).map { Float($0) / Float(C) * 2 * .pi + .pi }
        func crest(_ a: Float) -> Float {
            let u = Int(((a / (2 * .pi) + 0.5).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * Float(Relief.A))
            return (-3...3).map { map.rim[(u + $0 + Relief.A) % Relief.A] }.max()!
        }
        var
            hi = ang.map { a in
                neck + 0.058 - (0.020 + 0.008 * loose) * (0.5 + 0.5 * cos(a)) + 0.0035 * wave(a.remainder(dividingBy: 2 * .pi) * 2 + ph, 1)
                    - 0.030 * dip(a)
            },
            lo = ang.indices.map { j -> Float in
                let a = ang[j], R = f.neckR(a) + 0.040
                var low = neck - mix(0.004, 0.026 + 0.036 * loose, 0.5 + 0.5 * cos(a)) - 0.030 * dip(a)
                var y = hi[j] - 0.024
                low = min(low, max(crest(a) - 0.024, neck - 0.060))
                while y > low && map.at(y, a) < R { y -= 0.003 }
                return y
            }
        for j in ang.indices { hi[j] = max(hi[j], min(crest(ang[j]) + 0.009, neck + 0.088)) }  // no collar looks out over it
        var jaw = [Float](repeating: 9, count: C + 1)
        for v in s.v where v.aux >> 28 == Cast.Kind.face.rawValue && v.py > neck + 0.005 && v.py < neck + 0.13 {
            let z = v.pz - f.zc(v.py), a = atan2(v.px, z), m = simd_length(V2(v.px, z))
            if abs(a) >= 2.4 || m < throat.at(a).r + 0.010 || Geo.normal(v.n).y > -0.10 { continue }
            let t = Int((((a - .pi) / (2 * .pi) + 2).truncatingRemainder(dividingBy: 1) * Float(C)).rounded())
            for d in -2...2 {
                let j = (t + d + C) % C
                jaw[j] = min(jaw[j], mix(max(v.py - 0.010, neck + 0.012), neck + 0.088, smooth(1.6, 2.4, abs(a))))
            }
        }
        jaw[C] = jaw[0]
        // and it stays under the jaw, or it comes out through the cheeks
        for j in ang.indices {
            hi[j] = min(hi[j], jaw[j])
            lo[j] = min(lo[j], hi[j] - 0.022)
        }
        func round1(_ a: inout [Float], _ n: Int) {
            for _ in 0..<n {
                let b = a
                for j in 0..<C { a[j] = (b[(j + C - 1) % C] + b[j] * 2 + b[(j + 1) % C]) / 4 }
                a[C] = a[0]
            }
        }
        // Carry a low point under the jaw into the neighbouring folds. Limit the rise before
        // rounding so a single sample cannot cut a vertical wall through the whole wrap.
        func limitRise(_ a: inout [Float], _ rise: Float) {
            for j in 1...(2 * C) { a[j % C] = min(a[j % C], a[(j - 1) % C] + rise) }
            for j in (0..<(2 * C)).reversed() { a[j % C] = min(a[j % C], a[(j + 1) % C] + rise) }
            a[C] = a[0]
        }
        limitRise(&hi, 0.004)
        round1(&hi, 8)
        round1(&lo, 8)
        for j in ang.indices { hi[j] = min(hi[j], jaw[j]) }
        limitRise(&hi, 0.004)
        for j in ang.indices {
            let side = smooth(0.58, 0.93, abs(sin(ang[j])))
            lo[j] = min(lo[j] + 0.009 * side, hi[j] - 0.026)
        }
        // Set the drape from the neck and the shoulder. The collar has yet to be folded under it.
        func Rn0(_ a: Float) -> Float { throat.at(a).r + 0.0035 }
        var lies = [Float](repeating: 0, count: (N + 1) * (C + 1))
        for i in 0...N {
            let h = Float(i) / Float(N)
            for j in 0...C {
                let a = ang[j], rn = Rn0(a)
                let foot = max(rn + T, min(map.at(lo[j], a), f.neckR(a) + 1.6 * T))
                lies[i * (C + 1) + j] = mix(rn, foot, smooth(0, 1, h))
            }
        }
        // round the corner of a shoulder it runs in a wide bow, not to a point
        for i in 0...N {
            let w = lies
            for j in 0..<C { lies[i * (C + 1) + j] = (-2...2).map { w[i * (C + 1) + (j + $0 + C) % C] }.max()! }
            lies[i * (C + 1) + C] = lies[i * (C + 1)]
        }
        // it runs over the shoulder in one curve: following every seam it stuck out in points
        for i in 0...N {
            for _ in 0..<12 {
                let b = lies
                for j in 0..<C {
                    let o = i * (C + 1)
                    lies[o + j] = (b[o + (j + C - 1) % C] + b[o + j] * 2 + b[o + (j + 1) % C]) / 4
                }
                lies[i * (C + 1) + C] = lies[i * (C + 1)]
            }
        }
        let j0 = Int((a0 / (2 * .pi) + 0.5) * Float(C) + 0.5) % C, yb = lo[j0], size: Float = mix(0.80, 1.15, o.len),
            wd: Float = (knit ? 0.094 : 0.086) * q.r(0.92, 1.12), two = o.open > 0.3 || q.chance(0.4)
        // the ends come out from under the loop: there it stands off by the thickness of an end, and nothing cuts through anything
        let ends: [Float] = way == 0 ? (two && !me ? [hand * 0.34, -hand * 0.42] : [hand * 0.34]) : [a0 - hand * 0.10, a0 + hand * 0.12]
        let pair = way == 0 && ends.count == 2
        func cover(_ a: Float) -> Float {
            if pair {
                let x = (a + hand * 0.04).remainder(dividingBy: 2 * .pi) / 0.74
                return exp(-x * x * x * x) * (knit ? 0.016 : 0.013)
            }
            return ends.map { e in
                var x = (a - e).remainder(dividingBy: 2 * .pi)
                x /= 0.30
                return exp(-x * x * x * x)
            }.max()! * (knit ? 0.016 : 0.013)
        }
        var g = Sheet(rows: N + 4, cols: C + 1, loop: false)
        let pitch: Float = 0.075 / wraps
        var bases: [Float] = []
        var falls = ang.indices.map { j -> Float in
            let a = ang[j], far = max(lies[(N - 3) * (C + 1) + j] + T * 0.7, Rn0(a)), want = 0.55 * max(far - Rn0(a) - 0.030, 0)
            var e: Float = 0
            while e < want, map.at(lo[j] - e - 0.003, a) < far - T * 0.7 + 0.004 { e += 0.0015 }
            return e
        }
        func weight(_ y: Float) -> Float { mix(0.05, 0.78, smooth(neck - 0.004, neck + 0.062, y)) }
        round1(&falls, 6)
        for i in 0..<(N + 4) {
            var ys: [Float] = [], Rs: [Float] = [], cs: [Float] = [], down = [Float](repeating: 0, count: C + 1)
            let h: Float = i < 3 ? 0 : (i == N + 3 ? 1 : 0.5 - 0.5 * cos(.pi * Float(i - 3) / Float(N - 1)))
            for j in 0...C {
                // inside it lies against this very neck, not beside it
                let a = ang[j], Rn = Rn0(a), inside: Float = i < 3 ? [0.075, 0.040, 0.012][i] : (i == 3 ? 0.0008 : 0),
                    y = mix(hi[j], lo[j], h) - inside, own = Rn - 0.002
                // where it is drawn together the folds run into the knot
                let env = pow(max(1 - pow(abs(2 * h - 1), 2.6), 0), 0.5), x = h * wraps + hand * ang[j] / (2 * .pi) + 0.13,
                    c = x - x.rounded(.down), roll = smooth(0, 0.80, c) * smooth(1, 0.76, c), away = Float(j) / Float(C) * 2 * .pi,
                    pleat =
                        sin(2 * .pi * (c * (knit ? 1.6 : 2.6) + 0.22 * wave(sin(away) * 2.2 + ph, 1.5) + 0.3)) * (knit ? 0.0028 : 0.0046)
                        * smooth(0, 0.15, c) * smooth(1, 0.85, c)
                        * (0.65 + 0.5 * wave(cos(away) * 2.6 + ph * 1.7, 0.4)) + 0.0050 * dip(a) * sin(h * 19 + abs(turn(a)) * 5 + ph)
                let
                    base =
                        i < 3
                        ? own
                        : (i == 3 ? own + 0.0030 : max(Rn, lies[Int((h * Float(N)).rounded()) * (C + 1) + j])) + cover(a)
                            * smooth(0.30, 0.70, h),
                    R =
                        base
                        + (i < 4
                            ? 0
                            : T * env * (0.50 + 0.62 * roll + 0.16 * dip(a)) + pleat * env + 0.0030 * env
                                * wave(sin(away) * 3 + ph, h * 2.2)) - (i == N + 3 ? 0.013 : 0)
                // The upper edge rolls outwards and down. The lower one drops until the shoulder carries it.
                if i > 3 { down[j] = 0.45 * max(R - Rn - 0.008, 0) * smooth(0.50, 0, h) + falls[j] * smooth(0.20, 0.80, h) }
                ys.append(y)
                Rs.append(R)
                cs.append(c)
                bases.append(base)
            }
            round1(&down, 3)
            for j in 0...C {
                let a = ang[j], y = ys[j] - down[j], R = Rs[j], c = cs[j]
                // The roll at the nape follows the widening neck up to the hairline.
                let roll = 0.009 * smooth(-0.3, -0.95, cos(a)) * smooth(1, 4, Float(i)) * smooth(10, 4, Float(i))
                g.p.append(f.at(a, R + roll, i == N + 3 ? y - 0.004 : y))
                g.uv.append(V2(h * 0.075 + hand * a / (2 * .pi) * pitch, a * 0.085))
                g.ao.append(
                    i < 3
                        ? 0.30 + 0.14 * Float(i)
                        : (i == N + 3 ? 0.35 : mix(0.42, 1, smooth(0, 0.40, c) * smooth(1, 0.93, c)) * mix(0.6, 1, smooth(1, 0.86, h))))
                g.sk.append(mixIn((sb, 255), nb, weight(g.p.last!.y)))
            }
        }
        let pressed = tuck(&s, g, f, l, padded: w.outfit.contains { $0.kind == .puffer }, weight)
        map = Relief(s, f, pressed: true)
        // A pressed seam can still stand proud of its neighbours after smoothing.
        for i in 0..<(N + 4) {
            let m = i * (C + 1)
            var inset = [Float](repeating: 0, count: C + 1)
            for j in 0..<C where i > 3 {
                let x = m + j, a = ang[j], y = g.p[x].y
                let cap = max(pressed[j], Rn0(a)) + 0.004
                let base = max(bases[x], min(cap, map.at(y, a) + 0.002))
                inset[j] = bases[x] - base
            }
            // Spread the extra room along the fold, keeping the full clearance at the seam.
            limitRise(&inset, 0.003)
            for j in 0..<C { g.p[m + j] -= V3(sin(ang[j]), 0, cos(ang[j])) * inset[j] }
            g.p[m + C] = g.p[m]
            g.sk[m + C] = g.sk[m]
        }
        for j in 0..<C {
            let x = (j + C / 2) % C
            throat.edge[x] = g.p[3 * (C + 1) + j].y
            throat.reach[x] = bases[12 * (C + 1) + j]
        }
        var out: [V3] = []
        for i in 0..<(N + 4) {
            for j in 0...C { out.append(i < 3 ? V3(-sin(ang[j]), 0, -cos(ang[j])) : V3(sin(ang[j]), 0.2, cos(ang[j]))) }
        }
        let first = UInt32(s.v.count)
        emit(g, l, &s, col: o.col, weave: o.weave, like: out)
        // Close the underside where the shoulder slopes away from the last fold.
        if l < 2 {
            let cols = UInt32(C / (1 << l) + 1), last = UInt32(s.v.count) - cols
            for j in 0..<(cols - 1) {
                let a = last + j, b = first + j
                s.o += [a, b, a + 1, a + 1, b, b + 1]
            }
        }

        map.fill()
        /// one end: gathered where it comes out, spreading further down, a flat tube of cloth with soft folds along it
        let fringe = knit || q.chance(0.5)
        func hang(_ a1: Float, _ y1: Float, _ len: Float, _ wd: Float, _ drift: Float, _ lift: Float, _ seed: Float) {
            let n = 20, m = pair ? 24 : 20
            var B: [[Float]] = [], t = Sheet(rows: n, cols: m, loop: true), like: [V3] = []
            func side(_ j: Int) -> Float {
                let c = cos(Float(j) / Float(m) * 2 * .pi)
                return (c < 0 ? -1 : 1) * pow(abs(c), 0.8) * 0.5
            }
            // Across a pair of loose ends the hem can rise several centimetres.
            // Start each column inside that fold and let it fall away below the lip.
            func lip(_ x: Float) -> V3 {
                let mid = (N + 2) * g.cols + C / 2, step = 1 << l
                var j = mid - C / 4
                while j < mid + C / 4 - step && g.p[j + step].x < x { j += step }
                let a = g.p[j], b = g.p[j + step]
                return mix3(a, b, clampf((x - a.x) / max(0.0001, b.x - a.x), 0, 1))
            }
            // Keep a sample close to the lip even when only every fourth row survives.
            func along(_ i: Int) -> Float {
                let u = Float(i) / Float(n - 1)
                return pair && l == 2 ? u * mix(0.55, 1, u) : u
            }
            func place(_ i: Int, _ v: Float) -> (Float, Float) {
                let u = along(i), y = y1 - u * len,
                    x = sin(a1) * 0.10 + drift * u + 0.004 * wave(u * 4 + seed, 1) + v * wd * mix(0.50, 1, smooth(0, 0.42, u))
                if pair {
                    let gather = smooth(0.42, 0, u)
                    let centre = x - sin(a1) * 0.060 * gather * (1 - v * (a1 > 0 ? 2 : -2))
                    let rise = max(0, lip(centre).y + 0.012 - y1)
                    return (y + rise * gather, centre)
                }
                return (y, x)
            }
            for i in 0..<n {
                var row: [Float] = []
                for c in 0..<9 {
                    let (y, x) = place(i, Float(c) / 8 - 0.5), z0 = f.zc(y)
                    var a = a1
                    for _ in 0..<3 { a = asin(clampf(x / max(map.at(y, a), 0.05), -0.95, 0.95)) }
                    row.append(z0 + cos(a) * map.at(y, a))
                }
                for _ in 0..<2 {
                    let b = row
                    for c in 0..<9 { row[c] = max(b[c], (b[max(c - 1, 0)] + b[min(c + 1, 8)]) / 2) }
                }
                if let p = B.last { for c in 0..<9 { row[c] = max(row[c], p[c] - 0.007) } }
                B.append(row)
            }
            for _ in 0..<2 {
                let b = B
                for i in 1..<(n - 1) { for c in 0..<9 { B[i][c] = max(b[i][c], (b[i - 1][c] + b[i + 1][c]) / 2) } }
            }
            for i in 0..<n {
                let u = along(i)
                for j in 0..<m {
                    let v = side(j), top = Float(j) / Float(m) < 0.5, edge = (1 - pow(abs(2 * v), 4)).squareRoot(), (y, x) = place(i, v),
                        c = (v + 0.5) * 8, c0 = min(Int(c), 7), under = mix(B[i][c0], B[i][c0 + 1], c - Float(c0)),
                        fold =
                            (0.5 + 0.5 * sin(v * mix(17, 11, u) + seed + 1.4 * wave(u * 2.5 + seed, 0)))
                            * mix(0.0100, 0.0050, smooth(0, 0.5, u)) * smooth(0.06, 0.20, u) * (knit ? 0.8 : 1)
                    var z =
                        under + 0.0025 + lift
                        + (top
                            ? (0.0045 + (knit ? 0.0035 : 0) + 0.007 * smooth(0.08, 0.18, u) * smooth(0.40, 0.18, u)) * edge + fold * edge
                            : 0)
                    if pair {
                        let edge = lip(x), drop = edge.y - y
                        let tucked = edge.z - 0.014 + 0.6 * drop
                        // The longest chords need extra room over the chest, below the fold.
                        let chest: Float = l == 2 ? 0.004 + 0.018 * smooth(0.08, 0.28, u) : 0.004
                        let clearance = (a1 > 0 ? 0.010 : 0.004) * smooth(0.42, 0, u) + chest * smooth(0.72, 0.36, u)
                        z += mix(min(tucked - under, 0), clearance, smooth(0, 0.018, drop))
                    }
                    t.p.append(V3(x, y, z))
                    t.uv.append(V2(v * wd * 1.7 + (top ? 0 : 0.4), y))
                    t.ao.append(top ? mix(0.62, 1, smooth(0, 0.5, fold / 0.006)) * mix(0.55, 1, smooth(0, 0.16, u)) : 0.4)
                    t.sk.append(f.bind(V3(x, y, under)))
                    like.append(V3(v * 1.2, 0, top ? 1 : -1))
                }
            }
            emit(t, l, &s, col: o.col, weave: o.weave, like: like)
            if l > 0 { return }
            for j in 0..<(fringe ? 15 : 0) {
                let v = Float(j) / 14 - 0.5, c = (0..<(m / 2 + 1)).min { abs(side($0) - v * 0.96) < abs(side($1) - v * 0.96) }!,
                    at = (n - 1) * m + c, p = V3(t.p[at].x + (v * 0.96 - side(c)) * wd, t.p[at].y + 0.004, t.p[at].z - 0.003),
                    e = p + V3(0.004 * sin(Float(j) * 2.1 + seed), -0.030 - 0.007 * abs(sin(Float(j) * 1.7)), 0.002), own = t.sk[at]
                emit(
                    tube(
                        [p, (p + e) / 2 + V3(0.001, 0, 0.001), e], [V3(0, 0, 1), V3(0, 0, 1), V3(0, 0, 1)], { 0.0024 - 0.0008 * $0 },
                        { 0.0024 - 0.0008 * $0 }, 5, sk: { _ in own }), 0, &s, col: o.col * 0.92, weave: 10)
            }
        }
        switch way {
        case 0:
            hang(hand * 0.34, lo[Int((hand * 0.34 / (2 * .pi) + 0.5) * Float(C) + 0.5) % C] + 0.036, 0.325 * size, wd, hand * 0.006, 0, ph)
            if two && !me {
                hang(
                    -hand * 0.42, lo[Int((-hand * 0.42 / (2 * .pi) + 0.5) * Float(C) + 0.5) % C] + 0.036, 0.255 * size, wd * 0.95,
                    -hand * 0.010, 0, ph + 2)
            }
        default:
            let tied = way == 2, len: Float = tied ? 0.20 : 0.29
            hang(a0 - hand * 0.10, yb + 0.024, len * size, wd * (tied ? 0.82 : 0.95), -hand * (tied ? 0.045 : 0.020), 0, ph)
            hang(
                a0 + hand * 0.12, yb + 0.024, len * size * q.r(0.78, 0.94), wd * (tied ? 0.82 : 0.95), hand * (tied ? 0.040 : 0.012), 0.010,
                ph + 2)
            // the place where it is held together: a tight roll of the same cloth across both ends
            let y = yb + 0.016, R = max(map.at(y, a0), lies[(N - 3) * (C + 1) + j0] + cover(a0)) + T * 0.72,
                r = tied ? V3(0.031, 0.021, 0.016) : V3(0.037, 0.021, 0.022),
                rot = simd_quatf(angle: a0, axis: V3(0, 1, 0)) * simd_quatf(angle: hand * (tied ? 0.5 : 0.22), axis: V3(0, 0, 1))
            var b = blob(f.at(a0, R, y), r * (knit ? 1.15 : 1), n: 2.5, seg: 24, rot: rot, sk: Fit.pack([nb: 0.25, sb: 0.75]))
            let mid = f.at(a0, R, y)
            for i in b.p.indices {
                let v = rot.inverse.act(b.p[i] - mid), e = sin(v.y * 330 + v.x * 40 + ph) * 0.5 + 0.5
                b.p[i] = mid + rot.act(v * (0.80 + 0.32 * e))
                b.ao[i] = mix(0.55, 1, e) * mix(0.6, 1, smooth(-0.8, 0.3, v.y / r.y))
                b.uv[i] = V2(v.y * 1.6, v.x)
            }
            emit(b, l, &s, col: o.col, weave: o.weave)
        }
    }

    /// a hood lying on the back and shoulders
    private static func hood(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel, _ f: Fit, _ throat: Neck) {
        let neck = f.neckY, over: Float = w.outfit.contains { $0.over } ? 0.016 : 0.004, n = 44,
            key: [V2] = [
                V2(0.000, 0.02), V2(0.010, 0.30), V2(0.030, 0.36), V2(0.055, 0.22), V2(0.070, -0.10), V2(0.070, -0.50), V2(0.056, -0.85),
                V2(0.024, -1.0), V2(0.000, -0.98)
            ],
            M = 17, ph = Float(Hair.seed(w.name) % 97)
        var prof: [V2] = []
        for i in 0..<M {
            let t = Float(i) / Float(M - 1) * Float(key.count - 1), a = min(Int(t), key.count - 2), u = t - Float(a), q = key[a],
                r = key[a + 1], m0: V2 = (r - key[max(a - 1, 0)]) * 0.5, m1: V2 = (key[min(a + 2, key.count - 1)] - q) * 0.5, u2 = u * u,
                u3 = u2 * u
            let h0: Float = 2 * u3 - 3 * u2 + 1, h1: Float = u3 - 2 * u2 + u, h2: Float = 3 * u2 - 2 * u3, h3: Float = u3 - u2
            var v: V2 = q * h0
            v += m0 * h1
            v += r * h2
            v += m1 * h3
            prof.append(v)
        }
        var g = Sheet(rows: M, cols: n + 1, loop: false)
        // Hair.Ground samples the dressed shoulders. Under loose hair the roll lies down
        // against the jumper, leaving a slope for the hair instead of a high pocket.
        let flat = [.bob, .long, .wavy, .curly, .locs, .tail].contains(w.style)
        // Only the back hangs vertically. Across the shoulders, turn the lower part of the hood back under the roll.
        for (i, q) in prof.enumerated() {
            let t = Float(i) / Float(M - 1), outer: Float = smooth(0.25, 0.5, t) * smooth(1, 0.8, t),
                inner: Float = smooth(0, 0.25, t) * smooth(1, 0.85, t)
            for j in 0...n {
                let u = Float(j) / Float(n), a: Float = mix(0.62, 2 * .pi - 0.62, u), back: Float = 0.5 - 0.5 * cos(a),
                    e: Float = min(u, 1 - u), ends: Float = smooth(0, 0.20, e),
                    size: Float = (0.22 + 0.78 * back * back * back) * mix(0.55, 1, ends), seam = f.seam(a, 0.012) + over
                let y0 = flat ? min(seam, neck + 0.034) : seam
                let turn: Float = 6.283 * (t * 2.6 - 1.5 * back) + 0.8 * sin(a * 2 + ph),
                    hangs: Float = 0.0075 * sin(turn) * outer * smooth(0.12, 0.6, back),
                    crease: Float = 0.0040 * wave(a * 7 + ph, t * 3) * inner
                let tall: Float = q.y > 0 ? (flat ? 0.24 : 0.7 + 0.3 / max(size, 0.4)) : 1,
                    y: Float = y0 + q.y * 0.155 * size * tall + 0.006 * wave(a * 3 + ph, 1) * outer, near: Float = f.neckR(a) + 0.012,
                    body: Float = y > y0 ? near : max(f.out(y, a), near)
                let shoulder = abs(f.limb[sin(a) > 0 ? 0 : 1].s.x)
                let rear = smooth(0.25, 0.90, -cos(a))
                let contact = min(body, mix(near, shoulder, 0.14))
                let seat = mix(contact, body, rear)
                let depth = mix(0.35, size, rear)
                let ease = over * mix(0.4, 1, ends) * mix(0.55, 1, rear)
                let loft: Float = flat ? 0.38 : 1
                let radius = seat + ease + q.x * depth * loft + (hangs + crease) * mix(0.5, 1, rear) * loft
                // Follow the shoulder up to the chosen radius instead of following the arm out to the chosen height.
                var low = y, high = max(y, y0)
                if radius < body + ease {
                    for _ in 0..<6 {
                        let h = (low + high) / 2
                        if f.out(h, a) + ease > radius { low = h } else { high = h }
                    }
                }
                let run = smooth(0, 0.10, e)
                let tip = f.at(a, min(f.out(y0 - 0.030, a), near + ease) - 0.005, y0 - 0.030)
                g.p.append(mix3(tip, f.at(a, radius, low), run))
                g.uv.append(V2(a * 0.09, t * 0.24))
                g.ao.append((t < 0.2 ? 0.5 : 1) * (1 - 0.35 * clampf(-hangs / 0.006, 0, 1)))
                g.sk.append(f.bind(f.at(a, seat, min(low, y0 - 0.03))))
            }
        }
        // Round the contact line across changes of slope, keeping the two ends sewn in.
        for _ in 0..<4 {
            let p = g.p
            for i in 0..<M {
                for j in 1..<n {
                    let x = i * g.cols + j
                    g.p[x] = (p[x - 1] + 2 * p[x] + p[x + 1]) / 4
                }
            }
        }
        if l < 2 {
            var lining = Sheet(rows: 2, cols: n + 1, loop: false)
            for i in 0...1 {
                for j in 0...n {
                    let a = g.uv[j].x / 0.09, p = g.p[j]
                    let edge = f.at(a, throat.at(a).r + 0.001, p.y - 0.042)
                    lining.p.append(i == 0 ? p : edge)
                    lining.sk.append(g.sk[j])
                    lining.uv.append(V2(g.uv[j].x, Float(i) * -0.045))
                    lining.ao.append(0.35)
                }
            }
            emit(lining, l, &s, col: o.col, weave: o.weave, flip: true)
            // Carry the hood fabric behind the top of the zip.
            if w.outfit.contains(where: { $0.kind == .jacket && $0.open == 0 }) {
                var front = Sheet(rows: 2, cols: 13, loop: false)
                for i in 0...1 {
                    for j in -6...6 {
                        let a = Float(j) * 0.14, t = Float(i)
                        let p = f.at(a, throat.at(a).r + 0.014 + 0.010 * t, neck + 0.018 - 0.054 * t)
                        front.p.append(p)
                        front.sk.append(mixIn((UInt32(k.at("Spine2")), 255), UInt32(k.at("Neck")), 0.35 * (1 - t)))
                        front.uv.append(V2(a * 0.09, t * 0.054))
                    }
                }
                emit(front, l, &s, col: o.col, weave: o.weave)
            }
        }
        emit(g, l, &s, col: o.col, weave: o.weave, both: l == 0)
        let thick = o.weave == 4 || o.open > 0.5, c = (0...n).map { g.p[4 * (n + 1) + $0] }, r0: Float = thick ? 0.002 : 0.0012,
            r1: Float = thick ? 0.011 : 0.0042  // its edge is a hem with a cord in it, on plush a thick roll: no cut sheet
        var t = tube(
            c, c.map { _ in V3(0, 1, 0) }, { r0 + r1 * smooth(0, 0.12, min($0, 1 - $0)) },
            { r0 + r1 * 1.25 * smooth(0, 0.12, min($0, 1 - $0)) }, 9, sk: { _ in (0, 255) },
            wob: { i, j in (thick ? 0.25 : 0.10) * wave(Float(i * 5 + j * 3), Float(j)) })
        for i in t.sk.indices { t.sk[i] = g.sk[4 * (n + 1) + i / 9] }
        emit(t, l, &s, col: thick ? o.col2 : o.col * 0.97, weave: thick ? 11 : o.weave)
    }

    /// how a hat sits: tipped back over the forehead, a beret over one ear as well
    private static func sits(_ k: Wear.Kind) -> simd_quatf {
        k == .beret
            ? simd_quatf(angle: -0.21, axis: V3(0, 0, 1)) * simd_quatf(angle: -0.23, axis: V3(1, 0, 0))
            : simd_quatf(angle: k == .beanie ? -0.20 : -0.17, axis: V3(1, 0, 0))
    }
    /// metres above the rim of whatever this person wears on the head; `q` counts from the middle of the skull. Far below nought without
    /// a hat
    static func under(_ w: Persona, _ q: V3) -> Float {
        guard let h = w.outfit.first(where: { $0.hat }) else { return -9 }
        if h.kind == .helmet { return q.y - brim(atan2(q.x, q.z)) }
        return sits(h.kind).inverse.act(q).y - (h.kind == .beanie ? -0.002 : (h.kind == .beret ? 0.010 : 0.014))
    }
    /// hats are built on this very skull: everything is a direction from its middle and so many millimetres of room
    private static func hat(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let q = Hair.skull(k, w), hb = k.at("Head"), sk = (UInt32(hb), UInt32(255)), g = Hair.Ground(s, q.c, body: false),
            tilt = sits(o.kind), Y = tilt.act(V3(0, 1, 0)), n = 64,
            soft: Float =
                w.style == .afro
                ? 0.010 : ([.curly, .locs].contains(w.style) ? 0.007 : ([.long, .wavy, .bob].contains(w.style) ? 0.003 : 0.001)),
            rim: Float = o.kind == .beanie ? -0.002 : (o.kind == .beret ? 0.010 : 0.014)
        func flat(_ a: Float) -> V3 { tilt.act(V3(sin(a), 0, cos(a))) }
        /// a point over the skull: which way round, how high as an angle, how far off
        func on(_ a: Float, _ e: Float, _ off: Float) -> V3 {
            let u = tilt.act(V3(sin(a) * cos(e), sin(e), cos(a) * cos(e)))
            return q.c + u * (g.radius(u) + off + soft)
        }
        /// the same at a height above the rim instead
        func at(_ a: Float, _ y: Float, _ off: Float) -> V3 {
            let r0 = simd_length(V2(g.radius(flat(a)), 0))
            var e = asin(clampf((rim + y) / r0, -0.9, 0.98))
            for _ in 0..<3 {
                let u = tilt.act(V3(sin(a) * cos(e), sin(e), cos(a) * cos(e)))
                e = asin(clampf((rim + y) / (g.radius(u) + off), -0.9, 0.98))
            }
            return on(a, e, off)
        }
        var m = Sheet(rows: 0, cols: n, loop: true)
        func ring(_ v: Float, _ ao: Float = 1, _ f: (Float) -> V3) {
            for j in 0..<n {
                let a = .pi + Float(j) / Float(n) * 2 * .pi
                m.p.append(f(a))
                m.uv.append(V2(a * 0.09, v))
                m.ao.append(ao)
                m.sk.append(sk)
            }
            m.rows += 1
        }
        let top = g.radius(Y) - rim
        switch o.kind {
        case .beanie:
            ring(-0.006, 0.3) { at($0, 0.006, 0.001) }
            ring(0) { at($0, 0.000, 0.006) }
            ring(0.004) { at($0, 0.001, 0.0105) }
            ring(0.012) { at($0, 0.010, 0.0118) }
            ring(0.030) { at($0, 0.030, 0.0118) }
            ring(0.042) { at($0, 0.042, 0.0108) }
            ring(0.046) { at($0, 0.0455, 0.0085) }
            ring(0.049, 0.55) { at($0, 0.0460, 0.0055) }
            for i in 1...8 {
                let t = Float(i) / 8
                ring(0.049 + t * 0.10) { a in
                    let e0 = Float(0.50), e = mix(e0, 1.569, t), back = 0.5 - 0.5 * cos(a),
                        fold = 0.0022 * wave(a * 5, 3) * smooth(1, 0.5, t) * smooth(0, 0.3, t)
                    return on(
                        a, max(e, e0), 0.0062 + 0.013 * smooth(0.2, 0.75, t) * back * (1 - 0.4 * t) + 0.006 * smooth(0.6, 1, t) + fold)
                }
            }
            emit(m, l, &s, col: o.col, weave: 2, flip: true)
        case .beret:
            // a soft felt disc: it lies close to the skull on one side, is pulled down over the other and falls into a few folds there
            let lean: Float = 1.85
            func hang(_ a: Float) -> Float { smooth(0.32, 1, 0.5 + 0.5 * cos(a - lean)) }
            ring(-0.008, 0.3) { at($0, 0.008, 0.001) }
            ring(0, 0.8) { at($0, 0.0015, 0.0035) }
            ring(0.010) { at($0, 0.012, 0.0045) }
            func edge(_ a: Float) -> V3 {
                let h = hang(a), f = 0.0060 * wave(a * 4 + 1, 2) * h
                return at(a, mix(0.040, 0.006, h), mix(0.0085, 0.036, h) + f)
            }
            ring(0.022) { a in mix3(at(a, 0.014, 0.0060), edge(a), 0.55) - Y * (0.004 * hang(a)) }
            ring(0.040) { a in edge(a) - Y * 0.0045 }
            ring(0.048) { a in edge(a) + flat(a) * 0.0030 }
            ring(0.056) { a in edge(a) + Y * 0.0050 }
            for i in 1...9 {
                let t = Float(i) / 9
                ring(0.056 + t * 0.11) { a in
                    let h = hang(a), E = edge(a) + Y * 0.0050, C = q.c + Y * (rim + top + 0.0085 + soft) + flat(lean) * 0.012,
                        sag = 0.010 * sin(t * .pi) * h,
                        ripple = (0.0075 * wave(a * 4 + 1 + t * 1.5, t * 2) - 0.004) * h * smooth(1, 0.15, t) + 0.0018 * wave(a * 3, t * 4)
                    var p = mix3(E, C, t) + Y * (sag * -0.2 + ripple + 0.006 * sin(t * .pi) * (1 - h))
                    let v = p - q.c, r = simd_length(v), u = v / r, need = g.radius(u) + 0.0065 + soft
                    if r < need { p = q.c + u * need }
                    return p
                }
            }
            emit(m, l, &s, col: o.col, weave: o.weave, flip: true)
            let C = q.c + Y * (rim + top + 0.0085 + soft) + flat(lean) * 0.012
            if l < 2 {
                emit(
                    tube(
                        [C - Y * 0.002, C + Y * 0.004, C + Y * 0.0085 + flat(2) * 0.0015], Array(repeating: V3(0, 0, 1), count: 3),
                        { _ in 0.0017 }, { _ in 0.0017 }, 6, sk: rigid(hb)), l, &s, col: o.col * 0.9, weave: o.weave)
                var c: [V3] = []
                for j in 0...n { c.append(at(.pi + Float(j) / Float(n) * 2 * .pi, 0.0035, 0.0040)) }
                emit(tube(c, c.map { _ in Y }, { _ in 0.0010 }, { _ in 0.0030 }, 6, sk: rigid(hb)), l, &s, col: o.col * 0.45, weave: 5)
            }
        case .police:
            // a flat cap: a stiff band, a crown that flares over it and stands up in front, a short polished peak
            ring(-0.006, 0.3) { at($0, 0.008, 0.001) }
            ring(0) { at($0, 0, 0.0045) }
            ring(0.006) { at($0, 0.002, 0.0065) }
            let H: Float = max(top + 0.010, 0.080)
            func side(_ a: Float, _ h: Float, _ out: Float) -> V3 {
                let b = at(a, 0.004, 0.0065)
                return b + Y * h + flat(a) * out
            }
            func front(_ a: Float) -> Float { pow(0.5 + 0.5 * cos(a), 1.5) }
            ring(0.020) { side($0, 0.018, -0.0010) }
            ring(0.036) { side($0, 0.036, -0.0015) }
            ring(0.040, 0.8) { side($0, 0.0385, -0.0005) }
            ring(0.055) { a in side(a, mix(0.050, 0.060, front(a)), 0.010) }
            ring(0.070) { a in side(a, mix(0.060, 0.080, front(a)), 0.0185) }
            ring(0.076) { a in side(a, mix(0.066, 0.088, front(a)), 0.0195) }
            ring(0.080) { a in side(a, mix(0.071, 0.093, front(a)), 0.0170) }
            for i in 1...5 {
                let t = Float(i) / 5
                ring(0.08 + t * 0.10) { a in
                    mix3(side(a, mix(0.071, 0.093, front(a)), 0.0170), q.c + Y * (rim + H + 0.004), t) + Y * (0.006 * sin(t * .pi))
                }
            }
            emit(m, l, &s, col: o.col, weave: o.weave, flip: true)
            if l < 2 {
                for (h, r, c) in [(Float(0.0385), Float(0.0011), V3(0.40, 0.41, 0.43)), (0.004, 0.0011, V3(0.010, 0.012, 0.018))] {
                    var L: [V3] = []
                    for j in 0...n { L.append(side(.pi + Float(j) / Float(n) * 2 * .pi, h, 0.0004)) }
                    emit(tube(L, L.map { _ in Y }, { _ in r }, { _ in r }, 5, sk: rigid(hb)), l, &s, col: c, weave: 0, kind: .hard)
                }
                let B = side(0, 0.062, 0.0125), back = simd_quatf(from: V3(0, 0, 1), to: simd_normalize(flat(0) + Y * -0.30))
                emit(
                    blob(B, V3(0.0135, 0.0160, 0.0028), n: 2.2, seg: 14, rot: back, sk: sk), l, &s, col: V3(0.62, 0.63, 0.65), weave: 1,
                    kind: .hard)
                emit(
                    blob(B + flat(0) * 0.0022, V3(0.0070, 0.0088, 0.0022), n: 2, seg: 10, rot: back, sk: sk), l, &s,
                    col: V3(0.03, 0.06, 0.28), weave: 0, kind: .hard)
            }
            peak(0.046, 0.62, 0.0022, V3(0.008, 0.008, 0.010), 4, .hard)
        default:
            // six panels and a button; the two in front stand up a little
            func crown(_ a: Float, _ t: Float) -> V3 {
                let e0 = asin(clampf((rim + 0.004) / 0.10, -0.5, 0.9)), f = pow(max(cos(a), 0), 1.2)
                return on(a, mix(e0, 1.5695, t), 0.0062 + 0.011 * f * sin(min(t * 1.35, 1) * .pi) + 0.0015 * sin(t * .pi))
            }
            ring(-0.010, 0.3) { at($0, 0.012, 0.0008) }
            ring(-0.002, 0.5) { at($0, 0.0005, 0.0018) }
            ring(0) { at($0, 0.000, 0.0050) }
            ring(0.004) { crown($0, 0) }
            for i in 1...11 {
                let t = Float(i) / 11
                ring(0.004 + t * 0.14) { crown($0, t) }
            }
            emit(m, l, &s, col: o.col, weave: o.weave, flip: true)
            if l < 2 {
                for i in 0..<6 {
                    let a = Float(i) / 6 * 2 * .pi
                    var c: [V3] = []
                    for j in 0...12 { c.append(crown(a, Float(j) / 12.3) - tilt.act(V3(sin(a), 0.4, cos(a))) * 0.0003) }
                    emit(
                        tube(c, c.map { simd_normalize($0 - q.c) }, { _ in 0.0011 }, { _ in 0.0011 }, 5, sk: rigid(hb)), l, &s,
                        col: o.col * 0.70, weave: o.weave)
                }
                emit(
                    blob(crown(0, 1) + Y * 0.0008, V3(0.0062, 0.0034, 0.0062), n: 2, seg: 10, sk: sk), l, &s, col: o.col * 0.85,
                    weave: o.weave)
                var c: [V3] = []
                for j in 0...n { c.append(at(.pi + Float(j) / Float(n) * 2 * .pi, 0.013, 0.0066)) }
                if l == 0 {
                    emit(
                        tube(c, c.map { _ in Y }, { _ in 0.0006 }, { _ in 0.0006 }, 4, sk: rigid(hb)), l, &s, col: o.col * 1.5 + 0.01,
                        weave: 0)
                }
            }
            peak(0.070, 0.24, 0.0030, o.col * 0.96, o.weave, .made)
        }
        /// a curved peak with a rounded edge; rows of stitching if it is cloth
        func peak(_ reach: Float, _ drop: Float, _ thick: Float, _ col: V3, _ weave: Int, _ kind: Cast.Kind) {
            let c = 25
            func p(_ u: Float, _ t: Float, _ low: Float) -> V3 {
                let a = u * 1.02, R = reach * pow(max(1 - pow(abs(u), 2.8), 0), 0.55) * t, b = at(a, 0.0035, 0.0050)
                return b + tilt.act(V3(sin(a) * 0.30 * R, 0, R)) - Y * (drop * R + 0.34 * R * u * u + low)
            }
            var v = Sheet(rows: 0, cols: c, loop: false)
            for (t, low, ao) in [
                (Float(0), Float(0), Float(0.6)), (0.25, 0, 1), (0.5, 0, 1), (0.75, 0, 1), (0.97, 0, 1), (1, 0.5, 1), (0.97, 1, 0.8),
                (0.7, 1, 0.6), (0.35, 1, 0.5), (0, 1, 0.35)
            ] {
                for j in 0..<c {
                    let u = Float(j) / Float(c - 1) * 2 - 1
                    v.p.append(p(u, t, low * thick))
                    v.uv.append(V2(u * 0.09, t * 0.07 + low * 0.08))
                    v.ao.append(ao)
                    v.sk.append(sk)
                }
                v.rows += 1
            }
            emit(v, l, &s, col: col, weave: weave, kind: kind, flip: false)
            if kind == .made && l == 0 {
                for t in [Float(0.40), 0.60, 0.80, 0.93] {
                    var L: [V3] = []
                    for j in 0..<c { L.append(p((Float(j) / Float(c - 1) * 2 - 1) * 0.97, t, -0.0001)) }
                    emit(
                        tube(L, L.map { _ in Y }, { _ in 0.0005 }, { _ in 0.0005 }, 4, sk: rigid(hb)), l, &s, col: col * 1.35 + 0.006,
                        weave: 0)
                }
            }
        }
    }

    /// the lower edge of the helmet, by the way round the head: high over the brow, down over ears and neck
    static func brim(_ a: Float) -> Float {
        let x = abs(wrapPi(a))
        return mix(0.040, -0.098, smooth(0.86, 1.16, x)) + 0.022 * smooth(1.7, 2.6, x)
    }
    /// an open helmet for the scooter: a shell with a rubber edge, padding inside, a short peak, straps under the chin
    private static func helmet(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let q = Hair.skull(k, w), sk = (UInt32(k.at("Head")), UInt32(255)), n = [48, 28, 16][l], m = [14, 9, 6][l],
            R = q.r + V3(0.034, 0.036, 0.036), c = q.c + V3(0, 0, -0.004)
        func edge(_ a: Float) -> Float { brim(a) }
        func at(_ a: Float, _ y: Float, _ off: Float) -> V3 {
            let v = clampf(y / R.y, -0.9, 1), h = y > 0 ? pow(max(1 - pow(v, 2.2), 0), 1 / 2.2) : 1 - 0.10 * v * v
            return c + V3(sin(a) * (R.x + off) * h, y + (y > 0 ? off * v : 0), cos(a) * (R.z + off) * h)
        }
        for inside in [false, true] {
            var g = Sheet(rows: m, cols: n, loop: true)
            for i in 0..<m {
                let t = Float(i) / Float(m - 1), e = sin(t * .pi / 2)
                for j in 0..<n {
                    let a = Float(j) / Float(n) * 2 * .pi, y0 = edge(a), y = mix(y0, R.y - (inside ? 0.022 : 0), e) * 0.9999
                    g.p.append(at(a, y, inside ? -0.020 : 0))
                    g.uv.append(V2(a * 0.12, t * 0.2))
                    g.ao.append(inside ? 0.35 : 1)
                    g.sk.append(sk)
                }
            }
            if !inside { reverse(&g) }
            emit(g, l, &s, col: inside ? V3(0.020, 0.020, 0.022) : o.col, weave: inside ? 11 : 0, kind: inside ? .made : .hard)
        }
        let N = n + 1,
            rim = (0..<N).map { j -> V3 in
                let a = Float(j) / Float(n) * 2 * .pi
                return at(a, edge(a), -0.009)
            }
        emit(
            tube(rim, rim.map { simd_normalize($0 - c) }, { _ in 0.0065 }, { _ in 0.0135 }, [10, 7, 5][l], sk: { _ in sk }), l, &s,
            col: V3(0.012, 0.012, 0.013), weave: 0, kind: .hard)
        // a stripe over the top
        if l < 2 {
            var g = Sheet(rows: 22, cols: 3, loop: false)
            for i in 0..<22 {
                let t = Float(i) / 21, front = t < 0.5, u = front ? t * 2 : 2 - t * 2,
                    y = mix(edge(front ? 0 : .pi) + 0.012, R.y, sin(u * .pi / 2)) * 0.9999
                for j in 0..<3 {
                    let x = Float(j - 1) * 0.021
                    var p = at(front ? 0 : .pi, y, 0.0012)
                    p.x += x
                    p.y -= x * x * 5 * smooth(0.3, 1, u)
                    g.p.append(p)
                    g.uv.append(V2(x, t * 0.4))
                    g.ao.append(1)
                    g.sk.append(sk)
                }
            }
            emit(g, l, &s, col: o.col2, weave: 0, kind: .hard, like: g.p.map { simd_normalize($0 - c) })
        }
        // peak
        let P = 13
        for under in [false, true] {
            var v = Sheet(rows: 4, cols: P, loop: false)
            for i in 0..<4 {
                let t = Float(i) / 3
                for j in 0..<P {
                    let u = Float(j) / Float(P - 1) * 2 - 1, a = u * 0.80, d: Float = 0.050 * pow(max(1 - pow(abs(u), 3), 0), 0.6) * t
                    var p = at(a, 0.052, 0.001)
                    p.z += d
                    p.y -= 0.22 * d + (under ? 0.0025 : 0)
                    v.p.append(p)
                    v.uv.append(V2(u * 0.1, t * 0.05))
                    v.ao.append(under ? 0.5 : 1)
                    v.sk.append(sk)
                }
            }
            emit(v, l, &s, col: V3(0.014, 0.014, 0.015), weave: 0, kind: .hard, like: v.p.map { _ in V3(0, under ? -1 : 1, 0.1) })
        }
        if l < 2 {
            let chin = c + V3(0, -q.r.y * 0.5 - 0.098, 0.030)
            for x in [Float(1), -1] {
                let a = at(x * 1.42, -0.090, -0.016),
                    line = (0...8).map { i -> V3 in
                        let t = Float(i) / 8
                        return mix3(a, chin, t) + V3(x * 0.020, -0.004, 0) * sin(t * .pi)
                    }
                emit(
                    tube(line, line.map { _ in V3(x, 0, 0.2) }, { _ in 0.0085 }, { _ in 0.0014 }, 6, sk: { _ in sk }), l, &s,
                    col: V3(0.016, 0.016, 0.017), weave: 4)
            }
        }
    }

    private static func reverse(_ g: inout Sheet) {
        var h = g
        for i in 0..<g.rows {
            for j in 0..<g.cols {
                let a = i * g.cols + j, b = i * g.cols + (g.cols - 1 - j)
                h.p[a] = g.p[b]
                h.uv[a] = g.uv[b]
                h.sk[a] = g.sk[b]
                h.ao[a] = g.ao[b]
            }
        }
        g = h
    }
    private static func glasses(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let e = k.pos[k.at("LEye")], hb = k.at("Head"), sk = rigid(hb),
            round = o.len, dark = o.kind == .shades, n = 48
        // sunglasses come in five cuts: 0 upright, 1 drop-shaped, 2 cat's eye, 3 large and round, 4 narrow; how wide, how high, how
        // square above and below, how far the outer corner is raised, how much narrower the lower half is
        let
            cut: (w: Float, h: Float, up: Float, low: Float, lift: Float, taper: Float) =
                dark
                ? [
                    (0.0262, 0.0195, 0.42, 0.62, 0.0012, 0.05), (0.0275, 0.0222, 0.60, 0.95, -0.0012, 0.20),
                    (0.0272, 0.0185, 0.55, 0.90, 0.0062, 0.10), (0.0270, 0.0245, 0.88, 1, 0, 0), (0.0255, 0.0130, 0.50, 0.55, 0.0008, 0)
                ][min(Int(o.open), 4)]
                : (0.0245 + 0.002 * round, mix(0.0165, 0.0225, round), mix(0.62, 1, round), mix(0.62, 1, round), 0, 0),
            rw = cut.w, rh = cut.h
        var z = e.z + (w.female ? 0.034 : 0.040) + w.form.brow * 0.002
        for p in s.v where p.aux >> 24 == Cast.Kind.face.rawValue << 4 && abs(p.px) < 0.012 && abs(p.py - e.y) < 0.009 {
            z = max(z, p.pz + 0.004)
        }
        var join = V3.zero
        for sd in [Float(1), -1] {
            var c: [V3] = []
            for i in 0...n {
                let a = Float(i) / Float(n) * 2 * .pi, p: Float = sin(a) > 0 ? cut.up : cut.low
                var x: Float = (cos(a) < 0 ? -1 : 1) * pow(abs(cos(a)), p) * rw, y: Float = (sin(a) < 0 ? -1 : 1) * pow(abs(sin(a)), p) * rh
                x *= 1 - cut.taper * smooth(0, 1, -y / rh)
                y += cut.lift * smooth(-0.2, 1, x / rw) * smooth(-1, 0.6, y / rh)
                let offset = 0.0335 + x
                c.append(V3(sd * offset, e.y - 0.003 + y, z - 4.1 * offset * offset))
            }
            c[n] = c[0]
            if sd > 0 { join = c[n / 2 - 2] }
            if sd > 0 { c.reverse() }  // or the rim of that side would be inside out
            emit(
                tube(c, c.map { _ in V3(0, 0, 1) }, { _ in 0.0013 + 0.0009 * (1 - round) }, { _ in 0.0016 }, 6, sk: sk), l, &s, col: o.col,
                weave: o.weave == 1 ? 1 : 0, kind: .hard)
            if dark {
                var g = Sheet(rows: 5, cols: n, loop: true)
                let m = c.dropLast().reduce(V3(0, 0, 0), +) / Float(n)
                for i in 0..<5 {
                    for j in 0..<n {
                        let f = [Float(1), 0.86, 0.62, 0.34, 0][i]
                        g.p.append(m + V3(0, 0, 0.0062 * (1 - f * f)) + (c[j] - m) * f)
                        g.uv.append(V2(0, (c[j].y - m.y) * f / rh))
                        g.ao.append(1)
                        g.sk.append(sk(m))
                    }
                }
                emit(g, l, &s, col: o.col2, weave: 3, kind: .hard, both: true)
            }
            // Join the hinge to the actual outline, including lifted and narrow frames.
            let hinge = c.min { abs($0.y - e.y - 0.004) - sd * $0.x < abs($1.y - e.y - 0.004) - sd * $1.x }!
            let ear = V3(sd * w.earX, e.y + 0.006 + sd * w.form.earTilt * 0.0015, e.z - (w.female ? 0.080 : 0.090))
            let arm = [
                hinge, hinge + V3(sd * 0.005, 0, -0.001),
                mix3(hinge, ear, 0.13) + V3(sd * 0.009, 0, 0),
                mix3(hinge, ear, 0.55) + V3(sd * 0.007, 0, 0),
                ear, ear + V3(0, -0.002, -0.009), ear + V3(-sd * 0.001, -0.009, -0.015),
                ear + V3(-sd * 0.002, -0.019, -0.019), ear + V3(-sd * 0.003, -0.030, -0.022)
            ]
            emit(
                tube(arm, arm.map { _ in V3(0, 1, 0) }, { _ in 0.0016 }, { t in mix(0.0026, 0.0016, t) }, 6, sk: sk),
                l, &s, col: o.col, weave: o.weave == 1 ? 1 : 0, kind: .hard)
        }
        // End the bridge exactly on each rim. A fixed span used to project into the lenses.
        let bridge = (-4...4).map { i -> V3 in
            let t = Float(i) / 4, arch = 1 - t * t
            return V3(t * join.x, join.y + 0.003 * arch, join.z + 0.0016 * arch)
        }
        emit(
            tube(bridge, bridge.map { _ in V3(0, 0, 1) }, { _ in 0.0014 }, { _ in 0.0018 }, 6, sk: sk),
            l, &s, col: o.col, weave: o.weave == 1 ? 1 : 0, kind: .hard)
    }
    private static func phones(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let e = k.pos[k.at("LEye")], hb = k.at("Head"), q = Hair.skull(k, w), c0 = V3(0, e.y - 0.006, e.z - 0.080), sk = rigid(hb),
            g = Hair.Ground(s, q.c, body: false), thick: Float = [.crop, .buzz, .bald, .part, .sides].contains(w.style) ? 0.007 : 0.012
        var c: [V3] = [], ear: Float = 0.07
        do {
            let u = simd_normalize(c0 + V3(0.08, 0.004, 0) - q.c)
            ear = max(g.radius(u) * u.x - 0.004, 0.066)
        }
        for i in 0...28 {
            let a = (Float(i) / 28 - 0.5) * 2.95, u = simd_normalize(V3(sin(a), max(cos(a), -0.1), (c0.z - q.c.z) / 0.1)),
                R = g.radius(u) + thick + 0.010 * smooth(0.5, 1.2, abs(a))
            var p = q.c + u * R
            p.z = c0.z
            if abs(a) > 1.25 {
                let f = smooth(1.25, 1.475, abs(a))
                p = mix3(p, V3((a > 0 ? 1 : -1) * (ear + 0.020), c0.y + 0.012, c0.z), f)
            }
            c.append(p)
        }
        emit(
            tube(c, c.map { _ in V3(0, 0, 1) }, { _ in 0.0036 }, { t in mix(0.0095, 0.0130, sin(t * .pi)) }, 10, sk: sk), l, &s, col: o.col,
            weave: 0, kind: .hard)
        let pad = Array(c[8...20]).map { q.c + ($0 - q.c) * 0.962 }.map { V3($0.x, $0.y, c0.z) }
        emit(
            tube(pad, pad.map { _ in V3(0, 0, 1) }, { _ in 0.0040 }, { _ in 0.0105 }, 8, sk: sk), l, &s, col: V3(0.02, 0.02, 0.02), weave: 5
        )
        for sd in [Float(1), -1] {
            let r = simd_quatf(angle: sd * .pi / 2, axis: V3(0, 1, 0)) * simd_quatf(angle: 0.10, axis: V3(1, 0, 0))
            emit(
                blob(V3(sd * (ear + 0.007), c0.y, c0.z), V3(0.034, 0.040, 0.0125), n: 2.3, seg: 28, rot: r, sk: sk(c0)), l, &s,
                col: V3(0.02, 0.02, 0.02), weave: 5, kind: .made)
            emit(
                blob(V3(sd * (ear + 0.021), c0.y, c0.z), V3(0.030, 0.036, 0.0100), n: 2.5, seg: 28, rot: r, sk: sk(c0)), l, &s, col: o.col,
                weave: 0, kind: .hard)
            emit(
                blob(V3(sd * (ear + 0.0305), c0.y, c0.z), V3(0.019, 0.023, 0.0016), n: 2.2, seg: 20, rot: r, sk: sk(c0)), l, &s,
                col: o.col * 0.6 + 0.01, weave: 1, kind: .hard)
        }
    }

    private static func bag(
        _ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel, _ f: Fit, _ d: Dressed, _ loose: [Range<Int>]
    ) {  // a strap runs under the hood and the scarf, not over them
        let neck = f.neckY, over: Float = w.outfit.contains { $0.over } ? 0.006 : 0.008, sp = UInt32(k.at("Spine2")),
            lo = UInt32(k.at("Spine")), chest = (sp, UInt32(255)), hard = o.weave == 5
        guard let g = d.under else { return }
        let lie: Float = 0.0045, skel = k, worn = s.v.count, tris = s.o.count
        func skin(_ y: Float, _ a: Float, _ e: Float) -> V3 {
            let q = g.turn(y, a)
            return q.p + q.n * e
        }
        /// a strap laid on the cloth: heights and directions it goes through, 0 in front, growing to the left; over the shoulder the
        /// height is a row of the cloth instead (1 at the neck, 0 at the arm)
        func laid(
            _ w: [(row: Float, a: Float)], _ wd: Float, _ th: Float = 0.0024, from: V3? = nil, to: V3? = nil,
            end: (UInt32, UInt32) = (1, 255)
        ) {
            let n = 52
            var c: [V3] = [], u: [V3] = [], k: [(UInt32, UInt32)] = []
            func cr(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float {
                let q: Float = 2 * b + (c - a) * t, r: Float = (2 * a - 5 * b + 4 * c - d) * t * t,
                    v: Float = (3 * b - a - 3 * c + d) * t * t * t
                return 0.5 * (q + r + v)
            }
            // it is put on while the arms hang, over the cloth and over the top of the sleeve, and goes back to rest with what it lies on
            guard let hung = g.hung else { return }
            let own = (g.p, g.n)
            g.p = hung.p
            g.n = hung.n
            defer {
                g.p = own.0
                g.n = own.1
            }
            for i in 0...n {
                let f = Float(i) / Float(n) * Float(w.count - 1), x = min(Int(f), w.count - 2), t = f - Float(x), p0 = w[max(x - 1, 0)],
                    p1 = w[x], p2 = w[x + 1], p3 = w[min(x + 2, w.count - 1)]
                let q = g.place(cr(p0.row, p1.row, p2.row, p3.row, t), cr(p0.a, p1.a, p2.a, p3.a, t))
                c.append(q.p + q.n * lie)
                u.append(q.n)
                k.append(g.far[q.k])
            }
            // from where it leaves the cloth it runs straight to the corner of the bag: a strap has no elbows
            let pack = o.kind == .pack, taut = true, E = pack ? 13 : 9
            if taut {
                for (q, back) in [(pack ? nil : from, false), (to, true)] {
                    guard let q else { continue }
                    func at(_ i: Int) -> Int { back ? n - i : i }
                    let e = c[at(E)], ke = k[at(E)]
                    for i in 0..<E {
                        let t = Float(i) / Float(E)
                        c[at(i)] = mix3(q, e, t)
                        u[at(i)] = simd_normalize(mix3(u[at(i)], u[at(E)], t))
                        k[at(i)] = blendSkin(end, ke, smooth(0.15, 1, t))
                    }
                }
            }
            // a strap under tension runs straight wherever the cloth does not hold it up
            func pull(_ m: Int) {
                for _ in 0..<m {
                    let q = c
                    for i in 1..<n {
                        let m = (q[i - 1] + q[i + 1]) / 2, out = simd_dot(m - q[i], u[i])
                        c[i] = q[i] + (m - q[i]) * 0.6 - u[i] * min(out, 0) * 0.6
                    }
                }
            }
            pull(pack ? 12 : 34)
            let side: Int = (w[w.count / 2].a > 0) == (g.loops.isEmpty ? true : hung.p[g.loops[0][0]].x > 0) ? 0 : 1
            for turn in 0..<2 {
                var up = [Float](repeating: 0, count: n + 1), by = [Int](repeating: -1, count: n + 1)
                func see(_ x: Int, _ i: Int) {
                    let v = hung.p[x] - c[i], h = simd_dot(v, u[i])
                    if h > 0.045 || h < -lie { return }
                    if simd_length_squared(v - u[i] * h) < (wd + 0.004) * (wd + 0.004), h + lie > up[i] {
                        up[i] = h + lie
                        by[i] = x
                    }
                }
                for i in 0...n {
                    for x in 0..<g.body where abs(hung.p[x].y - c[i].y) < 0.05 && abs(hung.p[x].x - c[i].x) < 0.05 { see(x, i) }
                    if g.along > 0, c[i].y > hung.p[g.at(g.pit, 16)].y + (o.kind == .pack ? 0.015 : 0.055) {
                        for q in 1..<min(o.kind == .pack ? 12 : 8, g.along) { for m in 0..<Garment.ring { see(g.arm(side, q, m), i) } }
                    }
                }
                for i in 0...n {
                    var h: Float = 0
                    for q in -2...2 where i + q >= 0 && i + q <= n { h = max(h, up[i + q] * (1 - Float(abs(q)) * 0.22)) }
                    c[i] += u[i] * h
                    if by[i] >= 0 { k[i] = g.far[by[i]] }
                }
                if turn == 0 { pull(3) }
            }
            // evenly carried from point to point, or it would crumple where trunk and sleeve meet
            func wt(_ s: (UInt32, UInt32)) -> [UInt32: Float] {
                var d: [UInt32: Float] = [:]
                for j in 0..<4 {
                    let x = Float(s.1 >> (8 * UInt32(j)) & 255) / 255
                    if x > 0 { d[s.0 >> (8 * UInt32(j)) & 255, default: 0] += x }
                }
                return d
            }
            let arms = ["L", "R"].flatMap { s in
                ["UpperArm", "Forearm"].map { (UInt32(skel.at("\(s) \($0)")), UInt32(skel.at("\(s) Clavicle"))) }
            }
            for i in 0...n {
                var d = wt(k[i])
                for (a, c) in arms {
                    if let x = d[a] {
                        d[a] = x * 0.3
                        d[c, default: 0] += x * 0.7
                    }
                }
                k[i] = Fit.pack(d)
            }
            for _ in 0..<3 {
                let q = k.map(wt)
                for i in 1..<n {
                    var d: [UInt32: Float] = [:]
                    for (j, f) in [(i - 1, Float(0.25)), (i, 0.5), (i + 1, 0.25)] { for (b, x) in q[j] { d[b, default: 0] += x * f } }
                    k[i] = Fit.pack(d)
                }
            }
            for i in 0...n {
                let a = hung.by.back(c[i], k[i])
                u[i] = simd_normalize(hung.by.back(c[i] + u[i] * 0.01, k[i]) - a)
                c[i] = a
            }
            // down onto what is really there: the cloth, or the shirt and skin of whoever wears no jacket. It sinks in a little and the
            // cloth swells beside it
            do {
                let dent: Float = 0.0034
                var lo = c[0], hi = c[0]
                for q in c {
                    lo = simd_min(lo, q)
                    hi = simd_max(hi, q)
                }
                lo -= V3(repeating: 0.05)
                hi += V3(repeating: 0.05)
                func near(_ q: V3) -> Bool { q.x > lo.x && q.y > lo.y && q.z > lo.z && q.x < hi.x && q.y < hi.y && q.z < hi.z }
                let sideways = (0...n).map { i in simd_normalize(simd_cross(c[min(i + 1, n)] - c[max(i - 1, 0)], u[i])) }
                var cells: [SIMD3<Int32>: [Int]] = [:]
                func cell(_ q: V3) -> SIMD3<Int32> {
                    SIMD3(Int32((q.x * 25).rounded(.down)), Int32((q.y * 25).rounded(.down)), Int32((q.z * 25).rounded(.down)))
                }
                for i in 0...n { cells[cell(c[i]), default: []].append(i) }
                func round(_ q: V3, _ f: (Int) -> Void) {
                    let a = cell(q)
                    for x in Int32(-1)...1 {
                        for y in Int32(-1)...1 { for z in Int32(-1)...1 { if let g = cells[a &+ SIMD3(x, y, z)] { for i in g { f(i) } } } }
                    }
                }
                /// how high the surface stands against the strap at each of its points
                func reach() -> [Float] {
                    var top = [Float](repeating: -1, count: n + 1)
                    for t in stride(from: 0, to: tris, by: 3) {
                        let a = s.v[Int(s.o[t])], A = V3(a.px, a.py, a.pz)
                        if !near(A) || a.aux >> 28 == 2 || loose.contains(where: { $0.contains(Int(s.o[t])) }) { continue }
                        let b = s.v[Int(s.o[t + 1])], e = s.v[Int(s.o[t + 2])], B = V3(b.px, b.py, b.pz), E = V3(e.px, e.py, e.pz),
                            m = max(1, min(6, Int(max(simd_distance(A, B), simd_distance(A, E)) / 0.007)))
                        for x in 0...m {
                            for y in 0...(m - x) {
                                let q = A + (B - A) * (Float(x) / Float(m)) + (E - A) * (Float(y) / Float(m))
                                round(q) { i in
                                    let v = q - c[i], h = simd_dot(v, u[i])
                                    if h < 0.020, h > -0.034, simd_length_squared(v - u[i] * h) < wd * wd * 0.9 { top[i] = max(top[i], h) }
                                }
                            }
                        }
                    }
                    return top.map { $0 < -0.5 ? 0 : $0 }
                }
                var by = reach()
                for _ in 0..<2 {
                    let q = by
                    for i in 0...n { by[i] = max(q[i], (q[max(i - 1, 0)] + q[min(i + 1, n)]) / 2) }
                }
                for _ in 0..<2 {
                    let q = by
                    for i in 1..<n { by[i] = (q[i - 1] + q[i] * 2 + q[i + 1]) / 4 }
                }
                for i in 0...n { c[i] += u[i] * by[i] }
                for x in 0..<worn where !loose.contains(where: { $0.contains(x) }) {
                    let v = s.v[x], q = V3(v.px, v.py, v.pz), kind = v.aux >> 28
                    if !near(q) || (kind != 0 && kind != 4) { continue }
                    var best: Float = 0.04, at = -1
                    round(q) { i in
                        let e = simd_distance_squared(q, c[i])
                        if e < best * best {
                            best = e.squareRoot()
                            at = i
                        }
                    }
                    if at < 0 { continue }
                    let a = q - c[at], h = simd_dot(a, u[at]), e = simd_dot(a, sideways[at]), f = abs(e)
                    if h > 0.012 || h < -0.016 || f > wd + 0.030 { continue }
                    func deep(_ f: Float) -> Float {
                        -dent * (1 - smooth(wd * 0.75, wd + 0.011, f)) + 0.0017 * exp(-pow((f - wd - 0.014) / 0.008, 2))
                    }
                    let slope = (deep(f + 0.002) - deep(max(f - 0.002, 0))) / 0.004 * (e < 0 ? -1 : 1), p = q + u[at] * deep(f),
                        m = simd_normalize(Geo.normal(v.n) - sideways[at] * slope),
                        shade = 1 - 0.50 * (1 - smooth(wd * 0.95, wd + 0.017, f))
                    s.v[x].px = p.x
                    s.v[x].py = p.y
                    s.v[x].pz = p.z
                    s.v[x].n = Geo.packed(m)
                    s.v[x].aux = v.aux & 0xFF00FFFF | UInt32(Float(v.aux >> 16 & 255) * shade) << 16
                }
                let left = reach()
                for i in 0...n { c[i] += u[i] * (max(left[i], (left[max(i - 1, 0)] + left[min(i + 1, n)]) / 2) + th * 0.9) }
            }
            if l == 0 {
                d.sewn.straps.append(zip(c, u).map { ($0 + $1 * (th * 1.12 - 0.0017), $1) }) /* a hand closes round the outside of it */
            }
            if pack, let a = from {
                c.insert(a, at: 0)
                u.insert(u[0], at: 0)
                k.insert(end, at: 0)
            }
            let free = c.indices.map { i in
                max(smooth(Float(E), Float(E) * 0.6, Float(i)) * (pack ? 0 : 1), smooth(Float(E), Float(E) * 0.6, Float(c.count - 1 - i)))
            }
            let
                ring: [V2] = [
                    V2(1, 0), V2(0.95, 0.66), V2(0.80, 1), V2(0, 1.12), V2(-0.80, 1), V2(-0.95, 0.66), V2(-1, 0), V2(-0.86, -1),
                    V2(0.86, -1)
                ],
                K = ring.count
            var t = Sheet(rows: c.count, cols: K, loop: true), L: Float = 0
            for i in c.indices {
                let e = simd_normalize(c[min(i + 1, c.count - 1)] - c[max(i - 1, 0)]), x = simd_normalize(simd_cross(e, u[i])),
                    z = simd_cross(x, e)
                if i > 0 { L += simd_distance(c[i], c[i - 1]) }
                for v in ring {
                    t.p.append(c[i] + x * (v.x * wd) + z * (v.y * th * (simd_dot(z, u[i]) < 0 ? -1 : 1)))
                    t.uv.append(V2(v.x * wd, L))
                    t.ao.append(v.y < 0 ? 0.4 + 0.5 * free[i] : (v.y == 0 ? 0.6 + 0.35 * free[i] : 1))
                    t.sk.append(k[i])
                }
            }
            var like: [V3] = []
            for i in c.indices {
                let m = c[i]
                for j in 0..<K { like.append(simd_normalize(t.p[i * K + j] - m)) }
            }
            emit(t, l, &s, col: o.col * 0.8, weave: hard ? 2 : o.weave, kind: hard ? .hard : .made, like: like, source: "strap")
        }
        let pit = Float(g.pit), rowAt: (Float) -> Float = { y in g.row(y, 16) }
        switch o.kind {
        case .pack:
            let y = neck - 0.24
            var z: Float = 9
            for h in stride(from: neck - 0.42, through: neck - 0.06, by: 0.03) {
                for a in [Float(2.7), .pi, 3.6] { z = min(z, g.turn(h, a).p.z + 0.35 * max(h - neck + 0.16, 0)) }
            }
            z -= 0.064
            emit(
                blob(
                    V3(0, y, z), V3(0.142, 0.205, 0.070), n: 3.6, seg: 24, sk: chest,
                    squash: {
                        let c = 1 + 0.022 * wave($0.x * 5 + 2, $0.y * 6), v = $0
                        return V3(
                            v.x * (1 - 0.14 * max(v.y, 0)) * c, v.y - 0.03 * (1 - v.y) * v.x * v.x, v.z * (1 - 0.30 * max(v.y, 0)) * c)
                    }), l, &s, col: o.col, weave: o.weave)
            if l < 2 { trimPack(V3(0, y, z), o, l, &s, chest) }
            emit(
                blob(V3(0, y - 0.085, z - 0.060), V3(0.112, 0.090, 0.028), n: 3.2, seg: 18, sk: chest), l, &s, col: o.col * 0.9,
                weave: o.weave)
            for sd in [Float(1), -1] {
                laid(
                    [
                        (7, sd * 2.55), (4.6, sd * 2.05), (4.2, sd * 1.60), (5.0, sd * 1.12), (9, sd * 0.78), (14, sd * 0.74),
                        (pit - 1.0, sd * 0.86), (pit + 2.6, sd * 1.22), (pit + 5.4, sd * 1.75), (pit + 8.6, sd * 2.30)
                    ], 0.0195, 0.0044, from: V3(sd * 0.055, y + 0.165, z + 0.045), to: V3(sd * 0.092, y - 0.168, z + 0.034), end: chest)
            }
        case .tote, .cross:
            let sd: Float = o.open > 0.5 ? 1 : -1, cross = o.kind == .cross, by = f.hipY + (cross ? 0.02 : 0.06),
                ang = sd * (cross ? 2.10 : 2.30), b = skin(by, ang, cross ? 0.038 : (hard ? 0.050 : 0.032)),
                rot = simd_quatf(angle: ang, axis: V3(0, 1, 0)), sk = Fit.pack([lo: 0.5, 1: 0.5])
            let sz = cross ? V3(0.105, 0.075, 0.034) : (hard ? V3(0.140, 0.115, 0.050) : V3(0.156, 0.185, 0.034))
            if l == 0 { d.sewn.bag = (b - V3(0, cross ? 0 : 0.10, 0), sz, rot, false) }
            emit(
                blob(
                    b - V3(0, cross ? 0 : 0.10, 0), sz, n: 3.4, seg: cross || hard ? 20 : 32, rot: rot, sk: sk,
                    squash: { sag($0, cross || hard) }), l, &s, col: o.col, weave: hard ? 2 : o.weave, kind: hard ? .hard : .made)
            if l < 2 { trimBag(b - V3(0, cross ? 0 : 0.10, 0), sz, rot, o, cross, l, &s, sk) }
            if cross && l == 0 {
                emit(
                    blob(b + rot.act(V3(0, 0.012, 0.030)), V3(0.103, 0.055, 0.010), n: 3.2, seg: 16, rot: rot, sk: sk), l, &s,
                    col: o.col * 0.85, weave: hard ? 2 : o.weave, kind: hard ? .hard : .made)
            }
            if cross {
                let h = rowAt(by + 0.13), m = (h + 9) / 2
                laid(
                    [
                        (h, sd * 1.55), (m, sd * 0.75), (12, sd * 0.05), (8, -sd * 0.62), (4.8, -sd * 1.15), (4.2, -sd * 1.60),
                        (4.8, -sd * 2.05), (8, -sd * 2.55), (m, -sd * 3.24), (h, -sd * 3.66)
                    ], 0.0115, from: b + rot.act(V3(-sd * 0.092, 0.062, 0)), to: b + rot.act(V3(sd * 0.092, 0.062, 0)), end: sk)
            } else {
                for q in [Float(-1), 1] {
                    let e: Float = q * 0.055
                    laid(
                        [
                            (pit + 5, sd * (1.80 + e)), (pit + 1.5, sd * (1.36 + e)), (15, sd * (0.90 + e)), (10, sd * (0.82 + e)),
                            (6.4, sd * (1.10 + e)), (4.9 + e * 5, sd * 1.60), (6.4, sd * (2.00 - e)), (10, sd * (2.24 - e)),
                            (15, sd * (2.34 - e)), (pit + 1.5, sd * (2.32 - e)), (pit + 5, sd * (2.30 - e))
                        ], 0.0105, 0.0030, from: b + rot.act(V3(-0.070 * sd, sz.y * 0.90 - 0.10, 0.016 * q)),
                        to: b + rot.act(V3(0.070 * sd, sz.y * 0.90 - 0.10, 0.016 * q)), end: sk)
                }
            }
        default: break
        }
    }
    /// a place on a rounded box, by the way round it and how far out it lies on its third axis (-1 back ... 1 front)
    private static func round(_ a: Float, _ z: Float, _ n: Float) -> V3 {
        let r: Float = pow(max(1 - pow(abs(z), n), 0), 1 / n)
        func pw(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 2 / n) }
        return V3(pw(sin(a)) * r, pw(cos(a)) * r, z)
    }
    /// zips, a loop to hang it by and a label on a backpack
    private static func trimPack(_ c: V3, _ o: Wear, _ l: Int, _ s: inout Cast.Soup, _ sk: (UInt32, UInt32)) {
        func skin(_ a: Float, _ z: Float, _ off: Float) -> V3 {
            let v = round(a, z, 3.6),
                q =
                    V3(v.x * (1 - 0.14 * max(v.y, 0)), v.y - 0.03 * (1 - v.y) * v.x * v.x, v.z * (1 - 0.30 * max(v.y, 0)))
                    * V3(0.142, 0.205, 0.070)
            return c + q + simd_normalize(q * V3(1, 1, 2)) * off
        }
        func line(_ p: [V3], _ m: V3, _ w: Float, _ h: Float, _ col: V3, _ kind: Cast.Kind = .made) {
            emit(
                tube(p, p.map { simd_normalize($0 - m) }, { _ in w }, { _ in h }, l == 0 ? 6 : 5, sk: { _ in sk }), l, &s, col: col,
                weave: kind == .hard ? 0 : 2, kind: kind)
        }
        let arc = (0..<25).map { skin((Float($0) / 12 - 1) * 2.05, -0.42, 0.001) }
        line(arc, c, 0.0085, 0.0020, o.col * 0.45)
        line(arc.map { $0 + simd_normalize($0 - c) * 0.0014 }, c, 0.0020, 0.0016, V3(0.10, 0.10, 0.10), .hard)
        line((0..<25).map { skin(Float($0) / 24 * 2 * .pi, -0.80, 0.0005) }, c, 0.0030, 0.0022, o.col * 0.7)
        let q = c + V3(0, -0.085, -0.060),
            low = (0..<17).map { i -> V3 in
                let v = round((Float(i) / 8 - 1) * 1.75, -0.35, 3.2)
                return q + v * V3(0.112, 0.090, 0.028) * 1.012
            }
        line(low, q, 0.0070, 0.0018, o.col * 0.45)
        line(low.map { $0 + simd_normalize($0 - q) * 0.0012 }, q, 0.0018, 0.0014, V3(0.10, 0.10, 0.10), .hard)
        line(
            (0...8).map {
                let u = Float($0) / 8 * .pi
                return c + V3(cos(u) * 0.030, 0.196 + 0.036 * sin(u), 0.018)
            }, c, 0.0080, 0.0022, o.col * 0.7)
        emit(blob(c + V3(0, 0.045, -0.0665), V3(0.021, 0.015, 0.0030), n: 5, seg: 8, sk: sk), l, &s, col: V3(0.13, 0.085, 0.055), weave: 5)
        if l == 0 {
            for p in [arc[12], low[8]] {
                emit(
                    blob(p + V3(0, -0.012, -0.004), V3(0.0030, 0.011, 0.0018), n: 3, seg: 6, sk: sk), 0, &s, col: V3(0.12, 0.12, 0.12),
                    weave: 1, kind: .hard)
            }
        }
    }
    /// what a bag does to its box: a stiff one only narrows towards the top; cloth with something in it bulges and hangs through at the
    /// bottom, is drawn in at the sides and falls in folds from the handles
    private static func sag(_ v: V3, _ stiff: Bool) -> V3 {
        if stiff { return V3(v.x * (1 - 0.08 * v.y), v.y, v.z * (1 - 0.45 * max(v.y, 0))) }
        let low = smooth(0.35, -0.75, v.y), mid = 1 - v.x * v.x,
            fold =
                sin(v.x * 7.5 + 1.3 * v.y + 0.6) * 0.16 * smooth(-0.9, 0.5, v.y) + sin(v.x * 15 - v.y * 4) * 0.07
                * smooth(0.0, 0.8, abs(v.y))
        return V3(
            v.x * (0.97 - 0.10 * smooth(-0.55, 0.15, v.y) * smooth(0.95, 0.2, v.y) + 0.03 * low),
            v.y - 0.10 * low * max(mid, 0) + 0.06 * smooth(0.5, 1, v.y) * v.x * v.x,
            v.z * (1 - 0.40 * max(v.y, 0) + 0.85 * low * max(mid, 0.12)) + (v.z < 0 ? -1 : 1) * fold * max(mid, 0))
    }
    /// a hem and a dark opening for a bag that is open at the top, a seam round its face, a clasp on one with a flap
    private static func trimBag(
        _ c: V3, _ z: V3, _ rot: simd_quatf, _ o: Wear, _ cross: Bool, _ l: Int, _ s: inout Cast.Soup, _ sk: (UInt32, UInt32)
    ) {
        func at(_ v: V3, _ k: Float) -> V3 { c + rot.act(sag(v, cross || o.weave == 5) * z * k) }
        let hard = o.weave == 5
        func line(_ p: [V3], _ w: Float, _ h: Float, _ col: V3) {
            emit(
                tube(p, p.map { simd_normalize($0 - c) }, { _ in w }, { _ in h }, l == 0 ? 6 : 5, sk: { _ in sk }), l, &s, col: col,
                weave: hard ? 2 : o.weave, kind: hard ? .hard : .made)
        }
        for f in cross || hard ? [Float(-0.62), 0.62] : [] {
            line((0...24).map { at(round(Float($0) / 24 * 2 * .pi, f, 3.4), 1.004) }, hard ? 0.0022 : 0.0030, 0.0018, o.col * 0.72)
        }
        if !cross {
            let e: Float = 0.90, r: Float = pow(1 - pow(e, 3.4), 1 / 3.4)
            func rim(_ i: Int, _ k: Float) -> V3 {
                let a = Float(i) / 24 * 2 * .pi
                func pw(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 2 / 3.4) }
                return at(V3(pw(sin(a)) * max(r, 0.8) * k, e + (1 - k) * 0.12, pw(cos(a)) * max(r, 0.7) * k), 1.01)
            }
            line((0...24).map { rim($0, 1) }, 0.0050, 0.0024, o.col * 0.8)
            emit(
                blob(at(V3(0, 0.965, 0), 1), V3(z.x * 0.80, z.y * 0.055, z.z * 0.34), n: 2.6, seg: 14, rot: rot, sk: sk), l, &s,
                col: o.col * 0.12, weave: 2, kind: .hard)
        } else if l == 0 {
            emit(
                blob(c + rot.act(V3(0, -0.034, 0.041)), V3(0.011, 0.008, 0.0035), n: 3.5, seg: 8, rot: rot, sk: sk), 0, &s,
                col: V3(0.34, 0.27, 0.15), weave: 1, kind: .hard)
        }
    }
}

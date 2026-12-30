import simd
import Foundation

/// Cloth that goes on moving: coat tails, skirts and scarf ends. A small net of points hangs from the body, falls, swings and slides over the legs; every point is a bone that carries the cloth round it.
final class Swing {
    private struct Net { var f: Flap, at: Int, ties: Range<Int>, legs: Bool }
    private let nets: [Net], bindP: [V3], bindF: [simd_float3x3], hold: [Float], S: Int
    private let ties: [(a: Int32, b: Int32, l: Float, k: Float)]
    private var p: [V3], old: [V3], home: [V3], last: [V3], ready = false, clock: Float = 0
    // shoe: heel and instep in the resting body; hem: how high each piece ends; seat: how high the chair is, in the body's own space, while sitting
    private let hipB: Int, legB: [(Int, Int, Int)], size: V4, leg: V3, slim: Float, thigh: [V3], shoe: [(V3, V3)], hem: [Float]
    var seat: Float?
    // how a point goes with raised legs: whether it lies in front, then how much with both thighs and both shins; and which way the thighs hang at rest
    private let wear: [(front: Float, leg: V4)], down: V3
    static var gust = V3(0.5, 0, 0.2)
    // close: tests that work out everybody as if seen from near by; rise: how much higher than at rest a hem may come
    static var close = false
    static let rise: Float = 0.13
    init?(_ flaps: [Flap], _ rig: Rig) {
        if flaps.isEmpty { return nil }
        S = flaps[0].first
        var L: [(a: Int32, b: Int32, l: Float, k: Float)] = [], P: [V3] = [], n: [Net] = [], h: [Float] = [], F: [simd_float3x3] = []
        for f in flaps {
            let at = P.count, t0 = L.count
            P += f.p
            func i(_ r: Int, _ c: Int) -> Int { at + r * f.cols + (f.loop ? (c + f.cols) % f.cols : c) }
            func tie(_ a: Int, _ b: Int, _ k: Float) { L.append((Int32(a), Int32(b), simd_distance(P[a], P[b]), k)) }
            for r in 0..<f.rows {
                for c in 0..<f.cols {
                    let over = f.loop || c + 1 < f.cols
                    if over && r > 0 { tie(i(r, c), i(r, c + 1), 0.8) }
                    if r + 1 < f.rows {
                        tie(i(r, c), i(r + 1, c), 1)
                        if over {
                            tie(i(r, c), i(r + 1, c + 1), 0.35)
                            tie(i(r, c + 1), i(r + 1, c), 0.35)
                        }
                    }
                    if r > 0 && (f.loop || c + 2 < f.cols) { tie(i(r, c), i(r, c + 2), 0.30) }
                    if r + 2 < f.rows { tie(i(r, c), i(r + 2, c), 0.25) }
                    h.append(r == 0 ? 1 : (f.kind == .scarf ? 0.5 : mix(4.2, 1.3, Float(r - 1) / Float(max(f.rows - 2, 1)))))
                }
            }
            if f.closed { for r in 1..<min(3, f.rows) { L.append((Int32(i(r, 0)), Int32(i(r, f.cols - 1)), 0.012, 1)) } }
            n.append(Net(f: f, at: at, ties: t0..<L.count, legs: f.kind != .scarf))
        }
        for q in n { for r in 0..<q.f.rows { for c in 0..<q.f.cols { F.append(Swing.frame(P, q.at, r, c, q.f)) } } }
        ties = L
        nets = n
        bindP = P
        bindF = F
        hold = h
        p = P
        old = P
        home = P
        last = P
        func ix(_ s: String) -> Int { rig.index("Bip01 " + s) ?? 0 }
        hipB = ix("Pelvis")
        legB = ["L", "R"].map { (ix("\($0) Thigh"), ix("\($0) Calf"), ix("\($0) Foot")) }
        var e = flaps[0].size, g = flaps[0].leg
        if n.contains(where: { $0.f.kind == .skirt }) {
            e.w = min(
                e.w, 0.092, max(0.066, e.z - abs(rig.pivot[ix("L Thigh")].x) - 0.008)) /* no wider than the hips above, or the cloth stands out there like a bell */
            g.x = min(g.x, max(g.y, 0.076))
        }
        size = e
        leg = g
        slim = n.contains { $0.f.kind == .skirt } ? 1 : flaps[0].slim
        thigh = legB.map { rig.pivot[$0.0] }
        shoe = legB.map { l in
            let a = rig.pivot[l.2]
            return (V3(a.x, a.y * 0.55, a.z - 0.045), V3(a.x, a.y * 0.55, a.z + 0.07))
        }
        hem = n.map { q in (0..<q.f.cols).map { P[q.at + (q.f.rows - 1) * q.f.cols + $0].y }.min()! }
        let hy0 = thigh[0].y, hz0 = thigh[0].z, ky = rig.pivot[legB[0].1].y
        wear = P.map { q in
            let l = smooth(-0.07, 0.07, q.x), a = smooth(hy0 + 0.03, hy0 - 0.12, q.y), c = smooth(ky + 0.07, ky - 0.07, q.y)
            return (smooth(-0.04, 0.08, q.z - hz0), V4(l * (1 - c), (1 - l) * (1 - c), l * c, (1 - l) * c) * a)
        }
        down = simd_normalize((rig.pivot[legB[0].1] + rig.pivot[legB[1].1] - thigh[0] - thigh[1]))
        rig.palette += Array(repeating: matrix_identity_float4x4, count: P.count)
    }
    /// which way the cloth runs at one point: across, along, out
    private static func frame(_ p: [V3], _ at: Int, _ r: Int, _ c: Int, _ f: Flap) -> simd_float3x3 {
        p.withUnsafeBufferPointer { frame($0, at, r, c, f.rows, f.cols, f.loop) }
    }
    @inline(__always) private static func frame(
        _ p: UnsafeBufferPointer<V3>, _ at: Int, _ r: Int, _ c: Int, _ R: Int, _ C: Int, _ loop: Bool
    ) -> simd_float3x3 {
        let l = loop ? (c + C - 1) % C : max(c - 1, 0), m = loop ? (c + 1) % C : min(c + 1, C - 1),
            a = p[at + r * C + m] - p[at + r * C + l], b = p[at + min(r + 1, R - 1) * C + c] - p[at + max(r - 1, 0) * C + c]
        let y = simd_normalize(b), n0 = simd_cross(b, a), ln = simd_length(n0), n = ln > 1e-9 ? n0 / ln : V3(0, 0, 1)
        return simd_float3x3(simd_cross(y, n), y, n)
    }
    typealias Points = UnsafeMutableBufferPointer<V3>
    /// a leg against the panels between the points: wherever a leg comes through a panel, or close to it from inside, that panel moves out. Works whichever way leg and cloth point
    @inline(__always) private static func press(
        _ p: Points, _ old: Points, _ home: UnsafeBufferPointer<V3>, _ at: Int, _ R: Int, _ C: Int, _ loop: Bool,
        _ b: (V3, V3, Float, Float), _ gap: Float, seated: Bool, marks: Int = 6
    ) {
        for k in 1...marks {
            let t = Float(k) / Float(marks), c = b.0 + (b.1 - b.0) * t, rr = b.2 + (b.3 - b.2) * t + gap
            for i in 0..<(loop ? C : C - 1) {
                let j = i + 1 < C ? i + 1 : 0
                // which panel of this strip lies beside the leg here
                var r = 0, v: Float = 0, top = (p[at + i] + p[at + j]) * 0.5, seg = V3(0, 0, 0)
                while true {
                    let low = (p[at + (r + 1) * C + i] + p[at + (r + 1) * C + j]) * 0.5
                    seg = low - top
                    let a = simd_dot(c - top, seg), b = max(simd_length_squared(seg), 1e-6)
                    if a < b || r == R - 2 {
                        v = a / b
                        break
                    }
                    top = low
                    r += 1
                }
                if v > 1.05 || (v < 0 && r == 0) { continue }
                v = clampf(v, 0, 1)
                let a0 = at + r * C + i, a1 = at + r * C + j, d0 = a0 + C, d1 = a1 + C, q0 = p[a0] + (p[d0] - p[a0]) * v,
                    q1 = p[a1] + (p[d1] - p[a1]) * v, e = q1 - q0, l2 = simd_length_squared(e)
                if l2 < 1e-6 { continue }
                let w = c - q0, uw = simd_dot(w, e)
                if uw < -0.05 * l2 || uw > 1.05 * l2 { continue }
                let u = uw / l2, n0 = simd_cross(seg, e), ln = simd_length(n0)
                if ln < 1e-7 { continue }
                let n = n0 / ln, o = simd_dot(w, n) + rr
                if o <= 0 || o > rr + 0.26 { continue }
                // a flap that has folded over shows its inside: it would be pushed the wrong way. A tail lifted by a heel leans over a little without being folded, the loose fronts of a coat are folded at once. And what somebody sits on is not pushed through the chair. One push goes 5 cm at most: a tail lies on the calf and slides off it, it does not jump round a shin that comes back from beyond the hem
                let h = simd_cross(home[d0] + home[d1] - home[a0] - home[a1], home[a1] + home[d1] - home[a0] - home[d0])
                if simd_dot(n0, h) <= (loop || (i > 3 && i < C - 5) ? -0.3 * ln * simd_length(h) : 0) || (seated && n0.y < -0.3 * ln) {
                    continue
                }
                let uu = clampf(u, 0, 1), w0 = (1 - uu) * (1 - v), w1 = uu * (1 - v), w2 = (1 - uu) * v, w3 = uu * v,
                    sum = w0 * w0 + w1 * w1 + w2 * w2 + w3 * w3, m = n * ((seated ? o : min(o, 0.05)) / sum)
                func go(_ x: Int, _ w: Float) {
                    if x < at + C { return }
                    let d = m * w
                    p[x] += d
                    old[x] += d * 0.92
                }
                go(a0, w0)
                go(a1, w1)
                go(d0, w2)
                go(d1, w3)
            }
        }
    }
    /// a skirt stays wound the way it was sewn, round the legs whichever way they point. Points that had once changed places never found back, and the whole ring stood out like a balloon
    @inline(__always) private static func wind(
        _ p: Points, _ old: Points, _ home: UnsafeBufferPointer<V3>, _ at: Int, _ R: Int, _ C: Int, _ s: Float, upright: Bool
    ) {
        for r in 1..<R {
            let a = at + r * C, z = a + C
            var ch = V3(0, 0, 0), cp = V3(0, 0, 0), ax = V3(0, 1, 0)
            for x in a..<z {
                ch += home[x]
                cp += p[x]
            }
            ch /= Float(C)
            cp /= Float(C)
            if !upright {
                var q = V3(0, 1e-6, 0)
                for x in a..<z { q += simd_cross(home[x] - ch, home[x + 1 < z ? x + 1 : a] - ch) }
                ax = simd_normalize(q)
            }
            for x in a..<z {
                var n = home[x] - ch
                n -= ax * simd_dot(n, ax)
                let l = simd_length(n)
                if l < 0.02 * s { continue }
                n /= l
                let e = simd_cross(ax, n), d = p[x] - cp, m = simd_dot(d, n), t = simd_dot(d, e), mm = max(m, 0.04 * s),
                    lim = 0.6 * mm + 0.03 * s, tt = clampf(t, -lim, lim)
                if mm != m || tt != t {
                    let v = n * (mm - m) + e * (tt - t)
                    p[x] += v
                    old[x] += v
                }
            }
        }
    }
    /// how high the hem of a skirt hangs, which holds the heels down when somebody runs
    var skirt: Float? { zip(nets, hem).first { $0.0.f.kind == .skirt }?.1 }
    func forget() { ready = false }
    /// the skirts of a coat, or a skirt, as they hang now; nil when nothing hangs or nobody is near enough to see it move
    func hem(_ rig: Rig) -> (p: [V3], cols: Int, loop: Bool)? {
        guard ready, let i = nets.firstIndex(where: { $0.legs }) else { return nil }
        return (points(i, rig), nets[i].f.cols, nets[i].f.loop)
    }
    /// where the points of one piece are now, in the body's own space; for tests
    func points(_ i: Int, _ rig: Rig) -> [V3] {
        if i >= nets.count { return [] }
        let q = nets[i]
        return q.f.p.indices.map {
            let m = rig.palette[S + q.at + $0] * V4(bindP[q.at + $0], 1)
            return V3(m.x, m.y, m.z)
        }
    }

    /// `far` is the distance to the eye. Past 27 m the drawn body has no swinging cloth, so nothing is worked out
    func run(_ rig: Rig, at base: Node?, scale s: Float, _ dt: Float, far: Float) {
        let N = p.count, far = Swing.close ? 5 : far
        if far > 27 {
            ready = false
            for q in nets { for x in q.at..<(q.at + q.f.p.count) { rig.palette[S + x] = Swing.blend(rig, q.f.sk[x - q.at]) } }
            return
        }
        let Q = base?.simdOrientation ?? simd_quatf(angle: 0, axis: V3(0, 1, 0)), O = base?.simdPosition ?? V3(0, 0, 0),
            R3 = simd_float3x3(Q), inv = R3.transpose
        func world(_ m: V3) -> V3 { O + R3 * (m * s) }
        swap(&last, &home)
        for q in nets {
            for x in q.at..<(q.at + q.f.p.count) {
                let m = Swing.blend(rig, q.f.sk[x - q.at]) * V4(bindP[x], 1)
                home[x] = world(V3(m.x, m.y, m.z))
            }
        }
        // a thigh that comes up in front, on stairs or over a fence, takes the front of the cloth with it; whoever sits, squats or climbs into a car has both up, and then all of it goes with the legs, as if it were wound round them
        let hipM = rig.palette[hipB], hf = hipM * V4(0, 0, 1, 0)
        var rise = V2(0, 0), lift: Float = 0
        for (j, l) in legB.enumerated() {
            let a = rig.globals[l.0].columns.3, d = rig.globals[l.1].columns.3 - a, n = simd_length(d)
            if simd_dot(d, hf) > 0 { rise[j] = 1 - smooth(0.32, 0.80, -d.y / max(n, 0.01)) }
            lift = max(lift, n + d.y)
        }
        let raised = min(rise.x, rise.y), some = max(rise.x, rise.y)
        // hips that tip forward or to one side do not take a coat with them like a bell: it falls from the hips straight down
        // While somebody stands, the cut alone says how it falls: the skin's own lines follow a leg that is set aside, and the tilt would count twice
        let pace = home.isEmpty || dt < 1e-5 ? 0 : simd_distance(home[0], last[0]) / dt, still = 1 - smooth(0.25 * s, 0.9 * s, pace)
        let lean = simd_normalize(V3(hipM.columns.1.x, hipM.columns.1.y, hipM.columns.1.z)),
            plumb = seat == nil ? 1 - smooth(0.05, 0.45, some) : 0
        if plumb > 0.01 && lean.y > 0.5 && (lean.y < 0.9998 || still > 0.01) {
            let q = simd_float3x3(simd_slerp(simd_quatf(angle: 0, axis: V3(0, 1, 0)), simd_quatf(from: lean, to: V3(0, 1, 0)), plumb)),
                M = R3 * q * inv,
                H = simd_float3x3(
                    V3(hipM.columns.0.x, hipM.columns.0.y, hipM.columns.0.z), V3(hipM.columns.1.x, hipM.columns.1.y, hipM.columns.1.z),
                    V3(hipM.columns.2.x, hipM.columns.2.y, hipM.columns.2.z)), cut = R3 * q * H * s,
                stay = still * plumb * (1 - smooth(0, 0.12, some))
            for n in nets where n.legs {
                let C = n.f.cols
                for x in (n.at + C)..<(n.at + n.f.p.count) {
                    let top = n.at + (x - n.at) % C, t = home[top]
                    home[x] = t + (M * (home[x] - t)) * (1 - stay) + (cut * (bindP[x] - bindP[top])) * stay
                }
            }
        }
        if some > 0.001 {
            let M: [simd_float4x4] = [rig.palette[legB[0].0], rig.palette[legB[1].0], rig.palette[legB[0].1], rig.palette[legB[1].1]]
            for q in nets where q.legs {
                for x in (q.at + q.f.cols)..<(q.at + q.f.p.count) {
                    let b = V4(bindP[x], 1), w = wear[x], k: V2 = rise * (w.front + (1 - w.front) * raised),
                        h0: V3 = inv * (home[x] - O) / s, h = V4(h0, 1)
                    var m = V4(0, 0, 0, 0)
                    for j in 0..<4 {
                        let a: Float = w.leg[j] * k[j & 1]
                        if a > 0 {
                            let d: V4 = M[j] * b - h
                            m += d * a
                        }
                    }
                    home[x] += R3 * (V3(m.x, m.y, m.z) * s)
                }
            }
        }
        if !ready || dt > 0.25 || simd_distance_squared(home[0], last[0]) > 0.5 {
            p = home
            old = home
            last = home
            ready = true
            if dt > 0.25 || dt <= 0 {}
        }
        // the legs, as round bars; the hips as one lying across
        func at(_ b: Int) -> V3 {
            let c = rig.globals[b].columns.3
            return world(V3(c.x, c.y, c.z))
        }
        let kn = leg.x, cf = leg.y, an = leg.z
        var bars: [(V3, V3, Float, Float)] = []
        let hm = rig.palette[hipB], half = max(size.z - (size.x + size.y) / 2, 0.02), dz = (size.x - size.y) / 2,
            hy = (thigh[0].y + thigh[1].y) / 2, r0 = (size.x + size.y) / 2
        func hip(_ x: Float) -> V3 {
            let m = hm * V4(x, hy + 0.01, dz, 1)
            return world(V3(m.x, m.y, m.z))
        }
        bars.append((hip(half), hip(-half), r0 * s, r0 * s))
        // a leg is narrower from side to side than from front to back: the bars lie so far inwards that their outer face is that of the trousers, or a coat stands off a straddled leg like a bell. Only while somebody stands: a leg that moves or is raised needs all the room
        let slack = seat != nil ? 0 : s * (1 - smooth(0.10 * s, 0.35 * s, pace)) * (1 - smooth(0, 0.08, some))
        for (j, l) in legB.enumerated() {
            let a = at(l.0), b = at(l.1), c = at(l.2), x = rig.palette[l.1].columns.0,
                side = R3 * V3(x.x, x.y, x.z) * (j == 0 ? -slack : slack), sh = max(kn, cf * 1.22)
            bars.append((a, b + side * max(kn - slim, 0), size.w * 1.02 * s, kn * s))
            bars.append((b + side * max(sh - slim, 0), c + side * max(an - slim, 0), sh * s, an * s))
        }
        // for a hem that reaches down to the shoes, or heels that fly up to the hem
        for (j, l) in legB.enumerated() {
            let m = rig.palette[l.2], a = m * V4(shoe[j].0, 1), b = m * V4(shoe[j].1, 1)
            bars.append((world(V3(a.x, a.y, a.z)), world(V3(b.x, b.y, b.z)), 0.036 * s, 0.040 * s))
        }
        let near = far < 10, steps = near ? max(1, min(4, Int((dt * 60).rounded(.up)))) : max(1, min(2, Int((dt * 30).rounded(.up)))),
            h = dt / Float(steps), rounds = near ? 4 : 2
        clock += dt
        let mid = at(hipB)
        let sat = raised > 0.5, more = max(0, lift - 0.12) * 0.9, knee = max(bars[1].1.y, bars[3].1.y, bars[2].1.y, bars[4].1.y) + 0.10 * s,
            up = seat.map { O.y + $0 * s }, chairBack = seat == nil ? nil : Optional(-0.155 * s), waist = inv * (at(hipB) - O)
        var was = raised > 0 ? p : []
        if dt > 1e-5 {
            p.withUnsafeMutableBufferPointer { p in
                old.withUnsafeMutableBufferPointer { old in
                    ties.withUnsafeBufferPointer { ties in
                        home.withUnsafeBufferPointer { home in
                            last.withUnsafeBufferPointer { last in
                                for k in 0..<steps {
                                    let u = Float(k + 1) / Float(steps), drag = exp(-(2.6 + 5 * raised) * h),
                                        g = V3(0, -9.8, 0) + Swing.gust * (0.6 + 0.8 * sin(clock * 1.7 + O.x) * sin(clock * 0.63 + O.z))
                                    let G = g * (h * h)
                                    for (z, q) in nets.enumerated() {
                                        let C = q.f.cols, R = q.f.rows, from = q.at + C, end = q.at + q.f.p.count,
                                            feet = q.legs && max(bars[2].1.y, bars[4].1.y) > O.y + (hem[z] - 0.16) * s,
                                            bones = feet ? 7 : 5, gap: Float = (q.f.kind == .skirt ? 0.01755 : 0.013) * s,
                                            ahead: Float = q.legs ? 7 * some * (1 - raised) : 0, firm: Float = q.legs ? 3 + 2 * raised : 3
                                        // where the waist is, against where it would be on somebody who stands upright on this very spot: hips go up and down on kerbs and stairs
                                        var high: Float = 0
                                        for x in q.at..<from { high += home[x].y - O.y - bindP[x].y * s }
                                        high /= Float(C)
                                        high *= smooth(-0.5 * s, -0.3 * s, high)
                                        // on a chair it comes to rest at once, it does not swing back
                                        for x in q.at..<end {
                                            let t = last[x] + (home[x] - last[x]) * u
                                            if x < from {
                                                old[x] = p[x]
                                                p[x] = t
                                                continue
                                            }
                                            let v = (p[x] - old[x]) * (drag * (1 - 0.5 * raised))
                                            old[x] = p[x]
                                            p[x] += v + G
                                            let c = (t - p[x]) * min(hold[x] * hold[x] * h * (firm + ahead * wear[x].front), 0.8)
                                            p[x] += c
                                            old[x] += c * raised
                                            if raised > 0 { was[x] = old[x] + (home[x] - last[x]) / Float(steps) }
                                        }
                                        for r in 0..<rounds {
                                            // before the last look at the legs, so that nothing presses the cloth into them afterwards: a hem never flies up, and a skirt keeps its order
                                            if r == rounds - 1 {
                                                if !sat {
                                                    for x in from..<end {
                                                        let y0 = O.y + high + (bindP[x].y + 0.02) * s,
                                                            y = min(
                                                                y0 + (Swing.rise + more) * Float((x - q.at) / C) / Float(R - 1) * s,
                                                                max(y0, knee))
                                                        if p[x].y > y {
                                                            old[x].y += y - p[x].y
                                                            p[x].y = y
                                                        }
                                                    }
                                                }
                                                if q.f.kind == .skirt && !sat {
                                                    Swing.wind(p, old, home, q.at, R, C, s, upright: some < 0.001)
                                                }
                                            }
                                            // cloth does not stretch: a tail that a heel has carried off slides back over the shoe, or it would stand out behind like a tent
                                            if q.legs && r > 0 && up == nil && !sat {
                                                for x in from..<end {
                                                    let d = p[x] - p[x - C], l = simd_length(d),
                                                        m = simd_distance(bindP[x], bindP[x - C]) * 1.05 * s
                                                    if l > m {
                                                        let v = d * (m / l - 1)
                                                        p[x] += v
                                                        old[x] += v
                                                    }
                                                }
                                            }
                                            // cloth that a thigh holds off hangs straight down from there: it does not come back in to the leg below
                                            if still > 0.01 && q.legs && !sat && up == nil {
                                                for x in (from + C)..<end {
                                                    let w = home[x] - mid, f = V3(w.x, 0, w.z), l = simd_length(f)
                                                    if l < 0.02 * s { continue }
                                                    let n = f / l, back = -simd_dot(p[x] - p[x - C], n),
                                                        may =
                                                            max(-simd_dot(home[x] - home[x - C], n), 0) + 0.04
                                                            * simd_distance(p[x], p[x - C])
                                                    if back > may {
                                                        let v = n * ((back - may) * 0.6 * still)
                                                        p[x] += v
                                                        old[x] += v
                                                    }
                                                }
                                            }
                                            for i in q.ties {
                                                let c = ties[i], a = Int(c.a), b = Int(c.b), wa: Float = a < from ? 0 : 1,
                                                    wb: Float = b < from ? 0 : 1
                                                if wa + wb == 0 { continue }
                                                let d = p[b] - p[a], l = simd_length(d)
                                                if l < 1e-6 { continue }
                                                let e = d * ((l - c.l * s) / l * c.k / (wa + wb))
                                                p[a] += e * wa
                                                p[b] -= e * wb
                                            }
                                            if q.legs {
                                                // what lies between the thighs and the seat stays there
                                                for x in from..<end {
                                                    var on = false
                                                    if let y = up {
                                                        let m = inv * (p[x] - O)
                                                        if m.z < waist.z + 0.20 * s && p[x].y < y + 0.035 * s {
                                                            on = true
                                                            p[x].y = max(p[x].y, y + 0.012)
                                                            old[x] += (p[x] - old[x]) * 0.7
                                                        }
                                                        if let z = chairBack, m.z < waist.z + z { p[x] += R3 * V3(0, 0, waist.z + z - m.z) }
                                                    }
                                                    if on { continue }
                                                    for j in 0..<bones {
                                                        let b = bars[j], ab = b.1 - b.0,
                                                            t = clampf(simd_dot(p[x] - b.0, ab) / max(simd_length_squared(ab), 1e-6), 0, 1),
                                                            v = p[x] - (b.0 + ab * t), rr = b.2 + (b.3 - b.2) * t + gap,
                                                            l2 = simd_length_squared(v)
                                                        if l2 < rr * rr {
                                                            let l = max(sqrt(l2), 1e-5), d = v * ((rr - l) / l)
                                                            p[x] += d
                                                            old[x] += d * 0.92
                                                        }
                                                    }
                                                }
                                                if r > 0 || rounds < 4 {
                                                    for j in 1..<bones {
                                                        Swing.press(
                                                            p, old, home, q.at, R, C, q.f.loop, bars[j], gap, seated: up != nil,
                                                            marks: j < 5 ? 6 : 2)
                                                    }
                                                }  // in the first round the threads still pull everything about
                                            } else {
                                                let ch = at(rig.chest)
                                                for x in from..<end {
                                                    var d = p[x] - ch
                                                    d.y = 0
                                                    let d0 = home[x] - ch, m0 = simd_length(V2(d0.x, d0.z)) - 0.004, l = simd_length(d)
                                                    if l < m0 && l > 1e-4 { p[x] += d * ((m0 - l) / l) }
                                                }
                                            }
                                        }
                                        // however a leg kicks: no point runs faster than cloth can
                                        if raised > 0 {
                                            for x in from..<end {
                                                let q = p[x]
                                                p[x] = was[x] + (p[x] - was[x]) * (1 - 0.8 * raised)
                                                old[x] += p[x] - q
                                            }
                                        }
                                        let most = 2.6 * h * s
                                        for x in from..<end {
                                            let b = (home[x] - last[x]) / Float(steps), v = p[x] - old[x] - b, l = simd_length(v)
                                            if l > most { old[x] = p[x] - b - v * (most / l) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        // every point becomes a bone: where it is, and which way the cloth faces there
        let is_ = 1 / s
        p.withUnsafeBufferPointer { b in
            for q in nets {
                let C = q.f.cols
                for r in 0..<q.f.rows {
                    for c in 0..<C {
                        let x = q.at + r * C + c
                        if r == 0 {
                            rig.palette[S + x] = Swing.blend(rig, q.f.sk[c])
                            continue
                        }
                        let T = inv * Swing.frame(b, q.at, r, c, q.f.rows, C, q.f.loop) * bindF[x].transpose, m = inv * (b[x] - O) * is_,
                            o = m - T * bindP[x]
                        rig.palette[S + x] = simd_float4x4(V4(T.columns.0, 0), V4(T.columns.1, 0), V4(T.columns.2, 0), V4(o, 1))
                    }
                }
            }
        }
        _ = N
    }
    @inline(__always) private static func blend(_ rig: Rig, _ k: (UInt32, UInt32)) -> simd_float4x4 {
        var a = simd_float4x4(0)
        for j in 0..<4 {
            let w = Float(k.1 >> (8 * UInt32(j)) & 255) / 255
            if w > 0 { a += w * rig.palette[Int(k.0 >> (8 * UInt32(j)) & 255)] }
        }
        return a
    }
}

import Foundation
import simd

struct Look {
    var skin = V3(0.78, 0.55, 0.42), hair = V3(0.12, 0.08, 0.05), top = V3(0.2, 0.3, 0.5), legs = V3(0.15, 0.17, 0.22),
        shoes = V3(0.08, 0.07, 0.07)
    // person: name of a scan; hat 1 beret, 2 cap, 3 police cap, 4 hood
    var style = -1, longHair = false, skirt = false, hat = 0, bag = false, scarf: V3? = nil, coat = false, build: Float = 1,
        person: String? = nil, dye = V3(1, 1, 1), tall: Float = 1, who: Persona? = nil
    /// the individual behind this look; a bare scan name stands for that scan as it is
    var persona: Persona? {
        if let w = who { return w }
        guard let p = person else { return nil }
        var w = Persona()
        w.name = "\(p) \(dye) \(hat)"
        w.body = p
        w.head = p.hasPrefix("f") ? "f11" : p
        w.face = p
        w.dye[0] = dye * 0.5
        w.tall = tall
        return w
    }
    var scanned: Bool { person.map { Scans.shared?.info($0) != nil && Body.canMove($0) } ?? false }
    static func random(_ r: inout RNG) -> Look {
        var l = Look()
        l.skin = r.pick([
            V3(0.86, 0.64, 0.52), V3(0.78, 0.55, 0.42), V3(0.60, 0.39, 0.27), V3(0.42, 0.26, 0.18), V3(0.27, 0.165, 0.115),
            V3(0.82, 0.60, 0.45)
        ])
        l.hair = r.pick([
            V3(0.05, 0.04, 0.035), V3(0.13, 0.075, 0.04), V3(0.33, 0.19, 0.08), V3(0.55, 0.40, 0.20), V3(0.40, 0.38, 0.37),
            V3(0.36, 0.10, 0.04)
        ])
        l.top = r.pick([
            V3(0.09, 0.12, 0.22), V3(0.45, 0.08, 0.08), V3(0.62, 0.58, 0.48), V3(0.08, 0.20, 0.15), V3(0.32, 0.22, 0.13),
            V3(0.60, 0.60, 0.60), V3(0.55, 0.36, 0.08), V3(0.06, 0.06, 0.07), V3(0.28, 0.40, 0.52), V3(0.48, 0.24, 0.32)
        ])
        l.legs = r.pick([V3(0.06, 0.08, 0.15), V3(0.05, 0.05, 0.06), V3(0.34, 0.29, 0.21), V3(0.18, 0.19, 0.21), V3(0.10, 0.15, 0.26)])
        l.longHair = r.chance(0.45)
        l.skirt = l.longHair && r.chance(0.4)
        l.hat = r.chance(0.14) ? 1 : (r.chance(0.1) ? 2 : (r.chance(0.07) ? 4 : 0))
        l.scarf = r.chance(0.28) ? r.pick([V3(0.55, 0.08, 0.08), V3(0.75, 0.62, 0.35), V3(0.15, 0.25, 0.45), V3(0.7, 0.7, 0.68)]) : nil
        l.coat = r.chance(0.35)
        l.bag = r.chance(0.18)
        l.build = r.r(0.92, 1.14)
        return l
    }
    static let zelie: Look = {
        var l = Look()
        l.style = 4
        l.skin = V3(0.66, 0.43, 0.30)
        l.hair = V3(0.07, 0.045, 0.035)
        l.top = V3(0.80, 0.52, 0.06)
        l.legs = V3(0.06, 0.08, 0.14)
        l.shoes = V3(0.75, 0.75, 0.72)
        l.longHair = true
        l.scarf = V3(0.10, 0.36, 0.38)
        l.bag = true
        l.person = "f08"
        l.who = Crowd.zelie
        return l
    }()
    static let cop: Look = {
        var l = Look()
        l.top = V3(0.03, 0.05, 0.13)
        l.legs = V3(0.03, 0.04, 0.09)
        l.hat = 3
        l.person = "m05"
        l.who = Crowd.cop
        return l
    }()
    static let goon: Look = {
        var l = Look()
        l.top = V3(0.05, 0.05, 0.055)
        l.legs = V3(0.05, 0.05, 0.055)
        l.hair = V3(0.05, 0.04, 0.04)
        l.scarf = V3(0.42, 0.05, 0.08)
        l.coat = true
        l.build = 1.16
        l.person = "m08"
        l.who = Crowd.goon
        return l
    }()
    static let baron: Look = {
        var l = Look()
        l.top = V3(0.36, 0.05, 0.12)
        l.legs = V3(0.06, 0.05, 0.07)
        l.hair = V3(0.5, 0.48, 0.46)
        l.coat = true
        l.hat = 1
        l.build = 1.22
        l.person = "b03"
        l.who = Crowd.baron
        return l
    }()
}

struct Pose {
    enum Act { case stand, move, down, ride, kneel }
    // what a scanned person should be doing, and whether the arms follow the game instead of the recording
    var act = Act.stand, arms = false, fist = false
    // seconds since somebody who fell began to get up, below 0 while falling and lying; supine: from the back
    var supine = false, rise: Float = -1
    var hipsY: Float = 0, sway: Float = 0, hips = V3(0, 0, 0), spine = V3(0, 0, 0), head = V3(0, 0, 0)
    var aL = V3(0, 0, 0.06), eL: Float = -0.15, aR = V3(0, 0, -0.06), eR: Float = -0.15
    var lL = V3(0, 0, 0), kL: Float = 0.03, lR = V3(0, 0, 0), kR: Float = 0.03
    static func mix(_ a: Pose, _ b: Pose, _ t: Float) -> Pose {
        var p = Pose()
        p.hipsY = a.hipsY + (b.hipsY - a.hipsY) * t
        p.sway = a.sway + (b.sway - a.sway) * t
        p.hips = mix3(a.hips, b.hips, t)
        p.spine = mix3(a.spine, b.spine, t)
        p.head = mix3(a.head, b.head, t)
        p.aL = mix3(a.aL, b.aL, t)
        p.aR = mix3(a.aR, b.aR, t)
        p.lL = mix3(a.lL, b.lL, t)
        p.lR = mix3(a.lR, b.lR, t)
        p.eL = a.eL + (b.eL - a.eL) * t
        p.eR = a.eR + (b.eR - a.eR) * t
        p.kL = a.kL + (b.kL - a.kL) * t
        p.kR = a.kR + (b.kR - a.kR) * t
        return p
    }
    /// standing: weight on one leg, then the other, breathing, looking about
    static func idle(_ t: Float) -> Pose {
        var p = Pose()
        let w = clampf(sin(t * 0.33) * 2.4, -1, 1), l = max(0, -w), r = max(0, w)
        p.sway = 0.030 * w
        p.hips.z = 0.045 * w
        p.hips.y = 0.05 * w
        p.spine = V3(sin(t * 1.6) * 0.012, -0.05 * w, -0.055 * w)
        p.hipsY = -0.008
        let lean = -p.hips.z - p.sway / 0.92
        p.lL = V3(-0.13 * l, 0, 0.040 + lean)
        p.lR = V3(-0.13 * r, 0, -0.035 + lean)
        p.kL = 0.03 + 0.26 * l
        p.kR = 0.03 + 0.26 * r
        p.aL = V3(sin(t * 1.3) * 0.02 - 0.03 * l, 0, -0.055)
        p.aR = V3(-sin(t * 1.3) * 0.02 - 0.03 * r, 0, 0.055)
        p.eL = -0.18 - 0.10 * l
        p.eR = -0.16 - 0.10 * r
        p.head = V3(sin(t * 0.37) * 0.04, sin(t * 0.5) * 0.24, 0.02 * w)
        return p
    }
    // thigh and knee angles through one stride, in degrees, tenths of a cycle from heel strike: published averages for people walking and running
    private static let thighW: [Float] = [24, 19, 11, 2, -8, -16, -10, 6, 20, 26], kneeW: [Float] = [4, 15, 14, 7, 4, 9, 35, 60, 50, 18],
        thighR: [Float] = [29, 20, 4, -14, -18, -6, 18, 38, 46, 40], kneeR: [Float] = [13, 42, 38, 22, 38, 75, 104, 98, 62, 22]
    private static func curve(_ a: [Float], _ u: Float) -> Float {
        let x = (u - floor(u)) * 10, i = Int(x) % 10, f = x - floor(x)
        let p0 = a[(i + 9) % 10], p1 = a[i], p2 = a[(i + 1) % 10], p3 = a[(i + 2) % 10]
        return p1 + 0.5 * f * (p2 - p0 + f * (2 * p0 - 5 * p1 + 4 * p2 - p3 + f * (3 * (p1 - p2) + p3 - p0)))
    }
    private static func leg(_ u: Float, _ run: Float, _ amp: Float) -> (Float, Float) {
        let k = Float.pi / 180
        return (
            (curve(thighW, u) * (1 - run) + curve(thighR, u) * run) * amp * k,
            max((curve(kneeW, u) * (1 - run) + curve(kneeR, u) * run) * (0.35 + 0.65 * amp) * k, 0.02)
        )
    }
    /// how far the lowest point of a shoe is below the hip
    private static func reach(_ l: (Float, Float)) -> Float {
        let s = l.0 - l.1
        return 0.42 * cos(l.0) + 0.50 * cos(s) + max(0.05 * sin(s), -0.12 * sin(s))
    }
    static func runs(_ speed: Float) -> Float { clampf((speed - 2.2) / 3.0, 0, 1) }
    static func amp(_ speed: Float) -> Float { clampf(0.45 + 0.42 * speed, 0.45, 1.12) }
    private static let strides: [Float] = (0...10).map { i in
        let r = Float(i) / 10, e = 0.5 - 0.22 * r
        func z(_ u: Float) -> Float {
            let l = leg(u, r, 1)
            return 0.42 * sin(l.0) + 0.50 * sin(l.0 - l.1)
        }
        return (z(0.02) - z(e)) / (e - 0.02)
    }
    /// phase per second that keeps the planted foot still on the ground
    static func cadence(_ speed: Float) -> Float {
        let r = runs(speed) * 10, i = min(Int(r), 9), st = strides[i] + (strides[i + 1] - strides[i]) * (r - Float(i))
        return 2 * .pi * speed / max(st * amp(speed), 0.3)
    }
    /// left heel lands at phase 0, right heel at pi
    static func move(_ ph: Float, _ run: Float, _ amp: Float = 1) -> Pose {
        var p = Pose()
        p.act = .move
        let u = ph / (2 * .pi), c = cos(ph), s = sin(ph), l = leg(u, run, amp), r = leg(u + 0.5, run, amp)
        p.hips = V3(0, -c * 0.075 * amp, s * 0.040 * (1 - 0.5 * run))
        p.sway = s * 0.020 * (1 - 0.6 * run)
        p.lL = V3(-l.0, -p.hips.y * 0.8, -p.hips.z - 0.012)
        p.lR = V3(-r.0, -p.hips.y * 0.8, -p.hips.z + 0.012)
        p.kL = l.1
        p.kR = r.1
        p.hipsY = max(reach(l), reach(r)) - 0.932
        // running leaves the ground between steps
        if run > 0 {
            let v = (u * 2 - floor(u * 2)) / 2, t = (v - 0.28) / 0.22,
                y =
                    v < 0.28
                    ? reach(leg(v, run, amp))
                    : (reach(leg(0.28, run, amp)) * (1 - t) + reach(leg(0, run, amp)) * t + 0.05 * run * 4 * t * (1 - t))
            p.hipsY += (y - 0.932 - p.hipsY) * run
        }
        let a = cos(ph - 0.25) * (0.34 + run * 0.42) * amp
        p.aL = V3(a + 0.03 - run * 0.10, 0, 0.02 + run * 0.10)
        p.aR = V3(-a + 0.03 - run * 0.10, 0, -0.02 - run * 0.10)
        p.eL = -0.26 - run * 1.20 + min(0, a) * 0.55
        p.eR = -0.26 - run * 1.20 + min(0, -a) * 0.55
        p.spine = V3(0.035 + run * 0.17, c * (0.13 + run * 0.12) * amp, -p.hips.z * 1.15)
        p.head = V3(-0.02 - run * 0.10, -(p.hips.y + p.spine.y) * 0.85, 0)
        return p
    }
    static let ride: Pose = {
        var p = Pose()
        p.act = .ride
        p.hipsY = -0.10
        p.lL = V3(-1.25, 0, 0.12)
        p.lR = V3(-1.25, 0, -0.12)
        p.kL = 1.15
        p.kR = 1.15
        p.aL = V3(-0.95, 0, 0.18)
        p.aR = V3(-0.95, 0, -0.18)
        p.eL = -0.55
        p.eR = -0.55
        p.spine.x = 0.06
        return p
    }()
    static let down: Pose = {
        var p = Pose()
        p.act = .down
        p.hipsY = -0.80
        p.hips = V3(-1.5, 0, 0)
        p.aL = V3(-0.3, 0, 1.2)
        p.aR = V3(0.2, 0, -0.9)
        p.lL = V3(-0.25, 0, 0.2)
        p.kL = 0.5
        p.lR = V3(0.05, 0, -0.18)
        p.eL = -0.5
        return p
    }()
    static let hands: Pose = {
        var p = Pose()
        p.arms = true
        p.aL = V3(-0.3, 0, 2.5)
        p.aR = V3(-0.3, 0, -2.5)
        p.eL = -0.5
        p.eR = -0.5
        p.spine.x = 0.05
        return p
    }()
    static func aim(_ base: Pose, _ pitch: Float) -> Pose {
        var p = base
        p.arms = true
        p.aR = V3(-1.5 - pitch, 0.12, 0)
        p.eR = -0.05
        p.aL = V3(-1.25 - pitch, -0.55, 0)
        p.eL = -0.6
        p.spine.y = 0
        p.head.x = -pitch * 0.5
        return p
    }
    static func punch(_ base: Pose, _ t: Float) -> Pose {
        var p = base
        p.arms = true
        p.fist = true
        let k = sin(clampf(t, 0, 1) * .pi)
        p.aR = V3(-1.55 * k - 0.4, 0.2 * k, -0.1)
        p.eR = -1.9 * (1 - k)
        p.aL = V3(-0.8, -0.2, 0.1)
        p.eL = -1.7
        p.spine = V3(0.15, 0.55 * k - 0.15, 0)
        return p
    }
}

/// Animated figure
final class Figure {
    static let joints: [V3] = [
        V3(0, 0.95, 0), V3(0, 1.06, 0), V3(0, 1.50, 0), V3(0.19, 1.42, 0), V3(0.225, 1.14, 0), V3(-0.19, 1.42, 0), V3(-0.225, 1.14, 0),
        V3(0.092, 0.92, 0), V3(0.10, 0.50, 0), V3(-0.092, 0.92, 0), V3(-0.10, 0.50, 0)
    ]
    static let parent = [-1, 0, 1, 1, 3, 1, 5, 0, 7, 0, 9]
    let node = Node(), body = Node()
    var skin: Node { scan?.node ?? body }
    var bones: [Node] = [], pose = Pose(), phase: Float = 0, held: Node?
    // a scanned body when the pack has one; `scene` is something to do while standing still
    private(set) var scan: Body?
    var speed: Float = 0, scene: String?, gaze: V3?, tall: Float = 1
    struct Shape { var lods: [Geo], rt: [(Int, Geo)] }
    /// bodies are built once per look and shared
    static var cache: [String: Shape] = [:]
    private static let lock = NSLock()
    static func prepare(_ looks: [Look]) {
        var all = looks.filter(\.scanned).compactMap(\.persona)
        // her helmet too, or the first ride would stutter
        if let z = all.first(where: { $0.name == "zelie" }) { all.append(Body.helmeted(z)) }
        Cast.shared?.prepare(all)
        let want = looks.filter { !$0.scanned && cache["\($0)"] == nil }
        var out: [([(Mesh, [UInt8])], [(Int, Mesh)])?] = Array(repeating: nil, count: want.count)
        out.withUnsafeMutableBufferPointer { b in
            let p = UncheckedBox(b)
            DispatchQueue.concurrentPerform(iterations: want.count * 3) { n in
                let s = Sculptor(want[n / 3]), r = s.build(n % 3)
                lock.lock()
                if p.v[n / 3] == nil { p.v[n / 3] = (Array(repeating: (Mesh(), []), count: 3), s.pieces()) }
                p.v[n / 3]!.0[n % 3] = r
                lock.unlock()
            }
        }
        for (i, l) in want.enumerated() {
            cache["\(l)"] = Shape(lods: out[i]!.0.map { $0.0.geo(skin: $0.1)! }, rt: out[i]!.1.map { ($0.0, $0.1.geo()!) })
        }
    }
    static func shape(_ l: Look) -> Shape {
        let k = "\(l)"
        if let c = cache[k] { return c }
        prepare([l])
        return cache[k]!
    }
    init(_ l: Look) {
        if let w = l.persona, let b = Body(w) {
            scan = b
            tall = w.tall
            b.node.simdScale = V3(1, 1, 1) * w.tall
            node.addChildNode(b.node)
            return
        }
        let s = Figure.shape(l)
        for (i, j) in Figure.joints.enumerated() {
            let n = Node(), p = Figure.parent[i]
            n.simdPosition = p < 0 ? j : j - Figure.joints[p]
            if p < 0 { node.addChildNode(n) } else { bones[p].addChildNode(n) }
            bones.append(n)
        }
        body.geometry = s.lods[0]
        body.lods = [(6.5, s.lods[1]), (24, s.lods[2])]
        body.bones = bones
        body.bind = Figure.joints
        body.rtParts = s.rt.map { ($0.0, $0.1, matrix_identity_float4x4) }
        node.addChildNode(body)
    }
    func apply(_ target: Pose, _ dt: Float, rate: Float = 14) {
        pose = Pose.mix(pose, target, 1 - exp(-rate * dt))
        if let b = scan {
            b.holding = held != nil
            b.apply(target, pose, speed: speed, scene: scene, dt, rate, gaze: gaze, at: node)
            return
        }
        let p = pose
        bones[0].simdPosition = V3(p.sway, 0.95 + p.hipsY, 0)
        bones[0].simdEulerAngles = p.hips
        bones[1].simdEulerAngles = p.spine
        bones[2].simdEulerAngles = p.head
        bones[3].simdEulerAngles = p.aL
        bones[4].simdEulerAngles = V3(p.eL, 0, 0)
        bones[5].simdEulerAngles = p.aR
        bones[6].simdEulerAngles = V3(p.eR, 0, 0)
        bones[7].simdEulerAngles = p.lL
        bones[8].simdEulerAngles = V3(p.kL, 0, 0)
        bones[9].simdEulerAngles = p.lR
        bones[10].simdEulerAngles = V3(p.kR, 0, 0)
    }
    /// something that stays level in a hand: 0 left, 1 right
    func carry(_ t: Thing?, _ k: Int) { carry(t.map { Thing.node($0) }, k, t?.hold ?? .free) }
    /// the same for something that is more than one thing, such as an umbrella that opens; `h` says how the hand lies round it
    func carry(_ n: Node?, _ k: Int, _ h: Hold) {
        guard let b = scan else { return }
        for c in b.level[k].children { c.removeFromParentNode() }
        b.clasp[k] = h
        if let n {
            b.level[k].addChildNode(n)
            b.seat(k)
        }
    }
    func reach(_ k: Int, _ at: V3?, _ w: Float = 1) { scan?.reach[k] = at.map { ($0, w) } }
    /// hands empty, arms down, mouth shut: before somebody else gets this body
    func clear() {
        for k in 0..<2 {
            carry(nil, k)
            reach(k, nil)
        }
        scan?.speaks = false
        scan?.served = false
        for c in scan?.top.children ?? [] { c.removeFromParentNode() }
        scan?.node.shell = 0
        scene = nil
        node.isHidden = false
        for n in node.children where n !== scan?.node && n !== body { n.removeFromParentNode() }
    }
    func hold(_ n: Node?) {
        held?.removeFromParentNode()
        held = n
        if let n = n {
            if let b = scan {
                n.simdPosition = V3(0, -0.075, 0.025)
                b.hand.addChildNode(n)
                return
            }
            n.simdPosition = V3(0, -0.31, 0.03)
            bones[6].addChildNode(n)
        }
    }
}
final class UncheckedBox<T>: @unchecked Sendable {
    var v: T
    init(_ x: T) { v = x }
}

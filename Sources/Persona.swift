import Metal
import simd
import Foundation

/// What the shaders know about one person. Must match Person in 35_people.metal.
struct GPerson {
    var skin = V4(0.6, 0.35, 0.24, 1), hair = V4(0.03, 0.02, 0.015, 0), iris = V4(0.10, 0.055, 0.025, 0.36),
        eyeR = V4(-0.03, 1.6125, 0.0294, 0.0155), eyeL = V4(0.03, 1.6125, 0.0294, 0.0155), headA = V4(1, 1, 1, 0), headB = V4(1, 1, 1, 0),
        body = V4(1, 1, 1, 0), face = V4(0, 0, 0, 0), lip = V4(1, 1, 1, 0)
    var tex = SIMD4<UInt32>(0, 0, 0, 0), maps = SIMD4<UInt32>(0, 0, 0, 0), tune = V4(0, 0, 0, 0), more = V4(0, 0, 0, 0),
        wear = (
            V4(1, 1, 1, 1), V4(1, 1, 1, 1), V4(1, 1, 1, 1), V4(1, 1, 1, 1), V4(1, 1, 1, 1), V4(1, 1, 1, 1), V4(1, 1, 1, 1), V4(1, 1, 1, 1)
        )
    private(set) static var last = 0
    static let buffer: MTLBuffer = {
        let b = GPU.need(GPU.dev.makeBuffer(length: 512 * MemoryLayout<GPerson>.stride, options: .storageModeShared))
        b.label = "people"
        var p = GPerson()
        for i in 0..<512 { memcpy(b.contents() + i * MemoryLayout<GPerson>.stride, &p, MemoryLayout<GPerson>.stride) }
        return b
    }()
    static func store(_ p: GPerson, _ i: Int) {
        guard i < 512 else { GPU.stop("too many people in the table") }
        last = max(i, last)
        var q = p
        memcpy(buffer.contents() + i * MemoryLayout<GPerson>.stride, &q, MemoryLayout<GPerson>.stride)
    }
}

/// One individual: which scans the body and head come from, how both are reshaped, colours, hair and clothes.
struct Persona {
    // body and head meshes; `face` is a second scan whose features are laid over the head by `share`
    var name = "", body = "f05", head = "f11", face = "f05", share: Float = 1
    var mixed: [Float] = [0, 0, 0, 0], form = Form()  // how much of the shape of each scanned face of that sex
    var skin = V3(0.62, 0.36, 0.25), contrast: Float = 1, hair = V3(0.035, 0.022, 0.015), grey: Float = 0, iris = V3(0.10, 0.055, 0.025),
        lip = V4(1, 1, 1, 0)
    var age: Float = 0, stubble: Float = 0, flush: Float = 0.3, girth: Float = 0, bust: Float = 0, shoulders: Float = 0, tall: Float = 1,
        headSize: Float = 1
    var style = Hair.Style.scan, beard: Float = 0, dye: [V3?] = [nil, nil, nil, nil, nil, nil, nil, nil], outfit: [Wear] = []
    var streetFace = false
    var coded = false  // a head carved in code instead of the scan, only for comparison
    // a weave of the shader laid over the scanned cloth (one more than its number); plain leaves the print off the T-shirt
    var pattern = 0, plain = false
    var walk = 0, stoop: Float = 0, mood: Float = 0  // mood: -0.3 stern ... 0.5 smiling
    var female: Bool { body.hasPrefix("f") }
}

/// Builds people out of the scans: takes them apart, reshapes them, dresses them and gives them hair.
final class Cast {
    static let shared = Scans.shared.map { Cast($0) }
    enum Kind: UInt32 { case cloth = 0, face, eye, hair, made, hard, mouth, lash, hand }
    /// a growing body: vertices, bone weights, solid and see-through triangles
    struct Soup {
        // Only the CPU fitting pass needs to remember which piece made each vertex.
        var trace: Opening.Trace?
        // how the cloth added next folds, see Folds.cut
        var v: [PV] = [], sk: [UInt8] = [], o: [UInt32] = [], c: [UInt32] = [], cut: UInt32 = 0
        mutating func add(
            _ p: V3, _ n: V3, _ uv: V2, col: V3 = V3(1, 1, 1), ao: Float = 1, mat: Int, kind: Kind, sub: Int = 0, sk s: (UInt32, UInt32)
        ) -> UInt32 {
            func u(_ f: Float) -> UInt32 { UInt32(clampf(f, 0, 1) * 255 + 0.5) }
            v.append(
                PV(
                    px: p.x, py: p.y, pz: p.z, n: Geo.packed(n), u: uv.x, v: uv.y,
                    c: u(max(col.x, 0).squareRoot()) | u(max(col.y, 0).squareRoot()) << 8 | u(max(col.z, 0).squareRoot()) << 16 | 255 << 24,
                    aux: UInt32(mat) | (kind == .cloth || kind == .made ? cut << 8 : 0) | u(ao) << 16
                        | (kind.rawValue << 4 | UInt32(sub & 15)) << 24))
            withUnsafeBytes(of: s.0) { sk.append(contentsOf: $0) }
            withUnsafeBytes(of: s.1) { sk.append(contentsOf: $0) }
            return UInt32(v.count - 1)
        }
    }
    /// one scanned person, one distance version, unpacked
    final class Base {
        // role 0 body, 1 head, 2 cut-out; code = Kind << 4 | sub
        var p: [V3] = [], n: [V3] = [], uv: [V2] = [], sk: [(UInt32, UInt32)] = [], role: [UInt8] = [], tri: [UInt32] = [],
            triRole: [UInt8] = [], code: [UInt8] = [], weld: [Int32] = [], welds = 0, mats = [0, 0, 0]
        var hinges: [Hinge] = []
        var parents: [SIMD2<Int>] = []
        func bones(_ i: Int) -> [(Int, Float)] {
            let a = sk[i].0, b = sk[i].1
            return (0..<4).compactMap { k in
                let w = Float(b >> (8 * UInt32(k)) & 255) / 255
                return w > 0 ? (Int(a >> (8 * UInt32(k)) & 255), w) : nil
            }
        }
    }
    struct Skel {
        var pos: [V3], parent: [Int], child: [Int], name: [String]
        func at(_ n: String) -> Int { name.firstIndex(of: "Bip01 " + n) ?? 0 }
    }
    let s: Scans
    private var bases: [String: [Base]] = [:], skels: [String: Skel] = [:], maps: [String: [V3]] = [:],
        made: [String: (geo: [Geo], hair: HairGeo?, id: Int, out: Outline, flaps: [Flap])] = [:]
    private var refined: [String: Base] = [:]
    private let lock = NSLock()
    static let all = ["f05", "f08", "f11", "f14", "m05", "m08", "m14", "b03"]
    static let grid = 192
    /// pieces of the body pictures that need naming by hand, by where their middle lies: left, top, right, bottom, what it is. U underneath, X belt, watch or tie
    private static let parts: [String: [(Float, Float, Float, Float, Character)]] = [
        "f05": [(0.40, 0.70, 0.62, 0.95, "U"), (0.46, 0.40, 0.58, 0.70, "U")], "f08": [(0.36, 0.77, 0.64, 0.90, "X")],
        "f11": [(0, 0.28, 0.32, 0.395, "X"), (0.68, 0.28, 1, 0.395, "X"), (0.45, 0.50, 0.55, 0.61, "U")],
        "f14": [(0.45, 0.42, 0.55, 0.54, "U")], "m05": [(0.45, 0.62, 0.55, 0.75, "U"), (0.40, 0.81, 0.60, 0.93, "X")],
        "m08": [(0.42, 0.88, 0.58, 1, "U")], "m14": [],
        "b03": [
            (0.38, 0.86, 0.60, 1, "X"), (0.45, 0.45, 0.55, 0.62, "U"), (0.32, 0.40, 0.39, 0.55, "U"), (0.61, 0.40, 0.68, 0.55, "U"),
            (0.30, 0.14, 0.36, 0.30, "U"), (0.64, 0.14, 0.70, 0.30, "U"), (0.35, 0.01, 0.38, 0.14, "U"), (0.62, 0.01, 0.65, 0.14, "U")
        ]
    ]
    /// names every connected piece of a body: S skin, T top, E sleeve, L legs, B shoes, U underneath, K skirt, X the rest
    private func pieces(_ n: String, _ b: Base, _ k: Skel) -> [Character] {
        var up = Array(0..<b.p.count)
        func root(_ i: Int) -> Int {
            var a = i
            while up[a] != a {
                up[a] = up[up[a]]
                a = up[a]
            }
            return a
        }
        let hands = Set(k.name.indices.filter { k.name[$0].hasSuffix(" Hand") || k.name[$0].contains("Finger") })
        for t in stride(from: 0, to: b.tri.count, by: 3) where b.role[Int(b.tri[t])] == 0 {
            let a = root(Int(b.tri[t]))
            up[root(Int(b.tri[t + 1]))] = a
            up[root(Int(b.tri[t + 2]))] = a
        }
        struct Box { var u0 = V2(9, 9), u1 = V2(-9, -9), y0: Float = 9, y1: Float = -9, x0: Float = 9, x1: Float = 0, hand = 0, n = 0 }
        var box: [Int: Box] = [:]
        for i in b.p.indices where b.role[i] == 0 {
            var q = box[root(i)] ?? Box()
            q.u0 = simd_min(q.u0, b.uv[i])
            q.u1 = simd_max(q.u1, b.uv[i])
            q.y0 = min(q.y0, b.p[i].y)
            q.y1 = max(q.y1, b.p[i].y)
            q.x0 = min(q.x0, abs(b.p[i].x))
            q.x1 = max(q.x1, abs(b.p[i].x))
            q.n += 1
            if hands.contains(b.bones(i).max { $0.1 < $1.1 }!.0) { q.hand += 1 }
            box[root(i)] = q
        }
        let named = box.mapValues { q -> Character in
            let c = (q.u0 + q.u1) / 2
            if q.u1.y - q.u0.y < 0.36, let h = Cast.parts[n]!.first(where: { c.x > $0.0 && c.x < $0.2 && c.y > $0.1 && c.y < $0.3 }) {
                return h.4
            }
            if q.hand * 2 > q.n { return "S" }
            if q.y1 < 0.42 { return "B" }
            if n == "f11" && q.y1 < 0.9 && q.x1 < 0.25 { return "L" }
            if q.y0 < 0.25 { return "L" }
            if q.x1 > 0.45 && q.x0 > 0.1 { return n == "f08" ? "S" : "E" }
            return "T"
        }
        return stride(from: 0, to: b.tri.count, by: 3).map { t in
            let a = Int(b.tri[t])
            if b.role[a] != 0 { return "T" }
            let c = named[root(a)]!
            if n == "f11" && c == "T" {
                let y = (b.p[a].y + b.p[Int(b.tri[t + 1])].y + b.p[Int(b.tri[t + 2])].y) / 3, u = b.uv[a].x
                return y < 1.10 ? "K" : (u < 0.345 || u > 0.655 ? "E" : "T")
            }
            return c
        }
    }
    private static let slot: [Character: Int] = ["T": 0, "E": 1, "L": 2, "B": 3, "U": 4, "K": 5, "X": 6]
    /// mean brightness of each slot's part of the picture, and its colour as scanned
    private static let bright: [String: [Float]] = [
        "f05": [0.520, 0.446, 0.0706, 0.0613, 0.310, 0.3, 0.2], "f08": [0.504, 0.5, 0.0571, 0.0237, 0.5, 0.3, 0.393],
        "f11": [0.525, 0.608, 0.130, 0.0125, 0.948, 0.319, 0.126], "f14": [0.498, 0.209, 0.018, 0.0147, 0.0188, 0.3, 0.2],
        "m05": [0.681, 0.103, 0.0386, 0.0947, 0.0638, 0.3, 0.0703], "m08": [0.476, 0.489, 0.0213, 0.0143, 0.521, 0.3, 0.2],
        "m14": [0.512, 0.135, 0.228, 0.0289, 0.4, 0.3, 0.2], "b03": [0.245, 0.233, 0.0125, 0.0068, 0.574, 0.3, 0.866]
    ]
    private static let worn: [String: (legs: V3, shoes: V3)] = [
        "f05": (V3(0.038, 0.077, 0.102), V3(0.05, 0.03, 0.022)), "f08": (V3(0.036, 0.058, 0.083), V3(0.052, 0.021, 0.012)),
        "f11": (V3(0.03, 0.03, 0.03), V3(0.023, 0.010, 0.007)), "f14": (V3(0.014, 0.019, 0.020), V3(0.02, 0.018, 0.016)),
        "m05": (V3(0.059, 0.034, 0.022), V3(0.176, 0.12, 0.07)), "m08": (V3(0.021, 0.023, 0.030), V3(0.03, 0.03, 0.03)),
        "m14": (V3(0.288, 0.214, 0.125), V3(0.10, 0.05, 0.03)), "b03": (V3(0.012, 0.013, 0.010), V3(0.02, 0.02, 0.02))
    ]
    static let faceMean: [String: V3] = [
        "f05": V3(0.593, 0.261, 0.146), "f08": V3(0.572, 0.300, 0.174), "f11": V3(0.616, 0.280, 0.140), "f14": V3(0.567, 0.266, 0.147),
        "m05": V3(0.599, 0.275, 0.174), "m08": V3(0.625, 0.301, 0.180), "m14": V3(0.660, 0.268, 0.160), "b03": V3(0.734, 0.368, 0.236)
    ]
    private static let handMean: [String: V3] = [
        "f05": V3(0.605, 0.285, 0.190), "f08": V3(0.659, 0.357, 0.254), "f11": V3(0.581, 0.291, 0.171), "f14": V3(0.586, 0.301, 0.189),
        "m05": V3(0.632, 0.301, 0.186), "m08": V3(0.511, 0.237, 0.164), "m14": V3(0.545, 0.266, 0.191), "b03": V3(0.584, 0.305, 0.223)
    ]
    init(_ s: Scans) { self.s = s }

    // MARK: the scans, taken apart
    func skel(_ n: String) -> Skel {
        lock.lock()
        defer { lock.unlock() }
        if let k = skels[n] { return k }
        let b = s.info(n)!.bones
        var ch = Array(repeating: -1, count: b.count)
        for (i, x) in b.enumerated() where x.parent >= 0 {
            if ch[x.parent] < 0 || x.name.contains("Calf") || x.name.contains("Forearm") || x.name.contains("Finger2")
                || x.name.contains("Spine")
            {
                ch[x.parent] = i
            }
        }
        let k = Skel(
            pos: b.map { x in
                let m = x.inv, t = V3(m[12], m[13], m[14])
                return -V3(
                    m[0] * t.x + m[1] * t.y + m[2] * t.z, m[4] * t.x + m[5] * t.y + m[6] * t.z, m[8] * t.x + m[9] * t.y + m[10] * t.z)
            }, parent: b.map(\.parent), child: ch, name: b.map(\.name))
        skels[n] = k
        return k
    }
    func base(_ n: String, _ l: Int) -> Base {
        lock.lock()
        if let b = bases[n], b.count > l {
            lock.unlock()
            return b[l]
        }
        lock.unlock()
        let b = (0..<3).map { unpack(n, $0) }
        lock.lock()
        bases[n] = b
        lock.unlock()
        return b[l]
    }
    func dense(_ n: String) -> Base {
        lock.lock()
        if let b = refined[n] {
            lock.unlock()
            return b
        }
        lock.unlock()
        let b = base(n, 0).copyMesh()
        let k = skel(n)
        b.refine(k.pos[k.at("LEye")])
        b.hinges = b.hingesOnFace()
        lock.lock()
        refined[n] = b
        lock.unlock()
        return b
    }
    private static func inFace(_ u: V2) -> Float {
        let d = simd_length((u - V2(0.5, 0.32)) / V2(0.158, 0.178))
        return 1 - smooth(0.70, 1.0, d)
    }
    private func unpack(_ n: String, _ l: Int) -> Base {
        let b = Base(), r = s.person(n, l)!, k = skel(n), eyeL = k.at("LEye"), eyeR = k.at("REye"), male = !n.hasPrefix("f")
        b.mats = r.mats
        b.p = r.v.map { V3($0.px, $0.py, $0.pz) }
        b.n = r.v.map { Geo.normal($0.n) }
        b.uv = r.v.map { V2($0.u, $0.v) }
        b.sk = r.sk
        b.role = r.v.map { v in UInt8(r.mats.firstIndex(of: Int(v.aux & 255)) ?? 0) }
        b.tri = r.tri
        let e = k.pos[eyeL], what = pieces(n, b, k)
        for t in stride(from: 0, to: b.tri.count, by: 3) {
            let a = Int(b.tri[t]), d = Int(b.tri[t + 1]), f = Int(b.tri[t + 2]), role = b.role[a], u = (b.uv[a] + b.uv[d] + b.uv[f]) / 3,
                c = (b.p[a] + b.p[d] + b.p[f]) / 3
            b.triRole.append(role)
            let w = b.bones(a).max { $0.1 < $1.1 }!.0
            if role == 0 {
                let q = what[t / 3]
                b.code.append(q == "S" ? UInt8(Kind.hand.rawValue << 4) : UInt8(Cast.slot[q]!))
            } else if role == 2 {
                b.code.append(
                    UInt8(Kind.lash.rawValue << 4) | (simd_length(c - V3(c.x > 0 ? e.x : -e.x, e.y, e.z)) < 0.045 && c.z > e.z ? 0 : 1))
            }  // lashes, or locks of hair
            else if w == eyeL || w == eyeR, u.y > 0.8 {
                b.code.append(UInt8(Kind.eye.rawValue << 4) | (c.x > 0 ? 1 : 0))
            } else if u.x < 0.21 && u.y > 0.59 && simd_distance(c, V3(0, e.y - 0.063, e.z + (male ? 0.024 : 0.016))) < 0.070
                && c.z > e.z - 0.060
            {
                b.code.append(UInt8(Kind.mouth.rawValue << 4))
            } else {
                let shell =
                    n == "f11" && c.y > e.y - 0.10
                    && ((u.y > 0.62 && u.x > 0.13) || (u.y < 0.055 && (u.x < 0.14 || u.x > 0.86 || abs(u.x - 0.5) < 0.11)))
                b.code.append(UInt8(Kind.face.rawValue << 4) | (shell ? 1 : 0))
            }
        }  // a bun or anything else that is not head
        if n == "f11" { Cast.close(b, e, UInt32(k.at("Head"))) }
        var ix: [SIMD3<Int32>: Int32] = [:]
        for (i, p) in b.p.enumerated() {
            let q = SIMD3<Int32>(Int32(p.x * 8000) + Int32(b.role[i]) * 1_000_000, Int32(p.y * 8000), Int32(p.z * 8000))
            if let w = ix[q] {
                b.weld.append(w)
            } else {
                let w = Int32(ix.count)
                ix[q] = w
                b.weld.append(w)
            }
        }
        b.welds = ix.count
        if l > 0 { Cast.corners(b, n, l) }
        return b
    }
    /// the scanned hair of this head was wound into a bun. It goes, with everything that hung on it alone, and the skull underneath is closed ring by ring
    /// for the tests: holes in the crown (loops of open edges well above the eyes) and scraps of the mouth that ended up behind the ears, for every scanned head and distance version
    func flaws() -> [(name: String, holes: Int, scraps: Int)] {
        var out: [(name: String, holes: Int, scraps: Int)] = []
        for n in ["f05", "f08", "f11", "f14", "m05", "m08", "m14", "b03"] {
            let k = skel(n), e = k.pos[k.at("LEye")]
            for l in 0...3 {
                let b = l == 3 ? dense(n) : base(n, l)
                var ix: [SIMD3<Int32>: Int] = [:], at: [V3] = [], w: [Int] = []
                for p in b.p {
                    let q = SIMD3<Int32>(Int32(p.x * 8000), Int32(p.y * 8000), Int32(p.z * 8000))
                    if let i = ix[q] {
                        w.append(i)
                    } else {
                        ix[q] = at.count
                        w.append(at.count)
                        at.append(p)
                    }
                }
                var used: [SIMD2<Int>: Int] = [:], scraps = 0
                for t in 0..<(b.tri.count / 3) {
                    let q = (0..<3).map { w[Int(b.tri[t * 3 + $0])] }, mid = (at[q[0]] + at[q[1]] + at[q[2]]) / 3
                    if b.code[t] >> 4 == UInt8(Kind.mouth.rawValue) && mid.z < e.z - 0.080 { scraps += 1 }
                    if b.code[t] == UInt8(Kind.face.rawValue << 4) {
                        for j in 0..<3 {
                            let x = q[j], y = q[(j + 1) % 3]
                            if x != y { used[SIMD2(min(x, y), max(x, y)), default: 0] += 1 }
                        }
                    }
                }
                var near: [Int: [Int]] = [:]
                for (k, c) in used where c == 1 && at[k.x].y > e.y + 0.035 && at[k.y].y > e.y + 0.035 {
                    near[k.x, default: []].append(k.y)
                    near[k.y, default: []].append(k.x)
                }
                var left = Set(near.keys), holes = 0
                while let s0 = left.first {
                    var todo = [s0]
                    left.remove(s0)
                    while let a = todo.popLast() {
                        for c in near[a]! where left.contains(c) {
                            left.remove(c)
                            todo.append(c)
                        }
                    }
                    holes += 1
                }
                out.append((name: l == 3 ? "\(n) dense" : "\(n) version \(l)", holes: holes, scraps: scraps))
            }
        }
        return out
    }
    private static func close(_ b: Base, _ e: V3, _ head: UInt32) {
        var ix: [SIMD3<Int32>: Int] = [:], w: [Int] = []
        for p in b.p {
            let q = SIMD3<Int32>(Int32(p.x * 8000), Int32(p.y * 8000), Int32(p.z * 8000))
            if let i = ix[q] {
                w.append(i)
            } else {
                ix[q] = ix.count
                w.append(ix.count - 1)
            }
        }
        let face = UInt8(Kind.face.rawValue << 4)
        var up = Array(0..<ix.count), size: [Int: Int] = [:]
        func root(_ i: Int) -> Int {
            var a = i
            while up[a] != a {
                up[a] = up[up[a]]
                a = up[a]
            }
            return a
        }
        let ts = (0..<(b.tri.count / 3)).filter { b.code[$0] == face }
        func v(_ t: Int, _ j: Int) -> Int { Int(b.tri[t * 3 + j]) }
        for t in ts {
            let a = root(w[v(t, 0)])
            up[root(w[v(t, 1)])] = a
            up[root(w[v(t, 2)])] = a
        }
        for t in ts { size[root(w[v(t, 0)]), default: 0] += 1 }
        guard let main = size.max(by: { $0.value < $1.value })?.key else { return }
        for t in ts where root(w[v(t, 0)]) != main { b.code[t] = face | 1 }
        var next: [Int: (Int, Int)] = [:]
        func key(_ a: Int, _ c: Int) -> Int { min(a, c) * 1_000_000 + max(a, c) }
        for pass in 0..<2 {
            var used: [Int: Int] = [:]
            next = [:]
            for t in ts where b.code[t] == face { for j in 0..<3 { used[key(w[v(t, j)], w[v(t, (j + 1) % 3)]), default: 0] += 1 } }
            // walked the other way round, so that the new skin faces outwards
            for t in ts where b.code[t] == face {
                for j in 0..<3 {
                    let a = v(t, j), c = v(t, (j + 1) % 3)
                    if used[key(w[a], w[c])] == 1 { next[w[c]] = (w[a], c) }
                }
            }
            // the first ring still rises into the bun
            if pass == 0 && ts.count > 400 {
                let rim = Set(next.filter { b.p[$0.value.1].y > e.y }.keys)
                for t in ts where (0..<3).contains(where: { rim.contains(w[v(t, $0)]) }) { b.code[t] = face | 1 }
            }
        }
        var left = Set(next.keys)
        while let s0 = left.min()
        { /* always the same one first: a Set has another order at every start, and hair is planted on this skin */
            var a = s0, loop: [Int] = []
            while left.contains(a) {
                left.remove(a)
                loop.append(next[a]!.1)
                a = next[a]!.0
            }
            let n = loop.count, mid = loop.reduce(V3(0, 0, 0)) { $0 + b.p[$1] } / Float(n)
            if a != s0 || mid.y < e.y { continue }
            let c = V3(0, e.y + 0.022, e.z - 0.075), r = V3(0.077, 0.099, 0.102), rings = n > 14 ? 6 : (n > 8 ? 3 : 1),
                far = loop.map { simd_length((b.p[$0] - c) / r) }, mean = far.reduce(0, +) / Float(n)
            func add(_ p: V3, _ k: Float) -> UInt32 {
                let q = simd_normalize((p - c) / r), o = c + q * r * k
                b.p.append(o)
                b.n.append(simd_normalize(q / r))
                b.uv.append(V2(0.30 + o.x * 0.3, 0.06 + (o.z - c.z) * 0.1))
                b.sk.append((head, 255))
                b.role.append(1)
                return UInt32(b.p.count - 1)
            }
            // a rim of its own: seen from the old rim the new skin would run right across the picture, face and all
            var last = zip(loop, far).map { i, f in
                let v = add(b.p[i], f)
                b.p[Int(v)] = b.p[i]
                return v
            }
            func tri(_ x: UInt32, _ y: UInt32, _ z: UInt32) {
                b.tri += [x, y, z]
                b.triRole.append(1)
                b.code.append(face)
            }
            for i in loop {
                let m = simd_normalize((b.p[i] - c) / (r * r))
                for j in b.p.indices where w.indices.contains(j) && w[j] == w[i] { b.n[j] = simd_normalize(b.n[j] * 0.2 + m) }
            }
            for g in 1...rings {
                let t = Float(g) / Float(rings + 1), ring = (0..<n).map { i in add(mix3(b.p[loop[i]], mid, t), mix(far[i], mean, t)) }
                for i in 0..<n {
                    let j = (i + 1) % n
                    tri(last[i], last[j], ring[i])
                    tri(last[j], ring[j], ring[i])
                }
                last = ring
            }
            let top = add(mid, mean)
            for i in 0..<n { tri(last[i], last[(i + 1) % n], top) }
        }
    }
    /// where each point of the face picture lies in space, so that one face can take the shape of another
    func map(_ n: String) -> [V3] {
        lock.lock()
        if let m = maps[n] {
            lock.unlock()
            return m
        }
        lock.unlock()
        let b = dense(n), G = Cast.grid
        var g = Array(repeating: V3(.nan, 0, 0), count: G * G)
        let e = skel(n).pos[skel(n).at("LEye")]
        for t in stride(from: 0, to: b.tri.count, by: 3) where b.code[t / 3] == UInt8(Kind.face.rawValue << 4) {
            let i = (0..<3).map { Int(b.tri[t + $0]) }, u = i.map { b.uv[$0] * Float(G) }
            if u.contains(where: { $0.x < Float(G) * 0.3 || $0.x > Float(G) * 0.7 || $0.y > Float(G) * 0.55 }) { continue }
            let ar = (u[1].x - u[0].x) * (u[2].y - u[0].y) - (u[2].x - u[0].x) * (u[1].y - u[0].y)
            if abs(ar) < 1e-5 { continue }
            let x0 = max(0, Int(u.map(\.x).min()! - 0.5)), x1 = min(G - 1, Int(u.map(\.x).max()! + 0.5)),
                y0 = max(0, Int(u.map(\.y).min()! - 0.5)), y1 = min(G - 1, Int(u.map(\.y).max()! + 0.5))
            for y in y0...max(y0, y1) {
                for x in x0...max(x0, x1) {
                    let p = V2(Float(x) + 0.5, Float(y) + 0.5),
                        w1 = ((p.x - u[0].x) * (u[2].y - u[0].y) - (u[2].x - u[0].x) * (p.y - u[0].y)) / ar,
                        w2 = ((u[1].x - u[0].x) * (p.y - u[0].y) - (p.x - u[0].x) * (u[1].y - u[0].y)) / ar, w0 = 1 - w1 - w2
                    if min(w0, w1, w2) < -0.02 { continue }
                    var q = b.p[i[0]] * w0
                    q += b.p[i[1]] * w1
                    q += b.p[i[2]] * w2
                    g[y * G + x] = q - V3(0, e.y, e.z)
                }
            }
        }
        for _ in 0..<10 {
            var h = g
            for y in 1..<(G - 1) {
                for x in 1..<(G - 1) where g[y * G + x].x.isNaN {
                    var a = V3(0, 0, 0), c: Float = 0
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let q = g[(y + dy) * G + x + dx]
                        if !q.x.isNaN {
                            a += q
                            c += 1
                        }
                    }
                    if c > 0 { h[y * G + x] = a / c }
                }
            }
            g = h
        }
        lock.lock()
        maps[n] = g
        lock.unlock()
        return g
    }
    static func sample(_ m: [V3], _ u: V2) -> V3? {
        let G = grid, x = clampf(u.x * Float(G) - 0.5, 0, Float(G) - 1.01), y = clampf(u.y * Float(G) - 0.5, 0, Float(G) - 1.01),
            i = Int(x), j = Int(y), fx = x - Float(i), fy = y - Float(j)
        let a = m[j * G + i], b = m[j * G + i + 1], c = m[(j + 1) * G + i], d = m[(j + 1) * G + i + 1]
        if a.x.isNaN || b.x.isNaN || c.x.isNaN || d.x.isNaN { return nil }
        var r = a * ((1 - fx) * (1 - fy))
        r += b * (fx * (1 - fy))
        r += c * ((1 - fx) * fy)
        r += d * (fx * fy)
        return r
    }

    // MARK: reshaping
    static func g(_ p: V3, _ c: V3, _ r: V3) -> Float {
        let d = (p - c) / r
        return exp(-simd_dot(d, d))
    }
    /// how far each bone's flesh stands off the bone, by how heavy the person is
    private static func flesh(_ k: Skel, _ w: Persona) -> [V2] {
        k.name.map { n in
            let g = w.girth, up = max(g, 0)
            func has(_ s: String) -> Bool { n.contains(s) }
            if has("Hand") || has("Finger") || has("Foot") || has("Toe") || has("Head") || has("Eye") { return V2(1, 1) }
            if has("Spine2") { return V2(1 + g * 0.09 + w.shoulders * 0.04, 1 + g * 0.12) }
            if has("Spine") || has("Pelvis") || n == "Bip01" { return V2(1 + g * 0.13 + up * 0.06, 1 + g * 0.13 + up * 0.10) }
            if has("Thigh") { return V2(1 + g * 0.13, 1 + g * 0.13) }
            if has("Calf") { return V2(1 + g * 0.09, 1 + g * 0.09) }
            if has("UpperArm") || has("Clavicle") { return V2(1 + g * 0.13 + w.shoulders * 0.05, 1 + g * 0.13) }
            if has("Forearm") { return V2(1 + g * 0.09, 1 + g * 0.09) }
            return V2(1, 1)
        }
    }
    private static func body(_ p: V3, _ bs: [(Int, Float)], _ k: Skel, _ fl: [V2], _ w: Persona) -> V3 {
        var o = V3(0, 0, 0)
        for (b, x) in bs {
            let a = k.pos[b], c = k.child[b]
            let trunk = b <= 4 && b >= 0
            if fl[b] == V2(1, 1) {
                o += p * x
                continue
            }
            if trunk {
                let zc = a.z + 0.005
                o += V3(p.x * fl[b].x, p.y, zc + (p.z - zc) * fl[b].y) * x
            } else {
                let d = c >= 0 ? simd_normalize(k.pos[c] - a) : V3(0, 1, 0), t = simd_dot(p - a, d), q = a + d * t
                o += (q + (p - q) * fl[b].x) * x
            }
        }
        let up = max(w.girth, 0), hip = k.pos[1].y
        if up > 0 || w.bust != 0 {
            let front = smooth(-0.02, 0.09, p.z) * smooth(0.22, 0.10, abs(p.x))
            o.z +=
                up * 0.075 * front * exp(-pow((p.y - hip - 0.13) / 0.13, 2)) + w.bust * 0.022 * smooth(0.02, 0.10, p.z)
                * exp(-pow((p.y - hip - 0.36) / 0.07, 2)) * exp(-pow((abs(p.x) - 0.075) / 0.06, 2))
        }
        o.x += (p.x > 0 ? 1 : -1) * w.shoulders * 0.012 * smooth(0.10, 0.18, abs(p.x)) * smooth(hip + 0.25, hip + 0.45, p.y)
        return o
    }
    /// keeps the drawn normals and adds what the reshaping turned
    private static func renormal(_ b: Base, _ old: [V3], _ new: [V3]) -> [V3] {
        var a = Array(repeating: V3(0, 0, 0), count: b.welds), c = a
        for t in stride(from: 0, to: b.tri.count, by: 3) {
            let i = Int(b.tri[t]), j = Int(b.tri[t + 1]), k = Int(b.tri[t + 2])
            let x = simd_cross(old[j] - old[i], old[k] - old[i]), y = simd_cross(new[j] - new[i], new[k] - new[i])
            for q in [i, j, k] {
                let w = Int(b.weld[q])
                a[w] += x
                c[w] += y
            }
        }
        return b.n.indices.map { i in
            let w = Int(b.weld[i]), x = simd_length(a[w]), y = simd_length(c[w])
            if x < 1e-12 || y < 1e-12 { return b.n[i] }
            return simd_normalize(b.n[i] + c[w] / y - a[w] / x)
        }
    }

    // MARK: putting a person together
    /// how low the scanned top of a body hangs, in the middle of all directions
    private func edge(_ n: String) -> Float {
        let b = base(n, 0)
        var y = [Float](repeating: 9, count: 16)
        for t in 0..<(b.tri.count / 3) where b.triRole[t] == 0 && [0, 4, 5].contains(b.code[t]) {
            for q in 0..<3 {
                let p = b.p[Int(b.tri[t * 3 + q])]
                if abs(p.x) < 0.24 {
                    let g = Int((atan2(p.x, p.z + 0.03) / (2 * .pi) + 1) * 16) % 16
                    y[g] = min(y[g], p.y)
                }
            }
        }
        return y.sorted()[8]
    }
    /// the reshaped body and head of a person at one distance
    func soup(_ w: Persona, _ l: Int, _ body: [V3]?, _ fl: [V2], _ low: Float, _ eyes: inout [Soup], trace: Opening.Trace? = nil) -> Soup {
        var o = Soup(trace: trace)
        trace?.mark(0, "scan")
        let k = skel(w.body), bb = base(w.body, l), hb0 = l == 0 ? dense(w.head) : base(w.head, l), hk = skel(w.head),
            eb = k.pos[k.at("LEye")],
            eh = hk.pos[hk.at("LEye")], mid = V3(0, eb.y, eb.z),
            names = w.female ? ["f05", "f08", "f11", "f14"] : ["m05", "m08", "m14", "b03"]
        // the body
        // what lies at one place moves one way, or the cloth tears open at every crease of the scan
        let
            bp =
                body
                ?? bb.p.indices.map { i -> V3 in
                    if bb.role[i] != 0 { return bb.p[i] }
                    return Cast.body(bb.p[i], bb.bones(i), k, fl, w)
                }, bn = Cast.renormal(bb, bb.p, bp)
        var id: [UInt64: UInt32] = [:]
        var lift = Array(repeating: V3(0, 0, 0), count: bb.welds)
        for i in bb.p.indices where bb.role[i] == 0 { lift[Int(bb.weld[i])] += bn[i] }
        for i in lift.indices {
            let q = simd_length(lift[i])
            lift[i] = q > 0.2 ? lift[i] / q : .zero
        }
        let turn = Folds.side(w), legTop = k.pos[1].y, worn = w.outfit.contains { $0.over },
            fore = ["L", "R"].map { (k.pos[k.at("\($0) Forearm")], k.pos[k.at("\($0) Hand")]) }, suit = UInt8(Kind.cloth.rawValue) << 4 | 1,
            jacket = (0..<(bb.tri.count / 3)).contains { bb.code[$0] == suit && abs(bb.p[Int(bb.tri[$0 * 3])].x) > 0.45 }
        func fall(_ i: Int, _ c: UInt8) -> V3 {
            let cut = Folds.cut(w.body, Int(c & 15))
            // a shirt is narrower than the sleeve it comes out of, or it pokes through where the wrist bends
            if jacket, c >> 4 == UInt8(Kind.cloth.rawValue), c & 15 != 1, abs(bb.p[i].x) > 0.38 {
                // cloth stands off where it is folded
                let (e, h) = fore[bb.p[i].x > 0 ? 0 : 1], d = simd_normalize(h - e), up = simd_dot(h - bb.p[i], d),
                    m = e + d * simd_dot(bp[i] - e, d)
                return m + (bp[i] - m) * (1 - 0.55 * smooth(0.005, 0.026, up))
            }
            if c >> 4 != UInt8(Kind.cloth.rawValue) || cut == 0 || l > 1 || c & 15 == 4 || (c & 15 < 2 && worn) { return bp[i] }
            let leg = c & 15 == 2
            let h = Folds.stand(bb.p[i], leg: leg, male: !w.female, cut: cut, who: turn)
            return bp[i] + lift[Int(bb.weld[i])] * (leg ? h * smooth(legTop + 0.02, legTop - 0.10, bb.p[i].y) : max(h, 0))
        }
        let hide = Wardrobe.hidden(w, k, low: low)
        func thin(_ b: Base, _ i: Int) -> Float { b.bones(i).contains { k.name[$0.0].contains("Finger") } ? 0.06 : 0.02 }
        // what clothes hide is cut off exactly along their edge, with new points on the line
        var cuts: [SIMD3<Int32>: UInt32] = [:]
        for t in 0..<(bb.tri.count / 3) where bb.triRole[t] == 0 {
            let c = bb.code[t], kind = Kind(rawValue: UInt32(c >> 4))!, q = (0..<3).map { Int(bb.tri[t * 3 + $0]) },
                d = q.map { hide(kind, Int(c & 15), bb.p[$0]) }
            if d[0] > 0 && d[1] > 0 && d[2] > 0 { continue }
            o.cut = Folds.cut(w.body, Int(c & 15))
            defer { o.cut = 0 }
            func whole(_ i: Int) -> UInt32 {
                let key = UInt64(i) << 8 | UInt64(c)
                if let x = id[key] { return x }
                let x = o.add(
                    fall(i, c), bn[i], bb.uv[i], col: kind == .hand ? V3(0, thin(bb, i), 0) : V3(1, 1, 1), mat: bb.mats[0], kind: kind,
                    sub: Int(c & 15), sk: bb.sk[i])
                id[key] = x
                return x
            }
            func between(_ a: Int, _ b: Int, _ da: Float, _ db: Float) -> UInt32 {
                if a > b { return between(b, a, db, da) }
                let key = SIMD3(Int32(a), Int32(b), Int32(c))
                if let x = cuts[key] { return x }
                let u = clampf(da / (da - db), 0.02, 0.98)
                var wt: [UInt32: Float] = [:]
                for (n, f) in [(a, 1 - u), (b, u)] { for (bn, x) in bb.bones(n) { wt[UInt32(bn), default: 0] += x * f } }
                let x = o.add(
                    mix3(fall(a, c), fall(b, c), u), simd_normalize(mix3(bn[a], bn[b], u)), mix2(bb.uv[a], bb.uv[b], u),
                    col: kind == .hand ? V3(0, thin(bb, a), 0) : V3(1, 1, 1), ao: kind == .hand ? 1 : 0.6, mat: bb.mats[0], kind: kind,
                    sub: Int(c & 15), sk: Wardrobe.Fit.pack(wt))
                cuts[key] = x
                return x
            }
            var poly: [UInt32] = []
            for i in 0..<3 {
                let j = (i + 1) % 3
                if d[i] <= 0 { poly.append(whole(q[i])) }
                if (d[i] <= 0) != (d[j] <= 0) { poly.append(between(q[i], q[j], d[i], d[j])) }
            }
            for i in 1..<max(poly.count - 1, 1) { o.o += [poly[0], poly[i], poly[i + 1]] }
        }
        trace?.mark(o.v.count, "rolled edge")
        // hems, cuffs, collars and flaps of the scanned clothes end in a rounded edge and a strip of the inside, not in a line as thin as paper
        if l == 0 {
            var rim: [SIMD2<Int32>: (a: Int, b: Int, c: UInt8, out: V3, n: Int)] = [:]
            for t in 0..<(bb.tri.count / 3) where bb.triRole[t] == 0 && bb.code[t] >> 4 == 0 && bb.code[t] & 15 != 3 && bb.code[t] & 15 != 6
            {
                let q = (0..<3).map { Int(bb.tri[t * 3 + $0]) }
                for e in 0..<3 {
                    let i = q[e], j = q[(e + 1) % 3], x = bb.weld[i], y = bb.weld[j], key = SIMD2(min(x, y), max(x, y))
                    if let r = rim[key] {
                        rim[key] = (r.a, r.b, r.c, r.out, r.n + 1)
                    } else {
                        let m = (bp[i] + bp[j]) / 2, along = simd_normalize(bp[j] - bp[i] + V3(1e-7, 0, 0)), v = m - bp[q[(e + 2) % 3]]
                        rim[key] = (i, j, bb.code[t], v - along * simd_dot(v, along), 1)
                    }
                }
            }
            let edge = rim.values.filter { $0.n == 1 && simd_length($0.out) > 1e-5 }.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
            var way: [Int32: V3] = [:]
            for r in edge {
                let u = simd_normalize(r.out)
                way[bb.weld[r.a], default: .zero] += u
                way[bb.weld[r.b], default: .zero] += u
            }
            var ids: [Int: UInt32] = [:]
            // a cuff does not end in a black hole beside the wrist: its lining goes three centimetres up the sleeve and closes round the arm
            func wrist(_ i: Int) -> (V3, V3)? { fore.first { simd_distance($0.1, bb.p[i]) < 0.085 } }
            for r in edge {
                if [r.a, r.b].contains(where: { hide(.cloth, Int(r.c & 15), bb.p[$0]) > -0.004 }) { continue }
                o.cut = Folds.cut(w.body, Int(r.c & 15))
                func three(_ i: Int) -> UInt32 {
                    if let x = ids[i] { return x }
                    let sum = way[bb.weld[i]]!, u = simd_length(sum) > 0.2 ? simd_normalize(sum) : V3(0, 0, 0), p = fall(i, r.c), n = bn[i],
                        x = o.add(
                            p, simd_normalize(n + u * 0.5), bb.uv[i], ao: 1, mat: bb.mats[0], kind: .cloth, sub: Int(r.c & 15), sk: bb.sk[i]
                        )
                    _ = o.add(
                        p + u * 0.0011 - n * 0.0017, simd_normalize(u - n * 0.2 + V3(0, 1e-5, 0)), bb.uv[i], ao: 0.75, mat: bb.mats[0],
                        kind: .cloth, sub: Int(r.c & 15), sk: bb.sk[i])
                    _ = o.add(
                        p - u * 0.007 - n * 0.0038, -n, bb.uv[i], ao: 0.35, mat: bb.mats[0], kind: .cloth, sub: Int(r.c & 15), sk: bb.sk[i])
                    if let (e, h) = wrist(i) {
                        let d = simd_normalize(h - e), q = p - d * 0.030, m = e + d * simd_dot(q - e, d)
                        _ = o.add(
                            m + (q - m) * 0.70, -n, bb.uv[i], ao: 0.22, mat: bb.mats[0], kind: .cloth, sub: Int(r.c & 15), sk: bb.sk[i])
                    }
                    ids[i] = x
                    return x
                }
                let x = three(r.a), y = three(r.b)
                for k in 0..<UInt32(wrist(r.a) != nil && wrist(r.b) != nil ? 3 : 2) {
                    o.o += [x + k, x + k + 1, y + k, y + k, x + k + 1, y + k + 1]
                }
            }
            o.cut = 0
        }
        trace?.mark(o.v.count, "seam")
        // one cloth that lies on another and was scanned in one piece with it (a jacket on its shirt, a hem on trousers) stands off it now: its edge is turned in and goes down to what is under it
        if l < 2 {
            var side: [SIMD2<Int32>: (a: Int, b: Int, c: UInt8, out: V3)] = [:], ids: [SIMD2<Int32>: UInt32] = [:]
            for t in 0..<(bb.tri.count / 3) where bb.triRole[t] == 0 && bb.code[t] >> 4 == 0 && bb.code[t] & 15 != 3 {
                let q = (0..<3).map { Int(bb.tri[t * 3 + $0]) }
                for e in 0..<3 {
                    let i = q[e], j = q[(e + 1) % 3], key = SIMD2(min(bb.weld[i], bb.weld[j]), max(bb.weld[i], bb.weld[j])), c = bb.code[t],
                        along = simd_normalize(bp[j] - bp[i] + V3(1e-7, 0, 0)), v = (bp[i] + bp[j]) / 2 - bp[q[(e + 2) % 3]],
                        out = v - along * simd_dot(v, along)
                    guard let r = side[key] else {
                        side[key] = (i, j, c, out)
                        continue
                    }
                    if r.c == c
                        || [r.a, r.b].contains(where: {
                            hide(.cloth, Int(c & 15), bb.p[$0]) > -0.004 || hide(.cloth, Int(r.c & 15), bb.p[$0]) > -0.004
                        })
                    {
                        continue
                    }
                    func high(_ i: Int, _ c: UInt8) -> Float { simd_dot(fall(i, c) - bp[i], lift[Int(bb.weld[i])]) }
                    let mine = high(i, c) + high(j, c) > high(r.a, r.c) + high(r.b, r.c), up = mine ? (i, j, c, out) : r,
                        low = mine ? r.c : c
                    if max(simd_distance(fall(up.0, up.2), fall(up.0, low)), simd_distance(fall(up.1, up.2), fall(up.1, low))) < 0.0003 {
                        continue
                    }
                    o.cut = Folds.cut(w.body, Int(up.2 & 15))
                    let u = simd_length(up.3) > 1e-5 ? simd_normalize(up.3) : V3(0, -1, 0)
                    func three(_ i: Int) -> UInt32 {
                        let id = SIMD2(bb.weld[i], Int32(up.2))
                        if let x = ids[id] { return x }
                        let p = fall(i, up.2), n = lift[Int(bb.weld[i])], d = min(simd_distance(p, fall(i, low)) * 0.4, 0.0015)
                        func put(_ p: V3, _ n: V3, _ ao: Float) -> UInt32 {
                            o.add(
                                p, simd_normalize(n + V3(0, 1e-5, 0)), bb.uv[i], ao: ao, mat: bb.mats[0], kind: .cloth, sub: Int(up.2 & 15),
                                sk: bb.sk[i])
                        }
                        let x = put(p, n + u * 0.5, 1)
                        _ = put(p + u * (d * 0.8) - n * d, u - n * 0.2, 0.75)
                        _ = put(fall(i, low), u, 0.40)
                        ids[id] = x
                        return x
                    }
                    let x = three(up.0), y = three(up.1)
                    for k in 0..<UInt32(2) { o.o += [x + k, x + k + 1, y + k, y + k, x + k + 1, y + k + 1] }
                    o.cut = 0
                }
            }
        }
        // where a top ends between the legs the trousers lie a little further in, or they come through it at every step
        if let t = w.outfit.first(where: { $0.over && $0.kind != .coat }), l < 2 {
            let y0 = Wardrobe.hem(t, k.pos[1].y), z0 = k.pos[1].z, legs = Kind.cloth.rawValue << 4 | 2
            for i in o.v.indices where o.v[i].aux >> 24 == legs {
                let q = o.v[i], f: Float = exp(-(q.px * q.px) / 0.0042) * smooth(y0 - 0.12, y0 - 0.06, q.py)
                if f > 0.02 { o.v[i].pz += (q.pz > z0 + 0.02 ? -0.024 : (q.pz < z0 - 0.02 ? 0.010 : 0)) * f }
            }
        }
        // and where the top covers them they lie a little further in all the way round (cloth hangs up to a hand lower than its pattern), or their upper edge comes through a tight hem at the hips
        if let t = w.outfit.first(where: { $0.over && $0.kind != .coat }), l < 2 {
            let y0 = Wardrobe.hem(t, k.pos[1].y), z0 = k.pos[1].z, legs = Kind.cloth.rawValue << 4 | 2
            for i in o.v.indices where o.v[i].aux >> 24 == legs && o.v[i].py > y0 - 0.12 {
                let r = V2(o.v[i].px, o.v[i].pz - z0), m = simd_length(r)
                if m < 0.06 { continue }
                let d =
                    r / m * (0.008 * smooth(y0 - 0.12, y0 - 0.06, o.v[i].py) * (t.open > 0 ? smooth(0.7, 1.1, abs(atan2(r.x, r.y))) : 1))
                o.v[i].px -= d.x
                o.v[i].pz -= d.y
            }
        }
        trace?.mark(o.v.count, "donor")
        // a woman's neckline: every body has its own, the shared head brings only one, so what shows between them comes from the body's own scan
        if w.body != w.head {
            let ob = bb, tone = Cast.faceMean[w.body]! / Cast.faceMean[w.head]! * (Cast.faceMean[w.head]! / Cast.faceMean[w.body]!),
                low = k.pos[k.at("Neck")].y + 0.03
            _ = tone
            var ig: [UInt32: UInt32] = [:]
            let c = Cast.handMean[w.body]! / Cast.faceMean[w.body]! * 0.5
            var up = Array(0..<ob.p.count), size: [Int: Int] = [:]
            func root(_ i: Int) -> Int {
                var a = i
                while up[a] != a {
                    up[a] = up[up[a]]
                    a = up[a]
                }
                return a
            }
            for t in 0..<(ob.tri.count / 3) where ob.triRole[t] == 1 {
                let a = root(Int(ob.tri[t * 3]))
                up[root(Int(ob.tri[t * 3 + 1]))] = a
                up[root(Int(ob.tri[t * 3 + 2]))] = a
            }
            for t in 0..<(ob.tri.count / 3) where ob.triRole[t] == 1 { size[root(Int(ob.tri[t * 3])), default: 0] += 1 }
            let main = size.max { $0.value < $1.value }?.key ?? -1  // the skin itself, not the scanned locks of hair on the shoulders
            for t in 0..<(ob.tri.count / 3)
            where ob.triRole[t] == 1 && ob.code[t] == UInt8(Kind.face.rawValue << 4) && root(Int(ob.tri[t * 3])) == main {
                let q = (0..<3).map { ob.tri[t * 3 + $0] }
                if q.contains(where: { ob.p[Int($0)].y > low }) { continue }
                for i in q {
                    if let x = ig[i] {
                        o.o.append(x)
                    } else {
                        let n = Int(i),
                            x = o.add(
                                Cast.body(ob.p[n], ob.bones(n), k, fl, w) - ob.n[n] * 0.002, ob.n[n], ob.uv[n], col: c, mat: ob.mats[1],
                                kind: .hand, sub: 2, sk: ob.sk[n])
                        ig[i] = x
                        o.o.append(x)
                    }
                }
            }
        }
        trace?.mark(o.v.count, "head")
        // the head
        let ms = names.map { map($0) }, own = map(w.head), any = w.mixed.contains { $0 != 0 },
            clay = Clay(w, own, ms, abs(eh.x), (w.female ? 0.0155 : 0.0181))
        var hb = hb0, hp = hb.p
        if any {
            for i in hp.indices where hb.role[i] == 1 && hb.uv[i].x > 0.28 && hb.uv[i].y < 0.56 {
                let p = hp[i], ek = simd_length(V3(abs(p.x) - eh.x, p.y - eh.y, p.z - eh.z))
                let m = Cast.inFace(hb.uv[i]) * smooth(0.019, 0.034, ek)
                guard m > 0, let a = Cast.sample(own, hb.uv[i]) else { continue }
                var d = V3.zero
                for (j, q) in ms.enumerated() where w.mixed[j] != 0 {
                    if let b = Cast.sample(q, hb.uv[i]) { d += (b - a) * w.mixed[j] }
                }
                hp[i] += d * m
            }
        }
        let join = hb.fitMouth(&hp), original = hp.count - hb.parents.count
        for i in hp.indices where hb.role[i] != 0 {
            hp[i] = clay.shape(hp[i] - V3(0, eh.y, eh.z), hb.role[i] == 1 ? hb.uv[i] : .zero) + mid
        }
        var lids = [Lids(w, k, 1), Lids(w, k, -1)], weights = hb.sk
        if !w.coded {
            for j in lids.indices { lids[j].fit(hb, eh, &hp, &weights) }
        }
        for i in hp.indices where hb.role[i] != 0 {
            let q = hp[i] - mid
            var r = hb.role[i] == 1 ? clay.clear(q, hb.uv[i].y > 0.8) : q
            // The scan's inner lid can be deeper than clear's usual range.
            if hb.role[i] == 1 && Refine.zone(hb.uv[i]) == .lids {
                let side: Float = r.x > 0 ? 1 : -1
                let c = V3(side * clay.eyeX, 0, 0) + clay.eyes[side > 0 ? 0 : 1].at
                let d = simd_distance(c, r), radius = clay.R * w.headSize
                if (i >= original || d > 0.012) && d < radius { r = c + (r - c) * ((radius + 0.0013) / d) }
            }
            hp[i] = r + mid
        }
        if w.streetFace { clay.fair(hb, &hp, V3(0, eh.y, eh.z)) }
        if l == 0 { hb.roundTip(&hp) }
        Cast.setTeeth(hb, join, &hp)
        let weld = Cast.soften(hb, join, &hp, &weights, w, l)
        if w.streetFace { Cast.smile(hb, join, &hp, &weights, k) }
        if w.streetFace && l == 0 { hb.relax(&hp) }
        let lips = hb.sewMouth(join, &hp, w.streetFace)
        var hn = Cast.renormal(hb, hb.p, hp)
        if l == 0 {
            // The hidden socket fan otherwise pulls the edge normals inwards.
            for lid in lids {
                for i in lid.upper + lid.lower {
                    hn[i] = simd_normalize(mix3(hn[i], simd_normalize(hp[i] - lid.centre), 0.62))
                }
            }
        }
        if [.bald, .buzz, .sides].contains(w.style) && !w.coded { (hb, hp, hn) = Cast.crown(w, base(w.head, l), hb, hp, hn, mid, l) }
        var ih: [UInt64: UInt32] = [:]
        let locks = w.style == .scan
        if w.coded { Sculpt.head(w, l, &o, k) }
        for t in 0..<(hb.tri.count / 3) where hb.triRole[t] != 0 {
            let c = hb.code[t], kind = Kind(rawValue: UInt32(c >> 4))!
            if w.coded && kind != .eye { continue }
            if kind == .lash && c & 15 == 0 { continue }
            if kind == .eye && l > 0 && !w.coded { continue }
            if (kind == .face && c & 15 == 1 || kind == .lash && c & 15 == 1) && !locks { continue }
            let q = (0..<3).map { j in
                let i = Int(hb.tri[t * 3 + j])
                return weld[i] ?? i
            }
            if !weld.isEmpty && (q[0] == q[1] || q[1] == q[2] || q[2] == q[0]) { continue }
            for i in q {
                let key = UInt64(i) << 8 | UInt64(c)
                var x = ih[key] ?? .max
                if x == .max {
                    let u = hb.uv[i], p = hb.p[i]
                    var col = V3(kind == .mouth ? 1 : 0, 0.05, kind == .mouth && l == 0 ? 1 : 0),
                        sk = i < weights.count ? weights[i] : hb.sk[i]
                    var normal = hn[i]
                    if kind == .eye {
                        let lid = lids[c & 1 == 1 ? 0 : 1]
                        col = lid.shade(hp[i], hp, weights)
                        sk.0 = sk.0 & 0xffff | UInt32(lid.top) << 16 | UInt32(lid.head) << 24
                    }
                    if kind == .mouth && sk.1 >> 16 == 0 { sk.0 = sk.0 & 0xffff | UInt32(k.at("Head")) << 16 | UInt32(k.at("MJaw")) << 24 }
                    if kind == .face {
                        let
                            ear =
                                1
                                - smooth(
                                    0.75, 1.15,
                                    min(
                                        simd_length((u - V2(0.235, 0.358)) / V2(0.034, 0.075)),
                                        simd_length((u - V2(0.765, 0.358)) / V2(0.034, 0.075)))), _ = 0
                        col = V3(0, max(ear * 0.24, 0.25 * Cast.g(p, V3(0, eh.y - 0.034, eh.z + 0.036), V3(0.022, 0.010, 0.022))), 0)
                        if l == 0 && abs(u.y - 0.27) < 0.02 {
                            let lid = lids[hp[i].x > 0 ? 0 : 1]
                            let paint = lid.fold(u, hp[i], sk, &normal)
                            col.x = paint.x
                            col.z = paint.y
                        }
                    }
                    x = o.add(
                        hp[i], normal, u, col: col, mat: hb.mats[Int(hb.role[i])], kind: kind, sub: kind == .eye ? Int(c & 15) : 0, sk: sk)
                    ih[key] = x
                }
                if kind == .lash { o.c.append(x) } else { o.o.append(x) }
            }
        }
        if l == 0 && !w.coded {
            for lid in lids {
                lid.margins(w, &o, hp, weights)
                for level in 1...2 {
                    let bone = k.at(lid.side > 0 ? "LEye" : "REye")
                    lid.backing(&eyes[level], hp, weights, bone, hb.mats[1], level)
                }
            }
            Brows.grow(w, &o, hb, hp, hn, weights)
            palate(
                w.streetFace, &o, k, hp, hb, lips,
                hp[
                    hp.indices.filter { hb.role[$0] == 1 && hb.uv[$0].y < 0.5 }.min {
                        simd_distance_squared(hb.uv[$0], V2(0.5, 0.4075)) < simd_distance_squared(hb.uv[$1], V2(0.5, 0.4075))
                    }!])
        }
        if l > 0 {
            if l == 2 && !w.coded {
                for lid in lids { lid.socket(&o) }
            }
            let start = UInt32(o.v.count)
            o.v += eyes[l].v
            o.sk += eyes[l].sk
            o.o += eyes[l].o.map { $0 + start }
        }
        Cast.meet(&o, k.pos[k.at("Neck")], w.outfit.contains { $0.over })
        if w.body == "f08" && !worn { Cast.mend(&o, k.pos[k.at("Neck")]) }
        trace?.mark(o.v.count, "Cast.under")
        if l < 2 { Cast.under(&o, k.pos[k.at("Neck")], w.outfit.contains { $0.over }) }
        return o
    }
    /// the way out for scanned cloth, kept where other things have their colour: the shader pushes folds along it, the same way for all corners at one place
    private static func ways(_ o: inout Soup) {
        var ix: [SIMD3<Int32>: Int] = [:], sum: [V3] = [], at: [(Int, Int)] = []
        for i in o.v.indices where o.v[i].aux >> 28 == Kind.cloth.rawValue {
            let q = o.v[i], key = SIMD3<Int32>(Int32((q.px * 2e4).rounded()), Int32((q.py * 2e4).rounded()), Int32((q.pz * 2e4).rounded())),
                k = ix[key] ?? sum.count
            if k == sum.count {
                ix[key] = k
                sum.append(.zero)
            }
            sum[k] += Geo.normal(q.n)
            at.append((i, k))
        }
        for (i, k) in at {
            let n = simd_length(sum[k]) > 0.1 ? simd_normalize(sum[k]) : Geo.normal(o.v[i].n)
            func u(_ f: Float) -> UInt32 { UInt32((f * 0.5 + 0.5) * 255 + 0.5) }
            o.v[i].c = u(n.x) | u(n.y) << 8 | u(n.z) << 16 | 255 << 24
        }
    }
    /// in front (`round`: behind too, under a coat or a jumper, where the shirt is cut away; else it lies close and the skin would come through) the skin of neck and chest goes on for two centimetres under the edge of a shirt or a coat, or one looks through the gap between them into an empty body. Not where an edge points upwards: that is the stump of the body inside the neck of the head
    private static func under(_ o: inout Soup, _ neck: V3, _ round: Bool) {
        let high = neck.y + (round ? 0.10 : 0.045)
        func at(_ i: UInt32) -> V3 {
            let v = o.v[Int(i)]
            return V3(v.px, v.py, v.pz)
        }
        func skin(_ i: UInt32) -> Bool {
            let a = o.v[Int(i)].aux >> 24
            return a == Kind.face.rawValue << 4 || a == Kind.hand.rawValue << 4 | 2
        }
        func key(_ p: V3) -> SIMD3<Int32> {
            SIMD3(Int32((p.x * 2e4).rounded()), Int32((p.y * 2e4).rounded()), Int32((p.z * 2e4).rounded()))
        }
        var id: [SIMD3<Int32>: Int32] = [:], rim: [SIMD2<Int32>: (a: UInt32, b: UInt32, out: V3, n: Int)] = [:]
        for t in stride(from: 0, to: o.o.count, by: 3) {
            let q = [o.o[t], o.o[t + 1], o.o[t + 2]], p = q.map(at)
            if !skin(q[0]) || min(p[0].y, p[1].y, p[2].y) > high || abs(p[0].x) > 0.21 { continue }
            let w = p.map { x -> Int32 in
                let c = key(x)
                if let i = id[c] { return i }
                let i = Int32(id.count)
                id[c] = i
                return i
            }
            for e in 0..<3 {
                let j = (e + 1) % 3
                if w[e] == w[j] { continue }
                let c = SIMD2(min(w[e], w[j]), max(w[e], w[j]))
                if let r = rim[c] {
                    rim[c] = (r.a, r.b, r.out, r.n + 1)
                } else {
                    let along = simd_normalize(p[j] - p[e]), v = (p[e] + p[j]) / 2 - p[(e + 2) % 3]
                    rim[c] = (q[e], q[j], v - along * simd_dot(v, along), 1)
                }
            }
        }
        let edge = rim.values.filter {
            $0.n == 1 && simd_length($0.out) > 1e-5 && $0.out.y < 0.30 * simd_length($0.out)
                && max(at($0.a).y, at($0.b).y) < (max(at($0.a).z, at($0.b).z) < neck.z - 0.02 ? high : neck.y + 0.045)
                && (round || min(at($0.a).z, at($0.b).z) > neck.z - 0.005)
        }.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        var way: [SIMD3<Int32>: V3] = [:]
        for r in edge {
            let u = simd_normalize(r.out)
            way[key(at(r.a)), default: .zero] += u
            way[key(at(r.b)), default: .zero] += u
        }
        // the cloth around the opening: looked at from the strip straight into the body there must be none, or the point goes 3 mm below it
        var cloth: [(a: V3, u: V3, v: V3, m: V3)] = []
        if !edge.isEmpty {
            for t in stride(from: 0, to: o.o.count, by: 3) where !skin(o.o[t]) {
                let a = at(o.o[t])
                if a.y > neck.y + 0.07 || a.y < neck.y - 0.25 || a.z < neck.z - (round ? 0.20 : 0.05) || abs(a.x) > 0.24 { continue }
                let b = at(o.o[t + 1]), c = at(o.o[t + 2])
                cloth.append((a, b - a, c - a, (a + b + c) / 3))
            }
        }
        func below(_ q: V3, _ n: V3) -> V3 {
            let from = q + n * 0.001, d = -n
            var deep: Float = -1
            for c in cloth where simd_length_squared(c.m - q) < 0.04 * 0.04 {
                let h = simd_cross(d, c.v), e = simd_dot(c.u, h)
                if abs(e) < 1e-10 { continue }
                let s = from - c.a, u = simd_dot(s, h) / e
                if u < -0.05 || u > 1.05 { continue }
                let k = simd_cross(s, c.u), v = simd_dot(d, k) / e
                if v < -0.05 || u + v > 1.05 { continue }
                let l = simd_dot(c.v, k) / e
                if l > 0 && l < 0.018 { deep = max(deep, l) }
            }
            return deep > 0 ? from - n * (deep + 0.003) : q
        }
        var made: [UInt32: UInt32] = [:]
        func strip(_ i: UInt32) -> UInt32 {
            if let x = made[i] { return x }
            let p = at(i), n = Geo.normal(o.v[Int(i)].n), s = way[key(p)]!, u = simd_length(s) > 0.2 ? simd_normalize(s) : V3(0, 0, 0),
                x = UInt32(o.v.count), sk = Array(o.sk[(Int(i) * 8)..<(Int(i) * 8 + 8)])
            let long: Float = p.z < neck.z - 0.005 ? 0.050 : 0.024
            for (a, b) in [(Float(0), Float(0)), (0.008, long > 0.03 ? 0.0004 : 0.0040), (long, long > 0.03 ? 0.0040 : 0.0125)] {
                var v = o.v[Int(i)]
                var q = p + u * a - n * b
                let r0 = simd_length(V2(p.x, p.z - neck.z)), r1 = simd_length(V2(q.x, q.z - neck.z)),
                    most = r0 + 0.030 * smooth(0.02, 0.07, p.z - neck.z)
                if r1 > most {
                    q.x *= most / r1
                    q.z = neck.z + (q.z - neck.z) * most / r1
                }
                if a > 0 { q = below(q, n) }
                v.px = q.x
                v.py = q.y
                v.pz = q.z
                o.v.append(v)
                o.sk += sk
            }
            made[i] = x
            return x
        }
        for r in edge {
            let x = strip(r.a), y = strip(r.b)
            for k in 0..<UInt32(2) { o.o += [x + k, x + k + 1, y + k, y + k, x + k + 1, y + k + 1] }
        }
    }
    /// a bare crown stands out against the sky: the thickness of the scanned hair comes off it, with the step that it left on the forehead, and its few large triangles are cut finer along a round outline
    private static func crown(_ w: Persona, _ coarse: Base, _ b0: Base, _ p0: [V3], _ n0: [V3], _ mid: V3, _ l: Int) -> (Base, [V3], [V3]) {
        let b = b0.copyMesh(), key = Hair.line(w), face = UInt8(Kind.face.rawValue << 4),
            c = V3(0, mid.y + 0.022, mid.z - (w.female ? 0.075 : 0.078)),
            R = (w.female ? V3(0.077, 0.099, 0.102) : V3(0.080, 0.110, 0.105)) * w.headSize
        var hp = p0, hn = n0
        // how much of a place belongs to the crown, and how far it lies from an egg of the size of the skull
        var W = Array(repeating: Float(0), count: coarse.welds), at = Array(repeating: V3(0, 0, 0), count: coarse.welds), nm = at,
            next = Array(repeating: Set<Int32>(), count: coarse.welds)
        for i in coarse.p.indices where b.role[i] == 1 { nm[Int(b.weld[i])] += hn[i] }
        for t in 0..<(coarse.tri.count / 3) where coarse.code[t] == face {
            let q = (0..<3).map { Int(coarse.tri[t * 3 + $0]) }
            for j in 0..<3 {
                let i = q[j], v = Int(b.weld[i]), u = b.uv[i], a = abs(u.x - 0.5)
                at[v] = hp[i]
                next[v].insert(b.weld[q[(j + 1) % 3]])
                next[v].insert(b.weld[q[(j + 2) % 3]])
                // Keep the scalp relaxation above the cheek, even at a low hairline.
                let scalp = w.streetFace ? max(smooth(0.198, 0.250, a), smooth(0.295, 0.240, u.y)) : 1
                W[v] = max(
                    W[v],
                    scalp * smooth(-0.034, 0.002, HeadMaps.depth(key, u))
                        * smooth(1.0, 1.5, simd_length(V2(a - 0.262, u.y - 0.360) / V2(0.046, 0.066)))
                        * smooth(-0.060, -0.030, hp[i].y - mid.y))
            }
        }
        var k = at.map { max(simd_length(($0 - c) / R), 0.1) }
        let was = k, ring = next.map { $0.sorted() }
        func relax(_ n: Int) {
            for _ in 0..<n {
                var g = k
                for v in 0..<coarse.welds where W[v] > 0 && !next[v].isEmpty {
                    var s: Float = 0
                    for o in ring[v] { s += k[Int(o)] }
                    g[v] = mix(k[v], s / Float(next[v].count), W[v] * 0.8)
                }
                k = g
            }
        }
        relax(12)
        let near = k
        relax(260)
        // widest above the ears, not a point on top
        for v in 0..<coarse.welds where W[v] > 0 {
            at[v] = c + (at[v] - c) * (mix(near[v], k[v], 0.62) / was[v])
            let up = smooth(0.005, 0.075, at[v].y - mid.y) * min(W[v] * 1.5, 1)
            at[v].x *= 1 + 0.075 * up
            let high = at[v].y - mid.y - 0.075
            if high > 0 { at[v].y -= high * 0.13 }
        }
        var geo = Array(repeating: V3(0, 0, 0), count: coarse.welds)
        for t in 0..<(coarse.tri.count / 3) where coarse.code[t] == face {
            let q = (0..<3).map { Int(b.weld[Int(coarse.tri[t * 3 + $0])]) }, x = simd_cross(at[q[1]] - at[q[0]], at[q[2]] - at[q[0]])
            for v in q { geo[v] += x }
        }
        for v in 0..<coarse.welds {
            let l0 = simd_length(nm[v]), l1 = simd_length(geo[v])
            nm[v] = l0 > 1e-9 ? nm[v] / l0 : V3(0, 1, 0)
            if W[v] > 0 && l1 > 1e-12 { nm[v] = simd_normalize(mix3(nm[v], geo[v] / l1, min(W[v] * 1.6, 1))) }
        }
        for i in coarse.p.indices where b.role[i] == 1 && W[Int(b.weld[i])] > 0 {
            hp[i] = at[Int(b.weld[i])]
            hn[i] = nm[Int(b.weld[i])]
        }
        // Relax the original rings, then carry the change out to their new points.
        for (j, edge) in b0.parents.enumerated() {
            let i = coarse.p.count + j, v = Int(b.weld[i]), a = edge.x, d = edge.y
            if v == W.count {
                let weight = (W[Int(b.weld[a])] + W[Int(b.weld[d])]) * 0.5
                W.append(weight)
                at.append(p0[i] + ((hp[a] - p0[a]) + (hp[d] - p0[d])) * 0.5)
                nm.append(weight > 0 ? simd_normalize(hn[a] + hn[d]) : hn[i])
            }
            if W[v] > 0 {
                hp[i] = at[v]
                hn[i] = nm[v]
            }
        }
        // cut every edge that is longer than a few millimetres; both triangles at an edge come to the same answer, so no crack opens
        let hat = Wardrobe.hatY(w) < 1
        let close: Float = !hat && w.style != .sides ? 0.0065 : (hat ? 0.010 : 0.008)
        let longest: Float = [close, 0.016, 0.045][l]
        for _ in 0..<(l == 0 ? 3 : 1) {
            var made: [SIMD2<UInt32>: UInt32] = [:], welded: [SIMD2<Int32>: Int32] = [:]
            func cut(_ i: UInt32, _ j: UInt32) -> UInt32? {
                let a = b.weld[Int(i)], d = b.weld[Int(j)]
                if W[Int(a)] <= 0 && W[Int(d)] <= 0 || simd_distance(at[Int(a)], at[Int(d)]) < longest { return nil }
                // A new chord across the socket would undo the lid clearance.
                if Refine.zone(b.uv[Int(i)]) == .lids || Refine.zone(b.uv[Int(j)]) == .lids { return nil }
                if hat && Wardrobe.under(w, at[Int(a)] - c) > 0 && Wardrobe.under(w, at[Int(d)] - c) > 0 { return nil }
                let key = SIMD2(min(i, j), max(i, j))
                if let m = made[key] { return m }
                let wk = SIMD2(min(a, d), max(a, d))
                var wv = welded[wk] ?? -1
                if wv < 0 {
                    wv = Int32(W.count)
                    welded[wk] = wv
                    let x = at[Int(wk.x)], y = at[Int(wk.y)], nx = nm[Int(wk.x)], ny = nm[Int(wk.y)]
                    at.append(Refine.curved(x, y, nx, ny))
                    nm.append(simd_normalize(nx + ny))
                    W.append(max((W[Int(wk.x)] + W[Int(wk.y)]) * 0.5, 0))
                }
                let v = UInt32(hp.count)
                hp.append(at[Int(wv)])
                hn.append(nm[Int(wv)])
                b.p.append((b.p[Int(i)] + b.p[Int(j)]) * 0.5)
                b.n.append(nm[Int(wv)])
                b.uv.append((b.uv[Int(i)] + b.uv[Int(j)]) * 0.5)
                b.sk.append(b.blend(Int(i), Int(j)))
                b.role.append(1)
                b.weld.append(wv)
                made[key] = v
                return v
            }
            b.split(lining: false, cut: cut)
        }
        b.welds = W.count
        return (b, hp, hn)
    }
    func params(_ w: Persona) -> GPerson {
        var g = GPerson()
        let k = skel(w.body), e = k.pos[k.at("LEye")], t = s.table!.table
        func tx(_ n: String) -> (UInt32, UInt32) {
            let m = t[base(n, 0).mats[1]]
            return (m.alb, m.nrm)
        }
        func inv(_ v: V3) -> V3 { V3(1, 1, 1) / v }
        g.skin = V4(w.skin, w.contrast)
        g.hair = V4(w.hair, w.grey)
        let eyes = [Float(1), -1].map { w.eye($0) }
        g.iris = V4(w.iris, eyes[0].wide)
        g.eyeL = V4(e + eyes[0].at, (w.female ? 0.0155 : 0.0181) * w.headSize)
        g.eyeR = V4(V3(-e.x, e.y, e.z) + eyes[1].at, g.eyeL.w)
        g.headA = V4(inv(Cast.faceMean[w.head]!), min(w.beard, 1))
        g.headB = V4(inv(Cast.faceMean[w.face]!), w.face == w.head ? 0 : w.share)
        g.body = V4(
            inv(Cast.handMean[w.body]!),
            w.style == .bald ? 0 : (w.style == .scan ? 4 : (w.style == .sides ? 3 : (w.style == .buzz ? 5 : (w.female ? 1 : 2)))))
        g.face = V4(w.stubble, w.age, w.flush, Float(w.pattern + (w.plain && w.body == "f08" ? 16 : 0)))
        g.lip = w.lip
        let b = tx(w.face), c = tx("m14")
        g.tex = SIMD4(b.0, b.1, c.0, c.1)
        g.maps = SIMD4(
            HeadMaps.skin[w.head] ?? 0, HeadMaps.skin[w.face] ?? 0, HeadMaps.line[Hair.line(w)] ?? 0,
            Complexion.packed((HeadMaps.turned[w.head] ?? 0) | (HeadMaps.turned[w.face] ?? 0) << 2))
        if w.streetFace { g.maps.w |= 16 }
        g.tune = V4(Hair.recede(w), Float(Hair.seed(w.name) >> 7 & 255), Float(Folds.first), Float(Complexion.lines))
        g.more = V4(Hair.ends(w), Wardrobe.shades(w, k), w.female ? 0 : 1, Wardrobe.bare(w, k))
        let cl = worn(w)
        g.wear = (cl[0], cl[1], cl[2], cl[3], cl[4], cl[5], cl[6], cl[7])
        return g
    }
    /// the colour of everything somebody wears, as the shader gets it
    private func worn(_ w: Persona) -> [V4] {
        let br = Cast.bright[w.body]!, wn = Cast.worn[w.body]!
        func cl(_ i: Int) -> V4 {
            let d: V3 =
                w.dye[i]
                ?? [
                    w.dye[0] ?? V3(0.3, 0.3, 0.3), w.dye[0] ?? V3(0.3, 0.3, 0.3), wn.legs, wn.shoes, V3(0.55, 0.55, 0.54),
                    w.dye[0] ?? V3(0.3, 0.3, 0.3), V3(0.05, 0.035, 0.025), V3(0.6, 0.6, 0.6)
                ][i]
            return V4(Wear.quiet(d), i < 7 ? 1 / br[i] : 1)
        }
        return (0..<8).map(cl)
    }
    // Close the V on each shoulder of the open blouse. Leave the neck skin for matchNeck.
    private static func blouse(_ w: Persona, _ s: inout Soup) {
        guard w.body == "f14", w.body != w.head, w.dye[0] != nil, !w.outfit.contains(where: { $0.over || $0.kind == .scarf }) else {
            return
        }
        var rim = Set<UInt32>()
        for t in stride(from: 0, to: s.o.count, by: 3) {
            let a = s.v[Int(s.o[t])]
            guard a.aux >> 24 == Kind.hand.rawValue << 4 | 2 else { continue }
            let b = s.v[Int(s.o[t + 1])], c = s.v[Int(s.o[t + 2])]
            guard abs(a.u + b.u + c.u - 1.5) > 0.45, a.v + b.v + c.v < 2.07 else { continue }
            rim.formUnion(s.o[t...t + 2])
        }
        let stitches = rim.sorted()
        for side: Float in [-1, 1] {
            let edge = [V2(0.078, 0.263), V2(0.098, 0.269), V2(0.119, 0.265)].compactMap { q in
                stitches.first { i in
                    let v = s.v[Int(i)]
                    return simd_distance(V2(0.5 - side * (v.u - 0.5), v.v) * 0.45, q) < 0.003
                }
            }
            if edge.count == 3 {
                s.o += edge
                s.o += edge.reversed()
            }
        }
    }
    // After fitting, use one continuous part of the head photograph across the join.
    // The shortest men's neck chart ends just below the collarbone.
    private static func matchNeck(_ w: Persona, _ centre: V3, _ s: inout Cast.Soup) {
        let face = Cast.Kind.face.rawValue << 4, body = Cast.Kind.hand.rawValue << 4 | 2
        guard let head = s.v.first(where: { $0.aux >> 24 == face }) else { return }
        let span: Float = w.female ? 0.145 : 0.065
        let drop: Float = w.female ? 0.115 : 0.048
        for i in s.v.indices {
            let v = s.v[i], kind = v.aux >> 24
            let h = centre.y + 0.025 - v.py
            guard kind == body || (kind == face && h > 0 && v.v > 0.5) else { continue }
            let t: Float = kind == body ? 1 : smooth(0, 0.020, h)
            s.v[i].aux = (face << 24) | (v.aux & 0xff0000) | (head.aux & 255)
            s.v[i].c = 0xff000000
            s.v[i].u = mix(v.u, 0.5 + span * tanh(1.9 * v.px / span), t)
            s.v[i].v = mix(v.v, 0.59 + drop * tanh(2 * h / drop), t)
        }
    }

    func finish(_ w: Persona, tracing: Bool = false) -> Closet.Item {
        let k = skel(w.body), b = base(w.body, 0), fl = Cast.flesh(k, w),
            p = b.p.indices.map { b.role[$0] == 0 ? Cast.body(b.p[$0], b.bones($0), k, fl, w) : b.p[$0] }, f = Wardrobe.Fit(p, b, k),
            d = Wardrobe.Dressed(w, k, f, p, b), low = edge(w.body)
        heads.wait()  // fitting needs only the scans; the crown and hair need the finished hairlines
        var eyes = Array(repeating: Soup(), count: 3)
        var s = (0..<3).map { l in
            var s = soup(w, l, l == 0 ? p : nil, fl, low, &eyes, trace: tracing ? Opening.Trace() : nil)
            Wardrobe.dress(w, l, &s, k, f, d)
            Cast.blouse(w, &s)
            Cast.ways(&s)
            return s
        }
        let hair = tracing ? nil : Hair.make(w, s[0], k, self)  // hair last: it lies on hat, collar and scarf
        let neck = k.pos[k.at("Neck")]
        for l in s.indices {
            Wardrobe.Lining(w, l, neck, s[l].v, s[l].o).sew(w, k, &s[l])
            Cast.matchNeck(w, neck, &s[l])
        }
        Complexion.shade(
            &s, hair, w.style, V3(0, k.pos[k.at("LEye")].y, k.pos[k.at("LEye")].z),
            [k.at("L Finger2"), k.at("R Finger2")].map { k.pos[$0] })
        var o = Outline(w, d, f, low: low)
        o.crown = Headroom.crown(s[0], hair, k.pos[k.at("Head")].y)
        return Closet.Item(lods: s, hair: hair, out: o, flaps: d.flaps)
    }
    // MARK: making everybody
    /// all who can appear in the game
    static let company: [Persona] = {
        let l = Sketch.persons("all") + (Life.active ? Crowd.waiters + Crowd.keepers : (Town.wanted ? Crowd.waiters : [])) + Crowd.bus
        return l + l.filter { $0.name == "zelie" }.map { Body.helmeted($0) }
    }()
    let heads = DispatchGroup()
    private var sewn: [String: Closet.Item] = [:]
    private let early = DispatchGroup()
    private var sewing = 0.0
    private(set) var fullSew: Double?
    /// Long jobs first: even a shoulder bag needs a whole jumper sewn under it. Drawing numbers still follow the order in prepare.
    static func sewingOrder(_ ws: [Persona]) -> [Persona] {
        func work(_ w: Persona) -> Int {
            let top = w.outfit.contains { $0.over || [.pack, .tote, .cross].contains($0.kind) }
            return (top ? 4 : 0) + (w.outfit.contains { $0.kind == .skirt || $0.kind == .coat } ? 2 : 0)
                + ([.curly, .wavy, .curlyShort].contains(w.style) ? 1 : 0)
        }
        return ws.sorted { work($0) > work($1) }
    }
    private func sew(_ ws: [Persona], count: Bool = false) {
        if ws.isEmpty { return }
        let t0 = Date()
        DispatchQueue.concurrentPerform(iterations: Cast.all.count) {
            _ = dense(Cast.all[$0])
            _ = map(Cast.all[$0])
        }
        // Give the queue back between people so that vehicles and shops get turns too.
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        q.maxConcurrentOperationCount = ProcessInfo.processInfo.activeProcessorCount
        for w in Cast.sewingOrder(ws) {
            q.addOperation { [self] in
                let r = finish(w)
                lock.lock()
                sewn[w.name] = r
                lock.unlock()
                if count { Startup.progress(.personDone) }
            }
        }
        q.waitUntilAllOperationsAreFinished()
        sewing = Date().timeIntervalSince(t0)
        if ws.count >= Cast.company.count { fullSew = sewing }
    }
    /// begins with that while the city is still being built
    func start(_ ws: [Persona]) {
        DispatchQueue.global(qos: .userInitiated).async(group: early) { [self] in
            let l = ws.filter { !Closet.shared.has($0) }
            if l.isEmpty {
                DispatchQueue.concurrentPerform(iterations: Cast.all.count) { _ = base(Cast.all[$0], 0) }
            } else {
                DispatchQueue.global(qos: .userInitiated).async { _ = Folds.all }
                Startup.progress(.people(l.count))
                sew(l, count: true)
            }
        }
    }
    /// everybody ready to be drawn: read from the closet, or sewn now and put into it for next time
    func prepare(_ ws: [Persona]) {
        var seen = Set<String>()
        let want = ws.filter { made[$0.name] == nil && seen.insert($0.name).inserted }
        if want.isEmpty { return }
        let t0 = Date()
        early.wait()
        sew(want.filter { sewn[$0.name] == nil && !Closet.shared.has($0) })
        var damaged = false, fresh = 0, tris = 0, bytes = 0, hairs = 0, strips = 0
        for w in want {
            var q = sewn.removeValue(forKey: w.name)
            if q != nil { fresh += 1 } else { q = Closet.shared.get(w) }
            if q == nil {
                damaged = true
                sew([w])
                q = sewn.removeValue(forKey: w.name)
                fresh += 1
            }
            let x = q!, n = made.count + 1, g = x.lods.map { Geo($0.v, $0.o, $0.c, [], skin: $0.sk) }
            made[w.name] = (g, x.hair, n, x.out, x.flaps)
            hairs += x.hair?.bytes ?? 0
            strips += x.hair?.tris(1) ?? 0
            if s.table != nil { GPerson.store(params(w), n) }
            tris += g[0].tris
            bytes += g.reduce(0) { $0 + $1.vn * 40 + $1.tris * 12 }
        }
        _ = Held.phone.geo
        if want.count > 3 {
            Startup.log(
                String(
                    format:
                        "%d people in %.2f s (%d sewn, %.2f s, the others read), %.1f MB and %.1f MB of hair, %d triangles each close up and %d more for the hair",
                    want.count, Date().timeIntervalSince(t0), fresh, fresh > 0 ? sewing : 0, Float(bytes) / 1e6, Float(hairs) / 1e6,
                    tris / want.count, strips / want.count))
        }
        // the unpacked scans are only the pattern; whoever is sewn later unpacks them again
        if want.count > 3 {
            lock.lock()
            bases = [:]
            maps = [:]
            refined = [:]
            lock.unlock()
        }
        if damaged || fresh > 3 {
            let all = finished(Array(Dictionary(ws.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }).values))
            if damaged || all.count >= Closet.shared.count {
                if Closet.waits { Closet.write(all) } else { DispatchQueue.global(qos: .utility).async { Closet.write(all) } }
            }
        }
    }
    func finished(_ ws: [Persona]) -> [Closet.Finished] {
        ws.compactMap { w in made[w.name].map { (Closet.key(w), $0.geo, $0.hair, $0.out, $0.flaps) } }
    }
    /// who carries this number; for tests
    func person(_ id: UInt32) -> Persona? { Sketch.persons("all").first { made[$0.name]?.id == Int(id) } }
    /// where the outside of this person is
    func outline(_ w: Persona) -> Outline { made[w.name]?.out ?? Outline() }
    /// the cloth of this person that keeps moving
    func flaps(_ w: Persona) -> [Flap] { made[w.name]?.flaps ?? [] }
    /// the hair of a person who has been built, for the tests
    var shapes: [[Geo]] { made.values.map(\.geo) }
    func hair(_ w: Persona) -> HairGeo? {
        prepare([w])
        return made[w.name]?.hair
    }
    private var tinted: [String: [V4]] = [:]
    /// the light that falls from people onto each other, and the pictures of them in glass and lacquer, come from the scanned bodies cut into limbs. Those still wear what the models wore: here is the colour of what this person really has on, for each limb. Without it a beige coat got red stains from a jersey that nobody wears
    func tints(_ w: Persona, _ parts: [Int]) -> [V4] {
        if let t = tinted[w.name] { return t }
        let b = base(w.body, 2), k = skel(w.body), c = worn(w)
        var n = Array(repeating: [Int](repeating: 0, count: 9), count: k.name.count)
        for t in 0..<(b.tri.count / 3) where b.triRole[t] == 0 {
            let i = Int(b.tri[t * 3]), j = b.bones(i).max { $0.1 < $1.1 }!.0
            n[j][b.code[t] >> 4 == UInt8(Kind.cloth.rawValue) ? Int(b.code[t] & 7) : 8] += 1
        }
        let r = parts.map { j -> V4 in
            let s = k.name[j], low = s.contains("Thigh") || s.contains("Pelvis"),
                high = s.contains("Spine") || s.contains("Clavicle") || s.contains("UpperArm") || s.contains("Forearm")
            if let o = w.outfit.first(where: { high && $0.over || low && ($0.kind == .coat || $0.kind == .skirt) }) { return V4(o.col, 1) }
            let m = n[j].indices.max { n[j][$0] < n[j][$1] }!
            return m == 8 || n[j][m] == 0 ? V4(0, 0, 0, 0) : V4(c[m].x, c[m].y, c[m].z, 1)
        }
        tinted[w.name] = r
        return r
    }
    /// a new copy of a person: shared body, own skeleton
    func node(_ w: Persona) -> Node? {
        prepare([w])
        guard let m = made[w.name], let i = s.info(w.body) else { return nil }
        let x = Node(geometry: m.geo[0])
        x.lods = [(9, m.geo[1]), (26, m.geo[2])]
        x.rig = Rig(i.bones)
        x.hair = m.hair
        x.rtParts = s.limb(w.body)
        x.rtTint = tints(w, x.rtParts.map(\.0))
        x.who = UInt32(m.id)
        return x
    }
}

extension Cast {
    // Use the fitting scan before outer layers hide the limbs.
    func fallShape(_ w: Persona, _ add: (V3, UInt32, UInt32) -> Void) {
        let k = skel(w.body), b = base(w.body, 0), fl = Cast.flesh(k, w)
        var seen = Set<Int32>()
        for t in b.code.indices where b.triRole[t] == 0 && ![4, 5, 6].contains(b.code[t]) {
            for j in 0..<3 {
                let i = Int(b.tri[t * 3 + j])
                if seen.insert(b.weld[i]).inserted {
                    add(Cast.body(b.p[i], b.bones(i), k, fl, w), b.sk[i].0, b.sk[i].1)
                }
            }
        }
    }
}

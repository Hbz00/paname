import Foundation
import simd

/// One foot on the ground, in seconds. A toe can leave in the next lap.
struct Footfall: Codable { var heel: Float, toe: Float }

/// The clock of one take. Left and right run in order of touchdown, including partial contacts on transitions.
struct StrideInfo: Codable {
    enum Side: String, Codable { case left, right }
    enum Hand: String, Codable { case free, pocket, phone, stick, held }
    var name: String, style: String, kind: String, speed: Float, duration: Float
    var left: [Footfall], right: [Footfall], hands: [Hand], mirror: Bool
    var source: String, first: Int, last: Int

    /// Positive turns go left. First foot to lift on a start, last to land on a stop.
    var turnDegrees: Float?, foot: Side?

    /// Seconds in the clip from an unwrapped stride count. Mirroring starts on the old right heel.
    func time(_ phase: Float, mirrored: Bool = false) -> Float {
        guard phase.isFinite, duration > 0 else { return 0 }
        let n = left.count
        guard n > 0, n == right.count, left[0].heel == 0 else { return min(max(phase, 0), 1) * duration }
        let p = phase.truncatingRemainder(dividingBy: Float(n)) + (mirrored ? 0.5 : 0)
        let x = (p < 0 ? p + Float(n) : p) * 2, i = Int(x) % (2 * n)
        let a = i % 2 == 0 ? left[i / 2].heel : right[i / 2].heel
        let b = i % 2 == 0 ? right[i / 2].heel : (i / 2 + 1 == n ? duration : left[i / 2 + 1].heel)
        return a + (b - a) * (x - floor(x))
    }
}

/// Axes of the target bones in the recording's T pose. The two sides use different local axes.
struct StrideAxes: Codable {
    var parent: [Int], other: [Int], rest: [SIMD4<Float>]
    func reflected(_ rot: [simd_quatf]) -> [simd_quatf] {
        let n = parent.count, q = rest.map { simd_quatf(vector: $0) }, one = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        func base(_ i: Int) -> simd_quatf { parent[i] < 0 ? one : q[parent[i]] }
        return rot.indices.map { k in
            let i = k % n, j = other[i], d = base(j) * rot[k - i + j] * q[j].inverse
            let v = d.vector * SIMD4<Float>(1, -1, -1, 1)
            return simd_normalize(base(i).inverse * simd_quatf(vector: v) * q[i])
        }
    }
}

struct StrideHeader: Codable { var strides: [StrideInfo], axes: [String: StrideAxes] }

/// Optional 100STYLE library. Unprefixed names fit f08, m_ names fit m08.
final class Strides {
    let info: [String: StrideInfo]
    private let data: Data, base: Int, clips: [String: ScanPack.Clip], axes: [String: StrideAxes]
    /// The game's own copy, read once. Without the file everybody walks with the few takes of the scans.
    static let shared: Strides? = open()
    /// In a packed app the file lies in Resources, in a source tree in `movement` beside `Sources`. PANAME_STRIDES names another one, or "off".
    static func open() -> Strides? {
        let said = ProcessInfo.processInfo.environment["PANAME_STRIDES"]
        if said == "off" { return nil }
        var l = [said.map { URL(fileURLWithPath: $0) }, Bundle.main.url(forResource: "strides", withExtension: "pack")]
        var up = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent()
        for _ in 0..<4 {
            l.append(up.appendingPathComponent("movement/strides.pack"))
            up.deleteLastPathComponent()
        }
        for u in l.compactMap({ $0 }) { if let d = try? Data(contentsOf: u, options: .mappedIfSafe), let s = Strides(d) { return s } }
        return nil
    }
    init?(_ d: Data) {
        guard (17...12000000).contains(d.count), d.prefix(8) == ScanPack.magic else { return nil }
        let n = d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self) }
        guard n <= d.count - 16 else { return nil }
        let end = 16 + Int(n), h = d.subdata(in: 16..<end), page = ScanPack.page
        let start = (end + page - 1) / page * page, size = d.count - start
        guard let pack = try? JSONDecoder().decode(ScanPack.self, from: h),
            let extra = try? JSONDecoder().decode(StrideHeader.self, from: h), pack.clips.count == extra.strides.count
        else { return nil }
        var list = [String: ScanPack.Clip](), meta = [String: StrideInfo]()
        for (c, m) in zip(pack.clips, extra.strides) {
            let k = c.bones.count
            guard c.name == m.name, list[c.name] == nil, c.fps == 30, (2...1801).contains(c.frames), k == 23,
                c.rot >= 0, c.rot <= size - c.frames * k * 8, c.root >= 0, c.root <= size - c.frames * 12,
                let a = extra.axes[c.name.hasPrefix("m_") ? "m" : "f"], a.parent.count == k, a.other.count == k, a.rest.count == k,
                a.parent.indices.allSatisfy({ (-1..<$0).contains(a.parent[$0]) && (0..<k).contains(a.other[$0]) }),
                m.hands.count == 2, m.duration == Float(c.frames - 1) / 30
            else { return nil }
            list[c.name] = c
            meta[c.name] = m
        }
        data = d
        base = start
        axes = extra.axes
        clips = list
        info = meta
    }
    /// Packed samples, also used for the converter's round-trip checks.
    func samples(_ name: String, mirrored: Bool = false) -> ([simd_quatf], [SIMD3<Float>])? {
        guard let c = clips[name], let a = axes[name.hasPrefix("m_") ? "m" : "f"] else { return nil }
        return data.withUnsafeBytes { b in
            var q = [simd_quatf](), r = [SIMD3<Float>]()
            for i in 0..<(c.frames * c.bones.count) {
                let v = b.loadUnaligned(fromByteOffset: base + c.rot + i * 8, as: SIMD4<Int16>.self)
                let f = SIMD4<Float>(v)
                guard simd_length(f) > 32000 else { return nil }
                q.append(simd_quatf(vector: simd_normalize(f)))
            }
            for i in 0..<c.frames {
                func at(_ j: Int) -> Float { b.loadUnaligned(fromByteOffset: base + c.root + i * 12 + j * 4, as: Float.self) }
                let v = SIMD3<Float>(mirrored ? -at(0) : at(0), at(1), at(2))
                guard simd_length(v) < 200 else { return nil }
                r.append(v)
            }
            return (mirrored ? a.reflected(q) : q, r)
        }
    }
    #if !STRIDES_TOOL
        private var cache = [String: Clip](), lock = NSLock(), bearings = [Bool: Bearing]()
        /// How an ordinary person of this skeleton stands, taken from the recording of somebody who waits. Only called with the lock held.
        private func bearing(_ male: Bool) -> Bearing? {
            if let b = bearings[male] { return b }
            let name = (male ? "m_" : "") + "Neutral_idle"
            guard let c = clips[name], let a = axes[male ? "m" : "f"], var (q, r) = samples(name) else { return nil }
            Strides.raise(&q, c.bones, a.parent, male)
            let b = Bearing(q, r, c.bones, a)
            bearings[male] = b
            return b
        }
        /// Look up once per layer. Mirrored takes share the same clock with the feet exchanged.
        /// `still`: for starts, stops and turns. The game moves and turns the person, so the way over ground and the turning go; what sways about them stays.
        func clip(_ name: String, mirrored: Bool = false, still: Bool = false) -> Clip? {
            let title = mirrored ? name + "_mirror" : name, key = still ? title + "~still" : title
            lock.lock()
            defer { lock.unlock() }
            if let c = cache[key] { return c }
            guard let c = clips[name], !mirrored || info[name]?.mirror == true, var (q, r) = samples(name, mirrored: mirrored) else {
                return nil
            }
            var raised = [Float]()
            if let a = axes[name.hasPrefix("m_") ? "m" : "f"], let kind = info[name]?.kind {
                // first the turning goes, then the back can be straightened forwards
                if still {
                    let h = a.rest[1]
                    Strides.settle(&q, &r, c.bones.count, simd_quatf(ix: h[0], iy: h[1], iz: h[2], r: h[3]).inverse)
                }
                Strides.raise(&q, c.bones, a.parent, name.hasPrefix("m_"))
                if still || kind == "walk", let calm = bearing(name.hasPrefix("m_")) {
                    let low = r
                    if still { calm.steady(&q, &r, c.bones, a, turning: kind == "turn") } else { calm.straighten(&q, &r, c.bones, a) }
                    raised = zip(r, low).map { $0.y - $1.y }
                }
            }
            let result = Clip(name: title, fps: c.fps, frames: c.frames, bones: c.bones, rot: q, root: r, loop: c.loop)
            result.raised = raised
            cache[key] = result
            return result
        }
        /// How many movements are unpacked, and how many megabytes they take; for tests.
        var unpacked: (Int, Double) {
            lock.lock()
            defer { lock.unlock() }
            var n = 0
            for c in cache.values { n += c.rot.count + c.keys.count + c.root.count }
            return (cache.count, Double(n * 16) / 1e6)
        }
        /// The performer looked at the floor and the fit rounded the upper back: standing at ease the head was 18 degrees down. Everything sits up by the same angles, so that the ways of walking differ as much as before. Degrees forward for lower back, chest, neck and head, female then male.
        private static let upright: [[String: Float]] = [
            ["Bip01 Spine1": -3, "Bip01 Spine2": -13, "Bip01 Neck": -8, "Bip01 Head": -17],
            ["Bip01 Spine1": -3, "Bip01 Spine2": 3, "Bip01 Neck": -1, "Bip01 Head": -14]
        ]
        private static func raise(_ q: inout [simd_quatf], _ bones: [String], _ parent: [Int], _ male: Bool) {
            let n = bones.count, up = bones.map { (upright[male ? 1 : 0][$0] ?? 0) * .pi / 180 }
            for f in 0..<q.count / n { tip(&q, f * n, parent, up) }
        }
        /// Tips single bones of one picture (its first bone is number `at`) forward by `up` radians, seen from outside. All others keep the direction they had: a trunk that comes up takes neither the arms nor the legs with it.
        static func tip(_ q: inout [simd_quatf], _ at: Int, _ parent: [Int], _ up: [Float]) {
            let x = SIMD3<Float>(1, 0, 0)
            var g = [simd_quatf](), h = g
            g.reserveCapacity(up.count)
            h.reserveCapacity(up.count)
            for i in up.indices {
                let a = q[at + i], p = parent[i]
                g.append(p < 0 ? a : g[p] * a)
                h.append(up[i] == 0 ? g[i] : simd_quatf(angle: up[i], axis: x) * g[i])
                if p >= 0, up[i] != 0 || up[p] != 0 { q[at + i] = simd_normalize(h[p].inverse * h[i]) }
            }
        }
        /// Takes the way and the heading out of a movement, both as smooth lines over a third of a second.
        private static func settle(_ q: inout [simd_quatf], _ r: inout [SIMD3<Float>], _ n: Int, _ hips: simd_quatf) {
            let N = r.count, w = 9
            var yaw = [Float](repeating: 0, count: N)
            for f in 0..<N {
                let z = (q[f * n] * q[f * n + 1] * hips).act(SIMD3<Float>(0, 0, 1)), a = atan2(z.x, z.z)
                yaw[f] = f == 0 ? a : yaw[f - 1] + wrapPi(a - yaw[f - 1])
            }
            func smooth(_ v: (Int) -> Float, _ f: Int) -> Float {
                let k = min(w, f, N - 1 - f)
                var s: Float = 0, t: Float = 0
                for j in -k...k {
                    let u = 1 - Float(j * j) / Float((k + 1) * (k + 1))
                    s += v(f + j) * u
                    t += u
                }
                return s / t
            }
            let x = (0..<N).map { f in smooth({ r[$0].x }, f) }, z = (0..<N).map { f in smooth({ r[$0].z }, f) },
                h = (0..<N).map { f in smooth({ yaw[$0] }, f) }
            for f in 0..<N {
                let b = simd_quatf(angle: -h[f], axis: SIMD3(0, 1, 0))
                q[f * n] = b * q[f * n]
                let d = b.act(SIMD3(r[f].x - x[f], 0, r[f].z - z[f]))
                r[f] = SIMD3(d.x, r[f].y, d.z)
            }
        }
    #endif
}

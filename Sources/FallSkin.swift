import Foundation
import simd

struct FallSkin {
    enum Part: Int, CaseIterable {
        case hips, torso, back, head, upperArm, forearm, hand, thigh, calf, shoe
    }

    private static let lock = NSLock()
    private static var cache: [String: FallSkin] = [:]

    static func prepare(_ b: Body) {
        lock.lock()
        defer { lock.unlock() }
        if cache[b.who.name] == nil { cache[b.who.name] = FallSkin(b) }
    }

    static func of(_ b: Body) -> FallSkin? {
        lock.lock()
        defer { lock.unlock() }
        return cache[b.who.name]
    }

    struct Point: Hashable {
        let p: V4, w: V4, i: SIMD4<UInt8>
        let part: Part, right: Bool
        var side: Int { right ? 1 : 0 }

        @inlinable @inline(__always) func at(_ palette: [simd_float4x4]) -> V4 {
            var q = (palette[Int(i.x)] * p) * w.x
            if w.y > 0 { q += (palette[Int(i.y)] * p) * w.y }
            if w.z > 0 { q += (palette[Int(i.z)] * p) * w.z }
            if w.w > 0 { q += (palette[Int(i.w)] * p) * w.w }
            return q
        }
    }

    func full(_ j: Int) -> [Point] { j == 2 ? head : detail[j] }

    var points: [Point] = []
    var head: [Point] = []
    var knee = [[Point]](repeating: [], count: 2)
    var outline = [[Point]](repeating: [], count: 15)
    var sections = [[Point]](repeating: [], count: 15)
    var detail = [[Point]](repeating: [], count: 15)
    var bones = [[Int]](repeating: [], count: 15)
    var pivots: [Int] = []
    var links: [Int] = []
    init(_ b: Body, complete: Bool = false) {
        guard let l = b.limbs, let geo = b.node.geometry, let (buf, offset) = geo.skin else { return }
        let g = b.rig
        var group = [(Part, Int)](repeating: (.hips, 0), count: g.parent.count)
        for i in g.parent.indices {
            if g.parent[i] >= 0 { group[i] = group[g.parent[i]] }
            if g.bones[i].name.hasPrefix("Bip01 Spine") { group[i] = (.torso, 0) }
            if i == g.head { group[i] = (.head, 0) }
            for k in 0..<2 {
                let a = l.arms[k], f = l.legs[k]
                if i == a.upper { group[i] = (.upperArm, k) }
                if i == a.fore { group[i] = (.forearm, k) }
                if i == a.hand { group[i] = (.hand, k) }
                if i == f.thigh { group[i] = (.thigh, k) }
                if i == f.calf { group[i] = (.calf, k) }
                if i == f.foot { group[i] = (.shoe, k) }
            }
        }
        // The trunk and head come first, then four chains in shoulder, elbow, wrist order.
        links = group.map { part, side in
            switch part {
            case .hips: return 0
            case .torso, .back: return 1
            case .head: return 2
            case .thigh: return 3 + side
            case .upperArm: return 5 + side
            case .calf: return 7 + side
            case .forearm: return 9 + side
            case .shoe: return 11 + side
            case .hand: return 13 + side
            }
        }
        for i in links.indices { bones[links[i]].append(i) }
        pivots = [0, g.chest, g.head] + l.legs.map(\.thigh) + l.arms.map(\.upper)
        pivots += l.legs.map(\.calf) + l.arms.map(\.fore)
        pivots += l.legs.map(\.foot) + l.arms.map(\.hand)
        pivots += l.legs.map(\.toe) + l.arms.map { $0.fingers[2][2] }
        var seen = Set<Point>(), face = Set<SIMD3<Int32>>()
        func add(_ p: V3, _ i: SIMD4<UInt8>, _ w: SIMD4<UInt8>) {
            var best = 0
            for j in 1..<4 where w[j] > w[best] { best = j }
            let (part, side) = group[Int(i[best])]
            let back = part == .torso && p.z < g.pivot[Int(i[best])].z
            let link = links[Int(i[best])], weights = V4(w) / max(1, V4(w).sum())
            let point = Point(p: V4(p, 1), w: weights, i: i, part: back ? .back : part, right: side == 1)
            if complete {
                points.append(point)
            } else if seen.insert(point).inserted {
                // At a riser even coincident vertices can separate if their weights differ.
                if part == .head {
                    head.append(point)
                    if !face.insert(SIMD3<Int32>((p * 100).rounded(.toNearestOrEven))).inserted { return }
                }
                detail[link].append(point)
            }
        }
        Cast.shared?.fallShape(b.who) { p, i, w in
            add(p, unsafeBitCast(i, to: SIMD4<UInt8>.self), unsafeBitCast(w, to: SIMD4<UInt8>.self))
        }
        let verts = geo.corners, sk = buf.contents() + offset
        for n in 0..<geo.vn {
            let v = verts[n], kind = v.aux >> 24
            guard kind == Cast.Kind.face.rawValue << 4 || kind == 3 || kind >> 4 == Cast.Kind.hand.rawValue else { continue }
            add(
                V3(v.px, v.py, v.pz), sk.load(fromByteOffset: n * 8, as: SIMD4<UInt8>.self),
                sk.load(fromByteOffset: n * 8 + 4, as: SIMD4<UInt8>.self))
        }
        guard !complete else { return }
        // The recovering knee may be on a different step from the rest of the shin.
        for side in 0..<2 {
            let y = g.pivot[pivots[7 + side]].y
            for j in [3 + side, 7 + side] { knee[side] += detail[j].filter { abs($0.p.y - y) < 0.07 } }
        }
        // A flat surface touches a support point. At risers the contact can lie between extremes.
        for j in detail.indices {
            var chosen = Set<Int>(), kept = chosen
            var bottom = V4(repeating: 10), top = V4(repeating: -10)
            for v in detail[j] {
                bottom = simd_min(bottom, v.p)
                top = simd_max(top, v.p)
            }
            let dim = top - bottom
            let axis = dim.x > max(dim.y, dim.z) ? 0 : dim.y > dim.z ? 1 : 2
            for x in -1...1 {
                for y in -1...1 {
                    for z in -1...1 where x != 0 || y != 0 || z != 0 {
                        let d = V4(Float(x), Float(y), Float(z), 0)
                        var best: Float = -10, index = -1
                        var heights = SIMD8<Float>(repeating: -10), winners = SIMD8<Int32>(repeating: -1)
                        for (i, v) in detail[j].enumerated() {
                            let h = simd_dot(v.p, d)
                            let band = min(7, Int((v.p[axis] - bottom[axis]) * 7.99 / max(dim[axis], 0.001)))
                            if h > heights[band] {
                                heights[band] = h
                                winners[band] = Int32(i)
                            }
                            if h > best {
                                best = h
                                index = i
                            }
                        }
                        for k in 0..<8 where winners[k] >= 0 {
                            let i = Int(winners[k])
                            if kept.insert(i).inserted { sections[j].append(detail[j][i]) }
                        }
                        if index >= 0 && chosen.insert(index).inserted { outline[j].append(detail[j][index]) }
                    }
                }
            }
        }
        head.trim()
        for j in detail.indices { detail[j].trim() }
    }
}

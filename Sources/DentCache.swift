import Metal
import simd

/// Shared by the surface, glass and shadow passes. Only the GPU writes this store, in command queue order.
final class DentCache {
    static let bytes = 2_650_000, scratch = 163840
    let buffer = GPU.need(GPU.dev.makeBuffer(length: bytes, options: .storageModePrivate))

    private struct Entry {
        var version: Int, role: UInt32, kind: Kind, dents: [Dent], range: Range<Int>, used: UInt32
    }
    private var entries: [Entry] = []

    // One mask per 32 vertices. Fixed parts inside the cabin need no record unless they can carry a mark.
    static func blocks(_ vertices: UnsafeBufferPointer<PV>, _ space: Clearance, _ dents: [Dent], _ role: UInt32 = 0) -> [SIMD2<UInt32>] {
        let n = (vertices.count + 31) / 32
        var table = [SIMD2<UInt32>](repeating: .zero, count: n)
        var next = UInt32(n)
        let car = space.kind != .bus && space.kind != .scooter
        let nose = car && dents.contains { $0.inward.z < -0.70 && $0.at.z > space.tyre.z }
        let core = space.core
        for block in 0..<n {
            var bits: UInt32 = 0
            let start = block * 32
            for i in start..<min(start + 32, vertices.count) {
                // A door or fork has a local origin. These small meshes fit in full.
                if role != 0 {
                    bits |= 1 << (i - start)
                    continue
                }
                let v = vertices[i], tag = 255 - (v.c >> 24), mat = Int(v.aux & 255)
                let glass = mat == M.glass.rawValue
                let lid = nose && (tag == 1 || tag == 8 || tag == 10)
                let fixed = abs(v.px) <= core.x && v.pz >= core.y && v.pz <= core.z
                if !lid && !glass {
                    if fixed {
                        if abs(v.py - space.height) >= 0.311 { continue }
                        if mat != M.paint.rawValue && mat != M.flat.rawValue && mat != M.chrome.rawValue && mat != M.lens.rawValue
                            && mat != M.trim.rawValue && mat != M.plate.rawValue
                        {
                            continue
                        }
                    }
                    // The front fold can pull the wing as far back as the door, outside the impact sphere.
                    let front = nose && !fixed && v.pz > 0
                    if !front && tag != 3 && tag != 6 {
                        let p = V3(v.px, v.py, v.pz)
                        if !dents.contains(where: { simd_distance_squared($0.at, p) < ($0.radius + 0.003) * ($0.radius + 0.003) }) {
                            continue
                        }
                    }
                }
                bits |= 1 << (i - start)
            }
            table[block] = SIMD2(bits, next)
            next += UInt32(bits.nonzeroBitCount)
        }
        return table
    }

    /// Pin a range until this frame ends. If the store fills, the ordinary dent shader can still draw the mesh.
    func find(_ mesh: Geo, _ damage: Damage, _ frame: UInt32, role: UInt32 = 0, fill: (Int, [SIMD2<UInt32>]) -> Void) -> Int {
        if let i = entries.firstIndex(where: {
            $0.version == mesh.version && $0.role == role && $0.kind == damage.space.kind && $0.dents == damage.dents
        }) {
            entries[i].used = frame
            return entries[i].range.lowerBound
        }
        if (mesh.vn + 31) / 32 * 8 > Self.scratch { return -1 }
        let blocks = Self.blocks(mesh.corners, damage.space, damage.dents, role)
        guard let last = blocks.last else { return -1 }
        let bytes = ((Int(last.y) + last.x.nonzeroBitCount) * 8 + 255) & ~255
        if bytes > Self.bytes || mesh.vn == 0 { return -1 }
        // On a miss, reclaim old views together. Leave a full shadow cycle for the other cascades.
        entries.removeAll { frame &- $0.used > 4 }
        var start = 0
        for e in entries {
            if start + bytes <= e.range.lowerBound { break }
            start = e.range.upperBound
        }
        if start + bytes > Self.bytes || entries.count >= 64 {
            start = 0
            for e in entries where e.used == frame {
                if start + bytes <= e.range.lowerBound { break }
                start = e.range.upperBound
            }
            if start + bytes > Self.bytes { return -1 }
            entries.removeAll { $0.range.overlaps(start..<(start + bytes)) }
            if entries.count >= 64 {
                guard let i = entries.firstIndex(where: { $0.used != frame }) else { return -1 }
                entries.remove(at: i)
            }
        }
        let e = Entry(
            version: mesh.version, role: role, kind: damage.space.kind, dents: damage.dents, range: start..<(start + bytes), used: frame)
        entries.insert(e, at: entries.firstIndex { $0.range.lowerBound > start } ?? entries.count)
        fill(start, blocks)
        return start
    }
}

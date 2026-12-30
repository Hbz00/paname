import Foundation

/// puts the triangles of a dense model in an order that lets the graphics chip use each corner again while it still has it, and joins corners that are the same in everything. Looks exactly the same, costs less
enum CarOrder {
    typealias Raw = ([PV], [UInt32], [UInt32], [UInt32])
    static func tidy(_ r: Raw, group: Bool = false) -> Raw {
        if r.1.count < 600 { return r }
        var map = weld(r.0)
        let t = r.1.map { map[Int($0)] }, o = group && t.count >= Geo.groupFrom * 3 ? t : order(t, r.0.count)
        // corners in the order in which they are first asked for
        var at = [UInt32](repeating: .max, count: r.0.count), v: [PV] = []
        v.reserveCapacity(r.0.count)
        func lay(_ i: UInt32) -> UInt32 {
            let k = Int(i)
            if at[k] == .max {
                at[k] = UInt32(v.count)
                v.append(r.0[k])
            }
            return at[k]
        }
        let a = o.map(lay), c = r.2.map { lay(map[Int($0)]) }, b = r.3.map { lay(map[Int($0)]) }
        map = []
        return (v, a, c, b)
    }
    /// for every corner the first one that is equal to it bit by bit
    private static func weld(_ v: [PV]) -> [UInt32] {
        var size = 1024
        while size < v.count * 2 { size *= 2 }
        var slot = [UInt32](repeating: .max, count: size), map = [UInt32](repeating: 0, count: v.count)
        v.withUnsafeBytes { b in
            let q = b.bindMemory(to: SIMD4<UInt64>.self)
            for i in 0..<q.count {
                let k = q[i]
                var h = k.x
                for w in [k.y, k.z, k.w] {
                    h = (h ^ w) &* 0x9E3779B97F4A7C15
                    h ^= h >> 29
                }
                var s = Int(truncatingIfNeeded: h) & (size - 1)
                while slot[s] != .max && q[Int(slot[s])] != k { s = (s + 1) & (size - 1) }
                if slot[s] == .max { slot[s] = UInt32(i) }
                map[i] = slot[s]
            }
        }
        return map
    }
    /// fans of triangles round one corner after the other, always one that is still at hand (Sander, Nehab, Barczak 2007)
    private static func order(_ t: [UInt32], _ n: Int, hold: Int = 24) -> [UInt32] {
        var idx: [UInt32] = []
        idx.reserveCapacity(t.count)
        for i in stride(from: 0, to: t.count - 2, by: 3) where t[i] != t[i + 1] && t[i + 1] != t[i + 2] && t[i] != t[i + 2] {
            idx += [t[i], t[i + 1], t[i + 2]]
        }
        var first = [Int32](repeating: 0, count: n + 1), live = [Int32](repeating: 0, count: n)
        for i in idx { live[Int(i)] += 1 }
        for i in 0..<n { first[i + 1] = first[i] + live[i] }
        var fill = first, near = [Int32](repeating: 0, count: idx.count)
        for (k, i) in idx.enumerated() {
            near[Int(fill[Int(i)])] = Int32(k / 3)
            fill[Int(i)] += 1
        }
        var when = [Int](repeating: 0, count: n), done = [Bool](repeating: false, count: idx.count / 3), stack: [UInt32] = [],
            out: [UInt32] = [], ring: [UInt32] = [], now = hold + 1, next = 0
        out.reserveCapacity(idx.count)
        var f = idx.first.map(Int.init) ?? -1
        while f >= 0 {
            ring.removeAll(keepingCapacity: true)
            for k in first[f]..<first[f + 1] {
                let q = Int(near[Int(k)])
                if done[q] { continue }
                done[q] = true
                for j in 0..<3 {
                    let i = idx[q * 3 + j], m = Int(i)
                    out.append(i)
                    stack.append(i)
                    ring.append(i)
                    live[m] -= 1
                    if now - when[m] > hold {
                        when[m] = now
                        now += 1
                    }
                }
            }
            var best = -1, top = -1
            for i in ring {
                let m = Int(i)
                if live[m] <= 0 { continue }
                let age = now - when[m], p = age + 2 * Int(live[m]) <= hold ? age : 0
                if p > top {
                    top = p
                    best = m
                }
            }
            if best < 0 {
                while let i = stack.popLast() {
                    if live[Int(i)] > 0 {
                        best = Int(i)
                        break
                    }
                }
                if best < 0 {
                    while next < n {
                        if live[next] > 0 {
                            best = next
                            break
                        }
                        next += 1
                    }
                }
            }
            f = best
        }
        return out
    }
    /// corners worked out per triangle with a small store, only for tests
    static func cost(_ t: [UInt32], hold: Int = 24) -> Double {
        var when: [UInt32: Int] = [:], now = hold + 1
        for i in t {
            if now - (when[i] ?? 0) > hold {
                when[i] = now
                now += 1
            }
        }
        return Double(now - hold - 1) / Double(max(t.count / 3, 1))
    }
}

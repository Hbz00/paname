import simd
import Foundation

/// Everybody's finished body, clothes and hair, kept on disk. Sewing and combing them takes every core for seconds, so it is done once for each version of the game; from then on they are only read, which takes a moment.
final class Closet {
    struct Item { var lods: [Cast.Soup], hair: HairGeo?, out: Outline, flaps: [Flap] }
    typealias Finished = (key: String, geo: [Geo], hair: HairGeo?, out: Outline, flaps: [Flap])
    static let shared = Closet()
    static var waits = false
    static let magic: UInt64 = 0x3442_4F52_4441_5750
    private var data: Data?, payloadEnd = 0, items: [String: [Int]] = [:]
    /// Town and main have different material numbers. A test never writes inside the app.
    static let file: URL? = BakeKey.folder?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "paname").appendingPathComponent(
        CommandLine.arguments.contains("--test") && CommandLine.arguments.contains("fit")
            ? "sketch.closet" : Town.wanted ? "town.closet" : "people.closet")
    static let mark: String = {
        guard var k = BakeKey.build, let s = Scans.shared else { return UUID().uuidString }
        s.data.withUnsafeBytes {
            let n = $0.count, e = min(n, 1 << 20)
            k.add([n])
            k.add(UnsafeRawBufferPointer(rebasing: $0[0..<e]))
            k.add(UnsafeRawBufferPointer(rebasing: $0[(n - e)..<n]))
        }
        if let q = Scans.path?.resolvingSymlinksInPath().path, let a = try? FileManager.default.attributesOfItem(atPath: q) {
            k.add([((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0).bitPattern])
        }  // 230 MB of scans are known by their size, date, start and end; reading all of them at every start would cost more than it saves
        let b = Bundle.main, e = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        for u in [
            b.url(forResource: "default", withExtension: "metallib"), e.appendingPathComponent("default.metallib"),
            b.url(forResource: "Shaders", withExtension: "metal"), e.appendingPathComponent("Shaders.metal")
        ] { if let u, let d = try? Data(contentsOf: u, options: .mappedIfSafe) { d.withUnsafeBytes { k.add($0) } } }
        return String(k.h, radix: 16)
    }()
    /// changes with everything that is said about a person, and with the numbers that the materials have in this run
    static func key(_ w: Persona) -> String {
        var h: UInt64 = 0xcbf29ce484222325 &+ UInt64(Scans.shared?.matBase ?? 0) &* 0x9E3779B97F4A7C15
        for b in "\(w)".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return w.name + " " + String(h, radix: 16)
    }
    private struct Index: Codable { var mark: String, items: [String: [Int]] }
    init(_ at: URL? = Closet.file) {
        guard let u = at, let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count > 32, d.count <= 256 << 20 else { return }
        let n = d.count
        func u64(_ o: Int) -> UInt64 { d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) } }
        guard u64(n - 8) == Closet.magic, case let l = Int(truncatingIfNeeded: u64(n - 16)), l > 0, l <= 1 << 20, l < n - 24 else { return }
        var sum = BakeKey()
        d.withUnsafeBytes { sum.update(UnsafeRawBufferPointer(rebasing: $0.prefix(n - 24))) }
        guard sum.h == u64(n - 24), let i = try? JSONDecoder().decode(Index.self, from: d.subdata(in: (n - 24 - l)..<(n - 24))),
            i.mark == Closet.mark
        else { return }
        data = d
        payloadEnd = n - 24 - l
        items = i.items
    }
    var count: Int { items.count }
    func has(_ w: Persona) -> Bool { items[Closet.key(w)] != nil }

    // MARK: reading
    private struct Reader {
        let d: Data
        var o: Int, end: Int
        mutating func take<T>(_ t: T.Type) -> [T]? {
            guard end - o >= 16 else { return nil }
            let n = Int(truncatingIfNeeded: d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt64.self) }),
                s = MemoryLayout<T>.stride
            o += 16
            guard n >= 0, n < 1 << 26, (n * s + 15) / 16 * 16 <= end - o else { return nil }
            if n == 0 { return [] }  // an empty list made by hand writes into the one empty list the whole program shares
            let r = [T](unsafeUninitializedCapacity: n) { b, c in
                d.withUnsafeBytes { q in if n > 0 { memcpy(b.baseAddress!, q.baseAddress! + o, n * s) } }
                c = n
            }
            o += (n * s + 15) / 16 * 16
            return r
        }
    }
    func get(_ w: Persona) -> Item? {
        guard let d = data, let r = items[Closet.key(w)], r.count == 2, r[0] >= 0, r[0] <= payloadEnd, r[1] >= 0, r[1] <= payloadEnd - r[0],
            let bones = Scans.shared?.info(w.body)?.bones.count
        else { return nil }
        var q = Reader(d: d, o: r[0], end: r[0] + r[1]), l: [Cast.Soup] = []
        for _ in 0..<3 {
            guard let v = q.take(PV.self), let s = q.take(UInt8.self), let o = q.take(UInt32.self), let c = q.take(UInt32.self), !v.isEmpty,
                s.count == v.count * 8, !o.isEmpty || !c.isEmpty, o.count % 3 == 0, c.count % 3 == 0, o.allSatisfy({ $0 < v.count }),
                c.allSatisfy({ $0 < v.count })
            else { return nil }
            l.append(Cast.Soup(v: v, sk: s, o: o, c: c))
        }
        func valid(_ x: UInt32) -> Bool {
            for j in 0..<4 where Int(x >> (8 * j) & 255) >= bones { return false }
            return true
        }
        // Five unused header words hold the bag pose. The arrays keep their sizes and offsets.
        var pose: [V2] = []
        func measure<T>(_ type: T.Type) -> [T]? {
            let offset = q.o + 8
            guard let a = q.take(type) else { return nil }
            pose.append(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: V2.self) })
            return a
        }
        guard let f = measure(Float.self), f.count == 6, f.allSatisfy({ $0.isFinite }), f[1] > f[0], let i = measure(Int32.self),
            i.count == 4, (0...8).contains(i[3]), let R = measure(Float.self), let z = measure(Float.self), let t = measure(Float.self),
            let c = q.take(V3.self), let p = q.take(Pocket.self), p.count == (i[2] & 3).nonzeroBitCount, p.allSatisfy({ valid($0.sk.0) }),
            R.count == Outline.rows * Outline.cols, z.count == Outline.rows, t.count == 2 * Outline.limbs, R.allSatisfy({ $0.isFinite }),
            z.allSatisfy({ $0.isFinite }), t.allSatisfy({ $0.isFinite })
        else { return nil }
        var o = Outline()
        if pose.contains(where: { $0 != .zero }) {
            let half = V3(pose[1].y, pose[2].x, pose[2].y)
            let turn = V4(pose[3].x, pose[3].y, pose[4].x, pose[4].y)
            guard pose.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), half.min() > 0, abs(simd_length_squared(turn) - 1) < 0.001
            else { return nil }
            o.bag = (V3(pose[0], pose[1].x), half, simd_quatf(vector: turn))
        }
        (o.hip, o.neck, o.side, o.thigh, o.soft) = (f[0], f[1], f[2], f[3], f[4])
        (o.pocket, o.strap) = (Int(i[0]), Int(i[1]))
        o.r = R
        o.zc = z
        o.thick = t
        o.crown = c
        var k = 0
        o.pockets = (0..<2).map { s in
            if i[2] >> Int32(s) & 1 == 0 || k >= p.count { return nil }
            k += 1
            return p[k - 1]
        }
        for _ in 0..<Int(i[3]) {
            guard let s = q.take(V3.self), s.count % 2 == 0 else { return nil }
            o.straps.append(stride(from: 0, to: s.count, by: 2).map { (s[$0], s[$0 + 1]) })
        }
        var fl: [Flap] = [], next = bones
        guard let n = q.take(Int32.self), n.count == 1, (0...8).contains(n[0]) else { return nil }
        for _ in 0..<Int(n[0]) {
            guard let a = q.take(Int32.self), a.count == 6, let s = q.take(V4.self), s.count == 2, let p = q.take(V3.self),
                let k = q.take((UInt32, UInt32).self), (0...2).contains(a[0]), a[1] >= 2, a[2] >= 2, Int(a[1]) * Int(a[2]) == p.count,
                k.count == p.count, a[3] == next, next + p.count <= 256, k.allSatisfy({ valid($0.0) })
            else { return nil }
            next += p.count
            var x = Flap()
            x.kind = [.coat, .skirt, .scarf][Int(a[0])]
            (x.rows, x.cols, x.first) = (Int(a[1]), Int(a[2]), Int(a[3]))
            (x.loop, x.closed) = (a[4] != 0, a[5] != 0)
            x.size = s[0]
            x.leg = V3(s[1].x, s[1].y, s[1].z)
            x.slim = s[1].w
            x.p = p
            x.sk = k
            fl.append(x)
        }
        for s in l {
            for i in stride(from: 0, to: s.sk.count, by: 8) {
                if s.sk[i] >= next || s.sk[i + 1] >= next || s.sk[i + 2] >= next || s.sk[i + 3] >= next { return nil }
            }
        }
        guard let a = q.take(Int32.self), a.count == 6, let e = q.take(V4.self), e.count == 4, let u = q.take(Float.self),
            (-1...4).contains(a[0]), a[1] >= 0, a[2...5].allSatisfy({ $0 >= 0 && $0 < bones })
        else { return nil }
        if a[0] == -1 { return q.o == q.end ? Item(lods: l, hair: nil, out: o, flaps: fl) : nil }
        var t2: [HairGeo.Strips] = []
        for _ in 0..<Int(a[0]) {
            guard let b = q.take(Int32.self), b.count == 3, b[0] >= 0, b[0] < 4, b[2] > 1, let r = q.take(HairGeo.Row.self),
                let c = q.take(HairGeo.Card.self), !c.isEmpty, r.count == c.count * Int(b[2])
            else { return nil }
            t2.append(HairGeo.Strips(kind: [.long, .short, .beard, .curl][Int(b[0])], curls: b[1] != 0, rows: Int(b[2]), row: r, card: c))
        }
        guard let mk = q.take(Int32.self), mk.count == 2, (0...4).contains(mk[0]) else { return nil }
        var ms: [Mane] = []
        for _ in 0..<Int(mk[0]) {
            guard let v = q.take(Mane.Dot.self), let t = q.take(UInt16.self), t.count % 3 == 0, t.allSatisfy({ $0 < v.count }) else {
                return nil
            }
            ms.append(Mane(dot: v, tri: t))
        }
        guard q.o == q.end else { return nil }
        return Item(
            lods: l,
            hair: HairGeo(
                t2, ms, Int(mk[1]), V3(e[0].x, e[0].y, e[0].z), V3(e[2].x, e[2].y, e[2].z), e[1],
                SIMD3(UInt32(a[2]), UInt32(a[3]), UInt32(a[4])), UInt32(a[5]), Int(a[1]), u, Int(e[3].w), V3(e[3].x, e[3].y, e[3].z)),
            out: o, flaps: fl)
    }

    // MARK: writing
    /// writes everybody straight from what is drawn; first under another name, so that a broken file is never found
    @discardableResult static func write(_ all: [Finished], _ at: URL? = Closet.file) -> Bool {
        guard let u = at else { return false }
        let dir = u.deletingLastPathComponent(), fm = FileManager.default,
            tmp = dir.appendingPathComponent("people.\(UUID().uuidString).part")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where f.pathExtension == "part"
            && (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map({
                Date().timeIntervalSince($0) > 600
            }) == true
        { try? fm.removeItem(at: f) }
        guard fm.createFile(atPath: tmp.path, contents: nil), let h = try? FileHandle(forWritingTo: tmp) else { return false }
        var at = 0, ok = true, sum = BakeKey(), idx = Index(mark: mark, items: [:])
        func raw(_ p: UnsafeRawPointer?, _ n: Int, _ bytes: Int, _ spare: V2 = .zero) {
            var d = Data(capacity: 16 + bytes + 16)
            withUnsafeBytes(of: (UInt64(n), spare)) { d.append(contentsOf: $0) }
            if let p = p, bytes > 0 { d.append(p.assumingMemoryBound(to: UInt8.self), count: bytes) }
            d.append(contentsOf: [UInt8](repeating: 0, count: (16 - bytes % 16) % 16))
            d.withUnsafeBytes { sum.update($0) }
            do {
                try h.write(contentsOf: d)
                at += d.count
            } catch { ok = false }
        }
        func put<T>(_ a: [T], _ spare: V2 = .zero) { a.withUnsafeBytes { raw($0.baseAddress, a.count, $0.count, spare) } }
        for w in all where ok && w.geo.count == 3 {
            let from = at
            for g in w.geo {
                guard let s = g.skin else {
                    ok = false
                    break
                }
                raw(g.vb.contents() + g.vo, g.vn, g.vn * 32)
                raw(s.0.contents() + s.1, g.vn * 8, g.vn * 8)
                put(g.order(g.opaque))
                put(g.order(g.cut))
            }
            let o = w.out
            let centre = o.bag?.c ?? .zero, half = o.bag?.half ?? .zero, turn = o.bag?.q.vector ?? .zero
            put([o.hip, o.neck, o.side, o.thigh, o.soft, 0], V2(centre.x, centre.y))
            put(
                [
                    Int32(o.pocket), Int32(o.strap), Int32((o.pockets[0] != nil ? 1 : 0) | (o.pockets[1] != nil ? 2 : 0)),
                    Int32(o.straps.count)
                ], V2(centre.z, half.x))
            put(o.r, V2(half.y, half.z))
            put(o.zc, V2(turn.x, turn.y))
            put(o.thick, V2(turn.z, turn.w))
            put(o.crown)
            put(o.pockets.compactMap { $0 })
            for s in o.straps { put(s.flatMap { [$0.p, $0.n] }) }
            put([Int32(w.flaps.count)])
            for f in w.flaps {
                put([
                    Int32(f.kind == .coat ? 0 : (f.kind == .skirt ? 1 : 2)), Int32(f.rows), Int32(f.cols), Int32(f.first), f.loop ? 1 : 0,
                    f.closed ? 1 : 0
                ])
                put([f.size, V4(f.leg, f.slim)])
                put(f.p)
                put(f.sk)
            }
            if let h = w.hair {
                put([Int32(h.batches.count), Int32(h.astray), Int32(h.bones.x), Int32(h.bones.y), Int32(h.bones.z), Int32(h.jaw)])
                put([V4(h.c, 0), h.body, V4(h.head, 0), V4(h.rest, Float(h.hang))])
                put(h.outline)
                for b in h.batches {
                    put([Int32(b.kind == .long ? 0 : (b.kind == .short ? 1 : (b.kind == .beard ? 2 : 3))), b.curls ? 1 : 0, Int32(b.rows)])
                    raw(b.row.0.contents() + b.row.1, b.rows * b.cards, b.rows * b.cards * 12)
                    raw(b.card.0.contents() + b.card.1, b.cards, b.cards * 8)
                }
                put([Int32(h.manes.count), Int32(h.felt)])
                for m in h.manes {
                    raw(m.dot.0.contents() + m.dot.1, m.dots, m.dots * 16)
                    raw(m.tri.0.contents() + m.tri.1, m.count, m.count * 2)
                }
            } else {
                put([Int32(-1), 0, 0, 0, 0, 0])
                put([V4](repeating: V4(repeating: 0), count: 3))
                put([Float]())
            }
            idx.items[w.key] = [from, at - from]
        }
        if ok, let j = try? JSONEncoder().encode(idx) {
            j.withUnsafeBytes { sum.update($0) }
            var d = j
            withUnsafeBytes(of: (sum.h, UInt64(j.count), magic)) { d.append(contentsOf: $0) }
            do { try h.write(contentsOf: d) } catch { ok = false }
        } else {
            ok = false
        }
        try? h.close()
        if !ok || rename(tmp.path, u.path) != 0 {
            try? fm.removeItem(at: tmp)
            return false
        }
        return true
    }
    /// one person written and read again is the same to the last byte. For tests
    static func check() -> [(Bool, String)] {
        let ws =
            ["f14", "m23", "f3", "m4"].compactMap { n in Crowd.everyone.first { $0.name == n } }
            + [Crowd.zelie, Body.helmeted(Crowd.zelie)]
        guard let cast = Cast.shared else { return [(false, "no people")] }
        cast.prepare(ws)
        // two test runs may write at the same time
        let u = (file ?? URL(fileURLWithPath: "/dev/null")).deletingLastPathComponent()
            .appendingPathComponent("check-\(ProcessInfo.processInfo.processIdentifier).closet")
        let t = Date()
        guard write(cast.finished(ws), u) else { return [(false, "people can be written to disk")] }
        let c = Closet(u)
        var wrong: [String] = c.count == 6 ? [] : ["\(c.count) people"]
        for w in ws {
            guard let a = c.get(w) else {
                wrong.append("\(w.name) missing")
                continue
            }
            func must(_ ok: Bool, _ what: String) { if !ok { wrong.append("\(w.name) \(what)") } }
            let g = cast.finished([w])[0]
            for (l, s) in a.lods.enumerated() {
                let q = g.geo[l]
                must(
                    s.v.count == q.vn && memcmp(s.v.withUnsafeBytes { $0.baseAddress! }, q.vb.contents() + q.vo, q.vn * 32) == 0,
                    "points \(l)")
                must(s.o == q.order(q.opaque) && s.c == q.order(q.cut), "triangles \(l)")
            }
            must("\(a.out)" == "\(g.out)", "figure")
            must("\(a.flaps)" == "\(g.flaps)", "cloth")
            must((a.hair == nil) == (g.hair == nil), "hair or none")
            if let x = a.hair, let y = g.hair {
                must(x.c == y.c && x.head == y.head && x.body == y.body && x.bones == y.bones && x.jaw == y.jaw, "hair bones")
                must(x.astray == y.astray && x.outline == y.outline, "hair measures")
                must(
                    x.batches.count == y.batches.count
                        && zip(x.batches, y.batches).allSatisfy { p, q in
                            p.kind == q.kind && p.curls == q.curls && p.rows == q.rows && p.cards == q.cards
                                && memcmp(p.row.0.contents() + p.row.1, q.row.0.contents() + q.row.1, p.rows * p.cards * 12) == 0
                                && memcmp(p.card.0.contents() + p.card.1, q.card.0.contents() + q.card.1, p.cards * 8) == 0
                        }, "hair")
            }
        }
        if var d = try? Data(contentsOf: u) {
            d[32] ^= 1
            try? d.write(to: u, options: .atomic)
            if Closet(u).count != 0 { wrong.append("a changed file is read") }
        } else {
            wrong.append("no file")
        }
        var rejected = false
        if let w = ws.first, var bad = cast.finished([w]).first {
            c.items[bad.key] = [1, Int.max]
            let overflow = c.get(w) == nil
            var f = Flap()
            f.rows = 3
            f.cols = 2
            f.first = cast.skel(w.body).pos.count
            f.p = Array(repeating: .zero, count: 4)
            f.sk = Array(repeating: (0, 255), count: 4)
            bad.flaps = [f]
            rejected = overflow && write([bad], u) && Closet(u).get(w) == nil
        }
        try? FileManager.default.removeItem(at: u)
        return [
            (rejected, "a broken record length or extra row of cloth is rejected"),
            (
                wrong.isEmpty,
                String(format: "six people written to disk and read again are the same, %.2f s ", Date().timeIntervalSince(t))
                    + wrong.joined(separator: ", ")
            )
        ]
    }
}

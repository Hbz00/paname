import Metal
import Foundation
import simd

/// Scanned surfaces, objects, people and movements, read from one packed file. Without the file the game falls back to what it makes itself.
final class Scans {
    static var shared: Scans?, path: URL?
    let data: Data, base: Int, h: ScanPack
    private(set) var matBase = 0, table: Materials?
    private var texId: [Int: UInt32] = [:], geos: [String: Model] = [:]
    private let gate = NSRecursiveLock()  // vehicles and streets are made at the same time
    static func open(_ matBase: Int = 0) -> Scans? {
        if ProcessInfo.processInfo.environment["PANAME_SCANS"] == "off" { return nil }
        let l = [
            ProcessInfo.processInfo.environment["PANAME_SCANS"].map { URL(fileURLWithPath: $0) },
            Bundle.main.url(forResource: "scans", withExtension: "pack")
        ]
        for u in l {
            if let u = u, let d = try? Data(contentsOf: u, options: .alwaysMapped), let s = Scans(d) {
                path = u
                s.matBase = matBase
                return s
            }
        }
        return nil
    }
    init?(_ d: Data) {
        guard d.count > 16, d.prefix(8) == ScanPack.magic else { return nil }
        let length = d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self) }
        guard length > 0, length <= d.count - 16 else { return nil }
        let n = Int(length)
        guard let k = try? JSONDecoder().decode(ScanPack.self, from: d.subdata(in: 16..<(16 + n))) else {
            return nil
        }
        // Skinning and recovery both visit a parent before its children.
        for m in k.models {
            guard m.bones.indices.allSatisfy({ (-1..<$0).contains(m.bones[$0].parent) }) else { return nil }
        }
        guard k.materials.indices.allSatisfy({ M.count + $0 < 256 || k.materials[$0].game.flatMap(M.named) != nil }) else { return nil }
        for t in k.textures {
            guard (1...16384).contains(t.w), (1...16384).contains(t.h), t.off.count == t.len.count, !t.off.isEmpty,
                t.off.count <= 15
            else { return nil }
            for i in t.off.indices {
                let blocks = ((max(1, t.w >> i) + 3) / 4) * ((max(1, t.h >> i) + 3) / 4)
                guard t.len[i] >= blocks * 16, t.off[i] >= 0, t.off[i] <= d.count - t.len[i] else { return nil }
            }
        }
        data = d
        h = k
        base = (16 + n + ScanPack.page - 1) / ScanPack.page * ScanPack.page
    }
    private func ptr(_ o: Int, _ n: Int) -> UnsafeRawPointer? {
        guard o >= 0, n >= 0, o <= data.count - base, n <= data.count - base - o else { return nil }
        return data.withUnsafeBytes { $0.baseAddress! + base + o }
    }

    /// adds every packed texture and material, and swaps the game's own surfaces for scans where the pack names one
    /// empty once the pictures of an old pack are mended
    let mending = DispatchGroup()
    func install(_ m: Materials) {
        table = m
        // the packed tree and its leaves and bark are no longer drawn (see Trees), so their pictures stay in the file
        let idle: Set = ["plane bark", "beech spray", "tree/tree_small_02_branches", "tree/tree_small_02_trunk"],
            wanted = Set(h.materials.filter { !idle.contains($0.name) }.flatMap { [$0.alb, $0.nrm, $0.emi] }),
            torn =
                h.honest == true
                ? []
                : Set(h.materials.filter { $0.flags.contains("metalmap") && !idle.contains($0.name) }.map(\.alb)).subtracting([-1]).sorted()
        var hurt: [(Int, MTLTexture)] = []
        for (i, t) in h.textures.enumerated() where wanted.contains(i) {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: t.srgb ? .astc_4x4_srgb : .astc_4x4_ldr, width: t.w, height: t.h, mipmapped: true)
            d.mipmapLevelCount = t.off.count
            d.usage = .shaderRead
            d.storageMode = .shared
            let x = GPU.need(GPU.dev.makeTexture(descriptor: d))
            x.label = t.name
            for (l, o) in t.off.enumerated() {
                let w = max(1, t.w >> l), hh = max(1, t.h >> l)
                guard let p = ptr(o, t.len[l]) else { Startup.fail(.file("scans.pack")) }
                x.replace(region: MTLRegionMake2D(0, 0, w, hh), mipmapLevel: l, withBytes: p, bytesPerRow: (w + 3) / 4 * 16)
            }
            texId[i] = m.add(x)
            if torn.contains(i) { hurt.append((i, x)) }
        }
        // five seconds of work: done beside the rest of the loading, each picture changes places with its mended self
        mending.enter()
        DispatchQueue.global(qos: .utility).async { [self] in
            DispatchQueue.concurrentPerform(iterations: hurt.count) { q in
                let (i, x) = hurt[q], t = h.textures[i],
                    old = t.off.indices.map { l in
                        ptr(t.off[l], t.len[l]).map { Array(UnsafeRawBufferPointer(start: $0, count: t.len[l])) } ?? []
                    }, (new, n) = ScanMend.mend(old, t.w, t.h)
                if n > 0 {
                    for l in new.indices where new[l] != old[l] {
                        x.replace(
                            region: MTLRegionMake2D(0, 0, max(1, t.w >> l), max(1, t.h >> l)), mipmapLevel: l, withBytes: new[l],
                            bytesPerRow: (max(1, t.w >> l) + 3) / 4 * 16)
                    }
                }
            }
            mending.leave()
        }
        func flag(_ n: String) -> UInt32 {
            [
                "world": Materials.F.world, "ground": Materials.F.ground, "road": Materials.F.road, "paved": Materials.F.paved,
                "stone": Materials.F.stone, "cut": Materials.F.cut, "leaf": Materials.F.leaf, "skin": Materials.F.skin,
                "cloth": Materials.F.cloth, "night": Materials.F.night, "metalmap": Materials.F.metalMap
            ][n] ?? 0
        }
        func conv(_ k: ScanPack.Mat) -> GMaterial {
            GMaterial(
                alb: texId[k.alb] ?? 0, nrm: texId[k.nrm] ?? 1, emi: texId[k.emi] ?? 0,
                flags: k.flags.reduce(Materials.F.scan) { $0 | flag($1) }, scale: k.scale, rough: k.rough, metal: k.metal, nstr: k.bump,
                coat: k.coat, sss: k.sss, relief: k.relief, emis: k.emis)
        }
        for k in h.materials { m.table.append(k.game.flatMap(M.named).map { m.table[$0.rawValue] } ?? conv(k)) }
        for (g, n) in h.uses {
            guard let s = M.named(g), let k = h.materials.first(where: { $0.name == n }) else { continue }
            var c = conv(k)
            let old = m.table[s.rawValue]
            c.flags |= old.flags
            c.coat = old.coat
            if !k.flags.contains("world") && old.flags & Materials.F.world == 0 { c.scale = old.scale * k.scale }
            m.table[s.rawValue] = c
        }
        HeadMaps.install(self, m, Cast.faceMean)
        Folds.install(m)
    }
    private typealias Raw = (v: [PV], o: [UInt32], c: [UInt32], b: [UInt32], sk: [UInt8]?)
    private func geo(_ l: ScanPack.Lod) -> Geo? { raw(l).map { Geo($0.v, $0.o, $0.c, $0.b, skin: $0.sk) } }
    private func raw(_ l: ScanPack.Lod) -> Raw? {
        let ni = l.opaque + l.cut + l.blend
        guard l.vn > 0, ni > 0, let pv = ptr(l.v, l.vn * 32), let pi = ptr(l.i, ni * 4) else { return nil }
        var v = Array(UnsafeBufferPointer(start: pv.assumingMemoryBound(to: PV.self), count: l.vn))
        let ix = Array(UnsafeBufferPointer(start: pi.assumingMemoryBound(to: UInt32.self), count: ni))
        if ix.contains(where: { Int($0) >= l.vn }) { return nil }
        for i in v.indices { v[i].aux = v[i].aux & ~255 | UInt32(material(Int(v[i].aux & 255))) }
        let sk =
            l.skin >= 0
            ? ptr(l.skin, l.vn * 8).map { Array(UnsafeBufferPointer(start: $0.assumingMemoryBound(to: UInt8.self), count: l.vn * 8)) } : nil
        return (v, Array(ix[0..<l.opaque]), Array(ix[l.opaque..<(l.opaque + l.cut)]), Array(ix[(l.opaque + l.cut)...]), sk)
    }
    /// one piece of a composed object: where a scanned object goes, how it is turned and stretched
    struct Part { var name: String, at = V3(0, 0, 0), yaw: Float = 0, scale = V3(1, 1, 1) }
    /// several scanned objects joined into one, distance version by distance version
    func compose(_ parts: [Part], dist: [Float]? = nil, shadow: Float? = nil, with own: [Mesh] = []) -> Model? {
        let ms = parts.compactMap { info($0.name) }
        guard ms.count == parts.count, let a = ms.first else { return nil }
        let n = own.isEmpty ? ms.map(\.lods.count).max()! : own.count
        var out: [Geo] = []
        for k in 0..<n {
            var r: Raw =
                own.isEmpty
                ? ([], [], [], [], nil)
                : {
                    let q = own[k].raw()
                    return (q.0, q.1, q.2, q.3, nil)
                }()
            for (q, m) in zip(parts, ms) {
                guard let g = raw(m.lods[min(k, m.lods.count - 1)]) else { return nil }
                let base = UInt32(r.v.count), c = cos(q.yaw), s = sin(q.yaw)
                for var x in g.v {
                    let p = V3(x.px, x.py, x.pz) * q.scale, d = Geo.normal(x.n) / q.scale
                    x.px = c * p.x + s * p.z + q.at.x
                    x.py = p.y + q.at.y
                    x.pz = c * p.z - s * p.x + q.at.z
                    x.n = Geo.packed(V3(c * d.x + s * d.z, d.y, c * d.z - s * d.x))
                    r.v.append(x)
                }
                r.o += g.o.map { $0 + base }
                r.c += g.c.map { $0 + base }
                r.b += g.b.map { $0 + base }
            }
            if r.v.isEmpty { return nil }
            out.append(Geo(r.v, r.o, r.c, r.b))
        }
        let d = dist ?? (a.lods.dropFirst().map(\.dist) + [90])
        return Model(
            lods: out, dist: Array(d.prefix(n)) + Array(repeating: d.last ?? 90, count: max(0, n - d.count)), shadow: shadow ?? a.shadow,
            trace: out[out.count - 1])
    }
    /// rough versions of the packed objects for reflections and bounced light; people are cut into one rigid piece per limb
    var traced: [Geo] {
        h.models.compactMap { m in
            if m.name == "tree" { return nil }
            if m.bones.isEmpty {
                return model(m.name)?.trace
            } else {
                _ = figure(m.name)
                return nil
            }
        } + limbs.values.flatMap { $0.map(\.1) }
    }
    private var limbs: [String: [(Int, Geo, simd_float4x4)]] = [:]
    /// a new person: shared body, own skeleton
    func figure(_ n: String) -> Node? {
        guard let i = info(n), !i.bones.isEmpty, let m = model(n) else { return nil }
        let x = Node(geometry: m.lods[0])
        x.lods = zip(m.dist, m.lods.dropFirst()).map { ($0, $1) }
        x.rig = Rig(i.bones)
        if limbs[n] == nil {
            var part: [Int: [UInt32]] = [:]
            let l = i.lods[i.lods.count - 1], ni = l.opaque + l.cut
            if l.skin >= 0, let pv = ptr(l.v, l.vn * 32)?.assumingMemoryBound(to: PV.self),
                let ix = ptr(l.i, ni * 4)?.assumingMemoryBound(to: UInt32.self),
                let sk = ptr(l.skin, l.vn * 8)?.assumingMemoryBound(to: UInt8.self)
            {
                func top(_ v: UInt32) -> Int {
                    let q = sk + Int(v) * 8
                    var b = 0
                    for k in 1..<4 where q[4 + k] > q[4 + b] { b = k }
                    return Int(q[b])
                }
                for t in stride(from: 0, to: ni, by: 3) { part[top(ix[t]), default: []] += [ix[t], ix[t + 1], ix[t + 2]] }
                for b in part.keys.sorted(by: >) where i.bones[b].parent >= 0 && part[b]!.count < 36 {
                    part[i.bones[b].parent, default: []] += part[b]!
                    part[b] = nil
                }
                limbs[n] = part.map { b, tri in
                    var id: [UInt32: UInt32] = [:], v: [PV] = [], o: [UInt32] = []
                    for t in tri {
                        if let k = id[t] {
                            o.append(k)
                        } else {
                            let k = UInt32(v.count)
                            id[t] = k
                            o.append(k)
                            var q = pv[Int(t)]
                            q.aux = q.aux & 0xFFFF00 | UInt32(material(Int(q.aux & 255)))
                            v.append(q)
                        }
                    }
                    return (b, Geo(v, o, [], [], skin: nil), matrix_identity_float4x4)
                }
            } else {
                limbs[n] = []
            }
        }
        x.rtParts = limbs[n]!
        return x
    }
    private func material(_ k: Int) -> Int { k < h.materials.count ? h.materials[k].game.flatMap(M.named)?.rawValue ?? matBase + k : 0 }
    /// one distance version of a person, taken apart; materials in the order body, head, cut-outs
    func person(_ n: String, _ l: Int) -> (v: [PV], tri: [UInt32], sk: [(UInt32, UInt32)], mats: [Int])? {
        guard let i = info(n), !i.bones.isEmpty, let r = raw(i.lods[min(l, i.lods.count - 1)]), let sk = r.sk,
            let pv = ptr(i.lods[0].v, i.lods[0].vn * 32)?.assumingMemoryBound(to: PV.self)
        else { return nil }
        var ms = [0, 0, 0]
        for k in Set((0..<i.lods[0].vn).map { Int(pv[$0].aux & 255) }) {
            let f = h.materials[k].flags
            ms[f.contains("cut") ? 2 : (f.contains("skin") ? 1 : 0)] = material(k)
        }
        return (
            r.v, r.o + r.c,
            sk.withUnsafeBytes { b in
                (0..<r.v.count).map {
                    (b.loadUnaligned(fromByteOffset: $0 * 8, as: UInt32.self), b.loadUnaligned(fromByteOffset: $0 * 8 + 4, as: UInt32.self))
                }
            }, ms
        )
    }
    /// rigid pieces of a person for reflections and bounced light
    func limb(_ n: String) -> [(Int, Geo, simd_float4x4)] {
        if limbs[n] == nil { _ = figure(n) }
        return limbs[n] ?? []
    }
    func info(_ n: String) -> ScanPack.Mdl? { h.models.first { $0.name == n } }
    /// a scanned object with its distance versions, or nil when the pack has none
    func model(_ n: String) -> Model? {
        gate.lock()
        defer { gate.unlock() }
        if let g = geos[n] { return g }
        guard let m = info(n) else { return nil }
        var l: [Geo] = [], d: [Float] = []
        for x in m.lods {
            guard let g = geo(x) else { return nil }
            l.append(g)
            d.append(x.dist)
        }
        if l.isEmpty { return nil }
        let far = clampf(simd_distance(V3(m.lo[0], m.lo[1], m.lo[2]), V3(m.hi[0], m.hi[1], m.hi[2])) * 60, 70, 900)
        let r = Model(
            lods: l, dist: Array(d.dropFirst()) + [max(far, (d.last ?? 0) + 40)], shadow: m.shadow,
            trace: l[min(max(m.trace, 0), l.count - 1)])
        geos[n] = r
        return r
    }
    private var clips: [String: Clip] = [:]
    func clip(_ n: String) -> Clip? {
        if let c = clips[n] { return c }
        let c = read(n)
        clips[n] = c
        return c
    }
    private func read(_ n: String) -> Clip? {
        guard let c = h.clips.first(where: { $0.name == n }), c.frames > 0, c.fps > 0, let r = ptr(c.rot, c.frames * c.bones.count * 8),
            let t = ptr(c.root, c.frames * 12)
        else { return nil }
        let q = UnsafeBufferPointer(start: r.assumingMemoryBound(to: SIMD4<Int16>.self), count: c.frames * c.bones.count),
            f = UnsafeBufferPointer(start: t.assumingMemoryBound(to: Float.self), count: c.frames * 3)
        return Clip(
            name: c.name, fps: c.fps, frames: c.frames, bones: c.bones,
            rot: q.map { simd_normalize(simd_quatf(vector: V4(Float($0.x), Float($0.y), Float($0.z), Float($0.w)) / 32767)) },
            root: (0..<c.frames).map { V3(f[$0 * 3], f[$0 * 3 + 1], f[$0 * 3 + 2]) }, loop: c.loop)
    }
}
extension M {
    private static let byName = Dictionary(uniqueKeysWithValues: M.allCases.prefix(M.count).map { ("\($0)", $0) })
    static func named(_ s: String) -> M? { byName[s] }
}

/// A recorded movement: one rotation per bone per frame, and where the root was.
final class Clip {
    // base: where the hips are on average, seen from somebody who walks beside them; stands: how high the hips of whoever was recorded are when they stand
    let name: String, fps: Float, frames: Int, bones: [String], root: [V3], loop: Bool, length: Float, travel: V3,
        base: V3, stands: Float, keys: [V4]
    /// how much higher the hips are in each picture than they were recorded; the feet of the recording were meant for the lower ones
    var raised: [Float] = []
    init(name: String, fps: Float, frames: Int, bones: [String], rot: [simd_quatf], root: [V3], loop: Bool) {
        self.name = name
        self.fps = fps
        self.frames = frames
        self.bones = bones
        self.loop = loop
        stands = name.hasPrefix("m_") ? 0.8952 : 0.9194
        length = Float(max(frames - 1, 1)) / fps
        let n = bones.count
        var k = [V4](repeating: V4(0, 0, 0, 1), count: (frames + 3) * n)
        for f in 0..<(frames + 3) {
            let g = loop && frames > 2 ? (f == 0 ? frames - 2 : (f > frames ? f - frames : f - 1)) : min(max(f - 1, 0), frames - 1)
            for b in 0..<n {
                var q = rot[g * n + b].vector
                if f > 0, simd_dot(q, k[(f - 1) * n + b]) < 0 { q = -q }
                k[f * n + b] = q
            }
        }
        keys = k
        let d = (root.last ?? .zero) - (root.first ?? .zero)
        travel = V3(d.x, 0, d.z)
        (self.root, base) = Clip.even(root, travel, loop && frames > 12 && simd_length(travel) * fps > 0.5 * Float(frames))
    }
    /// how a bone was turned at one recorded moment; `keys` has one more moment in front
    func turn(_ f: Int, _ bone: Int) -> simd_quatf { simd_quatf(vector: keys[(f + 1) * bones.count + bone]) }
    /// people in front of a camera speed up and slow down a little within the piece that was cut out as one stride; repeated, that looks like a limp. The swing with every step stays, the one with every second step goes
    static func even(_ r: [V3], _ travel: V3, _ walks: Bool) -> ([V3], V3) {
        guard walks else { return (r, r.first ?? .zero) }
        let N = r.count - 1, u = simd_normalize(travel)
        var a: Float = 0, b: Float = 0, m: Float = 0, out = r
        func off(_ f: Int) -> Float { simd_dot(r[f] - r[0], u) - simd_length(travel) * Float(f) / Float(N) }
        func at(_ f: Int) -> Float { Float(f) / Float(N) * 2 * .pi }
        for f in 0..<N {
            let x = off(f) / Float(N)
            m += x
            a += 2 * x * cos(at(f))
            b += 2 * x * sin(at(f))
        }
        for f in 0...N { out[f] = r[f] - u * (a * cos(at(f)) + b * sin(at(f))) }
        return (out, r[0] + u * m)
    }
    /// one bone between two recorded moments, on a smooth curve through four of them, so that nothing jerks from one to the next
    @inline(__always) static func between(_ k: UnsafePointer<V4>, _ n: Int, _ w: V4) -> simd_quatf {
        simd_quatf(vector: simd_normalize(k[0] * w.x + k[n] * w.y + k[2 * n] * w.z + k[3 * n] * w.w))
    }
    /// ground covered per second, so that feet can match the speed of the walker
    var speed: Float { simd_length(travel) / length }
}

/// A full skeleton driven by recorded movements, blended together. Bones are matched by name, so any person can play any clip.
final class Rig {
    // held: somebody else keeps the time; share: how much of a mixture it is
    struct Layer { var clip: Clip, map: [Int], time: Float, weight: Float, target: Float, rate: Float, share: Float = 1, held = false }
    let bones: [ScanPack.Bone], t: [V3], r: [simd_quatf], inv: [simd_float4x4], parent: [Int]
    var layers: [Layer] = []
    var palette: [simd_float4x4], globals: [simd_float4x4]
    /// extra turns put on top of the recording, in the model's own axes: looking round, aiming, leaning
    var extra: [Int: simd_quatf] = [:]
    /// turns that replace the recording, bone by bone, by a weight, and a height for the whole body
    var bendQ: [simd_quatf], bendW: [Float], lift: (V3, Float) = (.zero, 0), bent = false
    /// where the head looks, as angles from the chest (left, up) and a weight; and what every part of the face does, in the resting body's own space: a turn about a point, and a shift
    var look = V4(0, 0, 0, 0), face: [(bone: Int, q: simd_quatf, c: V3, v: V3)] = []
    let pivot: [V3], bind: [simd_float4x4]
    private var neckI = -1, headI = -1, chestI = -1
    var chest: Int { chestI }
    var head: Int { headI }
    /// the recorded walk goes on at another moment, because somebody sets off again before standing still: what the arms and the trunk were doing fades, instead of being somewhere else at once. The legs have their own way of doing that
    var leap = false
    private var prev: [simd_quatf] = [], gone: [simd_quatf] = [], left: Float = 0
    private let above: [Int]
    init(_ b: [ScanPack.Bone]) {
        var up = [Int]()
        for i in b.indices {
            var j = i
            while j >= 0 && b[j].name != "Bip01 Spine1" { j = b[j].parent }
            if j >= 0 { up.append(i) }
        }
        above = up
        bones = b
        t = b.map { V3($0.t[0], $0.t[1], $0.t[2]) }
        r = b.map { simd_quatf(ix: $0.r[0], iy: $0.r[1], iz: $0.r[2], r: $0.r[3]) }
        parent = b.map(\.parent)
        inv = b.map { k in
            simd_float4x4(
                V4(k.inv[0], k.inv[1], k.inv[2], k.inv[3]), V4(k.inv[4], k.inv[5], k.inv[6], k.inv[7]),
                V4(k.inv[8], k.inv[9], k.inv[10], k.inv[11]), V4(k.inv[12], k.inv[13], k.inv[14], k.inv[15]))
        }
        bind = inv.map { simd_inverse($0) }
        pivot = bind.map { V3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }
        bendQ = Array(repeating: simd_quatf(angle: 0, axis: V3(0, 1, 0)), count: b.count)
        bendW = Array(repeating: 0, count: b.count)
        palette = Array(repeating: matrix_identity_float4x4, count: b.count)
        globals = palette
        neckI = index("Bip01 Neck") ?? -1
        headI = index("Bip01 Head") ?? -1
        chestI = index("Bip01 Spine2") ?? -1
        solve()
    }
    func index(_ n: String) -> Int? { bones.firstIndex { $0.name == n } }
    /// fades to a clip; asking again for the one already playing changes nothing
    func play(_ c: Clip, fade: Float = 0.25, from: Float? = nil) {
        for i in layers.indices {
            layers[i].target = layers[i].clip === c ? 1 : 0
            layers[i].rate = 1 / max(fade, 0.01)
        }
        if let i = layers.firstIndex(where: { $0.clip === c }) {
            layers[i].held = false
            layers[i].share = 1
            return
        }
        // loops keep step while they cross-fade
        let ph = from ?? layers.last.map { $0.clip.loop && c.loop ? $0.time / $0.clip.length * c.length : 0 } ?? 0
        add(c, time: ph, weight: layers.isEmpty ? 1 : 0, share: 1, rate: 1 / max(fade, 0.01))
        layers[layers.count - 1].held = false
    }
    func add(_ c: Clip, time: Float, weight: Float, share: Float, rate: Float) {
        let ix = Dictionary(c.bones.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        layers.append(
            Layer(
                clip: c, map: bones.map { ix[$0.name] ?? -1 }, time: time, weight: weight, target: 1, rate: rate, share: share, held: true))
        if layers.count > 7 { layers.removeFirst() }
    }
    /// `rate` stretches time, so that a recorded walk covers ground exactly as fast as the person does
    func advance(_ dt: Float, rate: Float = 1) {
        pose(dt, rate: rate)
        solve()
    }
    func pose(_ dt: Float, rate: Float = 1) {
        left = dt > 0.2 ? 0 : max(0, left - dt / 0.30)
        for i in layers.indices {
            let l = layers[i].clip.length
            if !layers[i].held || layers[i].target == 0 { layers[i].time += dt * rate }
            if layers[i].clip.loop {
                layers[i].time = layers[i].time.truncatingRemainder(dividingBy: l)
                if layers[i].time < 0 { layers[i].time += l }
            } else {
                layers[i].time = clampf(layers[i].time, 0, l)
            }
            let d = layers[i].target - layers[i].weight
            layers[i].weight += clampf(d, -dt * layers[i].rate, dt * layers[i].rate)
        }
        layers.removeAll { $0.target == 0 && $0.weight <= 0.001 }
    }
    func solve() {
        var lr = r, lt = t, tot: Float = 0
        for l in layers where l.weight * l.share > 0.002 {
            let part = l.weight * l.share
            tot += part
            let k = part / tot, f = l.time * l.clip.fps, a = max(0, min(Int(f), l.clip.frames - 2)), b = min(a + 1, l.clip.frames - 1),
                u = f - Float(a), n = l.clip.bones.count, u2 = u * u, u3 = u2 * u,
                w = V4(-0.5 * u3 + u2 - 0.5 * u, 1.5 * u3 - 2.5 * u2 + 1, -1.5 * u3 + 2 * u2 + 0.5 * u, 0.5 * u3 - 0.5 * u2)
            l.clip.keys.withUnsafeBufferPointer { K in
                for i in bones.indices where l.map[i] >= 0 {
                    let q = Clip.between(K.baseAddress! + a * n + l.map[i], n, w)
                    lr[i] = k >= 1 ? q : simd_slerp(lr[i], q, k)
                }
            }
            // height comes from the recording, scaled to this person's legs; ground covered is left to the game
            if let y0 = l.clip.root.first?.y, y0 > 0.2 {
                let y = mix(l.clip.root[a].y, l.clip.root[b].y, u) * (y0 > t[0].y * 0.8 ? t[0].y / l.clip.stands : 1)
                lt[0].y = k >= 1 ? y : mix(lt[0].y, y, k)
                let d = l.clip.root[a] + (l.clip.root[b] - l.clip.root[a]) * u - l.clip.base - l.clip.travel * (l.time / l.clip.length)
                let s = V3(t[0].x + d.x, lt[0].y, t[0].z + d.z)
                lt[0] = k >= 1 ? s : mix3(lt[0], s, k)
            }
        }
        if bent && lift.1 > 0 { lt[0] = mix3(lt[0], lift.0, lift.1) }
        if leap {
            leap = false
            if prev.count == lr.count {
                gone = lr
                for i in above { gone[i] = simd_normalize(prev[i] * lr[i].inverse) }
                left = 1
            }
        }
        if left > 0 {
            let k = left * left * (3 - 2 * left)
            for i in above { lr[i] = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), gone[i], k) * lr[i] }
        }
        prev = lr
        for i in bones.indices {
            var m = simd_float4x4(lr[i])
            m.columns.3 = V4(lt[i], 1)
            if parent[i] >= 0 { m = globals[parent[i]] * m }
            if bent && bendW[i] > 0 {
                let c = m.columns.3
                m = simd_float4x4(simd_slerp(simd_normalize(simd_quatf(m)), bendQ[i], bendW[i]))
                m.columns.3 = c
            }
            if let e = extra[i] {
                let c = m.columns.3
                m = simd_float4x4(e) * m
                m.columns.3 = c
            }
            if look.z > 0.002 && (i == neckI || i == headI) && chestI >= 0 {
                let P = m * inv[i], f = simd_normalize(V3(P.columns.2.x, P.columns.2.y, P.columns.2.z)), T = palette[chestI],
                    cy = cos(look.y), d4 = T * V4(sin(look.x) * cy, sin(look.y), cos(look.x) * cy, 0),
                    d = simd_normalize(V3(d4.x, d4.y, d4.z)), c = m.columns.3
                let q = simd_slerp(simd_quatf(angle: 0, axis: V3(0, 1, 0)), simd_quatf(from: f, to: d), look.z * (i == neckI ? 0.38 : 0.86))
                m = simd_float4x4(q) * m
                m.columns.3 = c
            }
            globals[i] = m
            palette[i] = m * inv[i]
        }
        solveFace()
    }
    func solveFace() {
        for f in face {
            var T = simd_float4x4(f.q)
            T.columns.3 = V4(f.c - f.q.act(f.c) + f.v, 1)
            palette[f.bone] = palette[parent[f.bone]] * T
        }
    }
}

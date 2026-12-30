import Foundation
import simd

/// Reads .gltf and .glb: meshes, materials, skins and movements. Files are treated as untrusted: every range is checked.
struct GLTF {
    typealias J = [String: Any]
    let root: J, dir: URL; var bin: [Data] = []
    init(_ u: URL) throws {
        let d = try Data(contentsOf: u, options: .alwaysMapped); dir = u.deletingLastPathComponent(); var js = d, own: Data?
        if d.count > 20, d.prefix(4) == Data("glTF".utf8) {
            var o = 12; while o + 8 <= d.count { let n = Int(d.u32(o)), t = d.u32(o + 4); guard o + 8 + n <= d.count else { throw Fail("cut short: \(u.lastPathComponent)") }; let b = d.subdata(in: (d.startIndex + o + 8)..<(d.startIndex + o + 8 + n)); if t == 0x4E4F534A { js = b } else if t == 0x004E4942 { own = b }; o += 8 + (n + 3) / 4 * 4 } }
        guard let r = try JSONSerialization.jsonObject(with: js) as? J else { throw Fail("not glTF") }; root = r
        for b in root["buffers"] as? [J] ?? [] { if let s = b["uri"] as? String { bin.append(try GLTF.fetch(s, dir)) } else if let o = own { bin.append(o) } else { throw Fail("missing buffer") } }
    }
    static func file(_ s: String, _ dir: URL) throws -> URL { let n = (s.removingPercentEncoding ?? s).replacingOccurrences(of: "\\", with: "/"), u = dir.appendingPathComponent(n), root = dir.resolvingSymlinksInPath().path
        guard !n.hasPrefix("/"), !n.split(separator: "/").contains(".."), !FileManager.default.fileExists(atPath: u.path) || u.resolvingSymlinksInPath().path.hasPrefix(root + "/") else { throw Fail("refusing path outside the folder: \(s)") }; return u }
    static func fetch(_ s: String, _ dir: URL) throws -> Data { if s.hasPrefix("data:"), let c = s.firstIndex(of: ","), let d = Data(base64Encoded: String(s[s.index(after: c)...])) { return d }; return try Data(contentsOf: try file(s, dir), options: .alwaysMapped) }
    func arr(_ k: String) -> [J] { root[k] as? [J] ?? [] }
    func view(_ i: Int) throws -> (Data, Int, Int, Int) { let v = arr("bufferViews"); guard i >= 0, i < v.count, let b = v[i]["buffer"] as? Int, b < bin.count else { throw Fail("bad view") }; let o = v[i]["byteOffset"] as? Int ?? 0, n = v[i]["byteLength"] as? Int ?? 0; guard o >= 0, n >= 0, o + n <= bin[b].count else { throw Fail("view out of range") }; return (bin[b], o, n, v[i]["byteStride"] as? Int ?? 0) }
    /// any accessor as floats, `n` per element
    func floats(_ a: Int) throws -> (v: [Float], n: Int) {
        let l = arr("accessors"); guard a >= 0, a < l.count else { throw Fail("bad accessor") }; let x = l[a], cnt = x["count"] as? Int ?? 0, n = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16][x["type"] as? String ?? ""] ?? 1, ct = x["componentType"] as? Int ?? 5126, nm = x["normalized"] as? Bool ?? false
        guard cnt >= 0, cnt < 60_000_000 else { throw Fail("too many elements") }; if x["sparse"] != nil { throw Fail("sparse accessors are not supported") }
        var out = [Float](repeating: 0, count: cnt * n); guard let bv = x["bufferView"] as? Int else { return (out, n) }
        let (d, vo, vl, st) = try view(bv), sz = [5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4][ct] ?? 4, step = st > 0 ? st : sz * n, o = x["byteOffset"] as? Int ?? 0
        guard cnt == 0 || o + (cnt - 1) * step + sz * n <= vl else { throw Fail("accessor out of range") }
        d.withUnsafeBytes { b in let q = b.baseAddress! + vo + o
            for i in 0..<cnt { for k in 0..<n { let p = q + i * step + k * sz; var f: Float
                switch ct { case 5126: f = p.loadUnaligned(as: Float.self); case 5125: f = Float(p.loadUnaligned(as: UInt32.self)); case 5123: f = Float(p.loadUnaligned(as: UInt16.self)); if nm { f /= 65535 }; case 5122: f = Float(p.loadUnaligned(as: Int16.self)); if nm { f = max(f / 32767, -1) }; case 5121: f = Float(p.load(as: UInt8.self)); if nm { f /= 255 }; default: f = Float(p.load(as: Int8.self)); if nm { f = max(f / 127, -1) } }
                out[i * n + k] = f.isFinite ? f : 0 } } }
        return (out, n) }
    func indices(_ a: Int) throws -> [UInt32] { let x = arr("accessors")[a]; if x["componentType"] as? Int == 5125, let bv = x["bufferView"] as? Int { let (d, vo, vl, _) = try view(bv), o = x["byteOffset"] as? Int ?? 0, n = x["count"] as? Int ?? 0; guard o + n * 4 <= vl else { throw Fail("indices out of range") }; return d.withUnsafeBytes { b in (0..<n).map { b.loadUnaligned(fromByteOffset: vo + o + $0 * 4, as: UInt32.self) } } }; return try floats(a).v.map { UInt32($0) } }
    func pic(_ t: Any?, _ ch: Int = 0) throws -> Pic? {
        guard let i = (t as? J)?["index"] as? Int, i < arr("textures").count else { return nil }; let x = arr("textures")[i]; guard let s = x["source"] as? Int ?? ((x["extensions"] as? J)?["EXT_texture_webp"] as? J)?["source"] as? Int, s < arr("images").count else { return nil }; let im = arr("images")[s]
        if let u = im["uri"] as? String { if u.hasPrefix("data:") { return Pic(url: nil, data: try GLTF.fetch(u, dir), ch: ch) }; return Pic(url: try GLTF.file(u, dir), data: nil, ch: ch) }
        if let b = im["bufferView"] as? Int { let (d, o, n, _) = try view(b); return Pic(url: nil, data: d.subdata(in: (d.startIndex + o)..<(d.startIndex + o + n)), ch: ch) }; return nil }
    func vec(_ a: Any?, _ d: [Float]) -> [Float] { (a as? [Any])?.compactMap { ($0 as? NSNumber)?.floatValue } ?? d }
    func num(_ a: Any?, _ d: Float) -> Float { (a as? NSNumber)?.floatValue ?? d }

    func model(part: [String]? = nil, skip: [String] = []) throws -> IModel {
        var o = IModel()
        for m in arr("materials") { var k = IMat(); k.name = m["name"] as? String ?? "material \(o.mats.count)"; let p = m["pbrMetallicRoughness"] as? J ?? [:], e = m["extensions"] as? J ?? [:]
            k.color = try pic(p["baseColorTexture"]); k.rough = try pic(p["metallicRoughnessTexture"], 1); k.metal = try pic(p["metallicRoughnessTexture"], 2); k.normal = try pic(m["normalTexture"]); k.occ = try pic(m["occlusionTexture"], 0); k.emissive = try pic(m["emissiveTexture"])
            let f = vec(p["baseColorFactor"], [1, 1, 1, 1]); if f.count == 4 { k.tint = V4(f[0], f[1], f[2], f[3]) }; k.roughness = num(p["roughnessFactor"], 1); k.metallic = num(p["metallicFactor"], 1)
            let am = m["alphaMode"] as? String ?? "OPAQUE"; k.cut = am == "MASK"; k.blend = am == "BLEND" || (e["KHR_materials_transmission"] as? J).map { num($0["transmissionFactor"], 0) > 0.3 } ?? false; k.coat = num((e["KHR_materials_clearcoat"] as? J)?["clearcoatFactor"], 0); k.twoSided = m["doubleSided"] as? Bool ?? false; o.mats.append(k) }
        if o.mats.isEmpty { o.mats = [IMat()] }
        let nodes = arr("nodes"); var parent = [Int](repeating: -1, count: nodes.count); for (i, n) in nodes.enumerated() { for c in n["children"] as? [Int] ?? [] where c < nodes.count { parent[c] = i } }
        func local(_ n: J) -> simd_float4x4 { if let m = n["matrix"] { let v = vec(m, []); if v.count == 16 { return simd_float4x4(V4(v[0], v[1], v[2], v[3]), V4(v[4], v[5], v[6], v[7]), V4(v[8], v[9], v[10], v[11]), V4(v[12], v[13], v[14], v[15])) } }
            let t = vec(n["translation"], [0, 0, 0]), r = vec(n["rotation"], [0, 0, 0, 1]), s = vec(n["scale"], [1, 1, 1]); return mat4(V3(t[0], t[1], t[2]), simd_quatf(ix: r[0], iy: r[1], iz: r[2], r: r[3]), V3(s[0], s[1], s[2])) }
        var glob = [simd_float4x4?](repeating: nil, count: nodes.count); func world(_ i: Int, _ depth: Int = 0) -> simd_float4x4 { if let g = glob[i] { return g }; let l = local(nodes[i]), g = parent[i] < 0 || depth > 200 ? l : world(parent[i], depth + 1) * l; glob[i] = g; return g }
        var jointOf: [Int: Int] = [:]
        if let sk = arr("skins").first, let js = sk["joints"] as? [Int] { let ib = try (sk["inverseBindMatrices"] as? Int).map { try floats($0).v } ?? []
            var up: [Int] = [], seen = Set(js); for j in js { var q = parent[j]; while q >= 0, !seen.contains(q) { up.append(q); seen.insert(q); q = parent[q] } }      // plain nodes above the skeleton still carry transforms
            var order: [Int] = []; func add(_ i: Int) { if order.contains(i) { return }; if parent[i] >= 0, seen.contains(parent[i]) { add(parent[i]) }; order.append(i) }; for i in up + js { add(i) }
            for i in order { jointOf[i] = o.bones.count; let (t, r, s) = unscaled(local(nodes[i])); var inv = simd_inverse(world(i)); if let k = js.firstIndex(of: i), ib.count >= k * 16 + 16 { let v = Array(ib[(k * 16)..<(k * 16 + 16)]); inv = simd_float4x4(V4(v[0], v[1], v[2], v[3]), V4(v[4], v[5], v[6], v[7]), V4(v[8], v[9], v[10], v[11]), V4(v[12], v[13], v[14], v[15])) }
                o.bones.append(IBone(name: nodes[i]["name"] as? String ?? "bone \(i)", parent: parent[i] >= 0 ? (jointOf[parent[i]] ?? -1) : -1, t: t, r: r, s: s, inv: inv)) } }
        for (ni, n) in nodes.enumerated() { guard let mi = n["mesh"] as? Int, mi < arr("meshes").count else { continue }; var line: [String] = [], q = ni; while q >= 0, line.count < 200 { line.append(nodes[q]["name"] as? String ?? ""); q = parent[q] }; if let k = part, !line.contains(where: { k.contains($0) }) { continue }; if skip.contains(where: { s in line.contains { $0.contains(s) } }) { continue }       // a part is a named node with everything below it
            let skin = (n["skin"] as? Int).flatMap { i in i < arr("skins").count ? arr("skins")[i]["joints"] as? [Int] : nil }, g = skin != nil ? matrix_identity_float4x4 : world(ni), nt = simd_transpose(simd_inverse(upper(g))), flip = simd_determinant(upper(g)) < 0
            for pr in arr("meshes")[mi]["primitives"] as? [J] ?? [] { let at = pr["attributes"] as? [String: Int] ?? [:]; guard pr["mode"] as? Int ?? 4 == 4, let pa = at["POSITION"] else { continue }; if (pr["extensions"] as? J)?["KHR_draco_mesh_compression"] != nil { throw Fail("compressed meshes are not supported") }
                let base = UInt32(o.mesh.p.count), P = try floats(pa).v, cnt = P.count / 3; let N = try at["NORMAL"].map { try floats($0).v }, T = try at["TEXCOORD_0"].map { try floats($0).v }, C = try at["COLOR_0"].map { try floats($0) }, JJ = try at["JOINTS_0"].map { try floats($0).v }, W = try at["WEIGHTS_0"].map { try floats($0).v }
                for i in 0..<cnt { o.mesh.p.append(xform(g, V3(P[i * 3], P[i * 3 + 1], P[i * 3 + 2]))); o.mesh.n.append(N != nil && N!.count >= i * 3 + 3 ? simd_normalize(nt * V3(N![i * 3], N![i * 3 + 1], N![i * 3 + 2]) + V3(0, 1e-9, 0)) : V3(0, 0, 0)); o.mesh.t.append(T != nil && T!.count >= i * 2 + 2 ? V2(T![i * 2], T![i * 2 + 1]) : V2(0, 0))
                    o.mesh.c.append(C != nil && C!.v.count >= i * C!.n + 3 ? V3(C!.v[i * C!.n], C!.v[i * C!.n + 1], C!.v[i * C!.n + 2]) : V3(1, 1, 1))
                    if let sk = skin, let a = JJ, let w = W, a.count >= i * 4 + 4, w.count >= i * 4 + 4 { var q = SIMD4<UInt16>(), u = V4(0, 0, 0, 0); for k in 0..<4 { let b = Int(a[i * 4 + k]); q[k] = UInt16(b < sk.count ? jointOf[sk[b]] ?? 0 : 0); u[k] = w[i * 4 + k] }; o.mesh.j.append(q); o.mesh.w.append(u) } else if !o.bones.isEmpty { o.mesh.j.append(SIMD4(UInt16(jointOf[ni] ?? 0), 0, 0, 0)); o.mesh.w.append(V4(1, 0, 0, 0)) } }
                var ix = try (pr["indices"] as? Int).map { try indices($0) } ?? (0..<UInt32(cnt)).map { $0 }; ix.removeLast(ix.count % 3); if ix.contains(where: { Int($0) >= cnt }) { throw Fail("index out of range") }
                if flip { for t in stride(from: 0, to: ix.count, by: 3) { ix.swapAt(t + 1, t + 2) } }; o.mesh.idx += ix.map { $0 + base }; o.mesh.mat += [Int](repeating: min(pr["material"] as? Int ?? 0, o.mats.count - 1), count: ix.count / 3) } }
        if !o.bones.isEmpty { for a in arr("animations") { o.clips.append(try clip(a, o.bones, jointOf)) } }
        o.mesh.fixNormals(); return o }

    func clip(_ a: J, _ bones: [IBone], _ jointOf: [Int: Int]) throws -> IClip {
        let sm = a["samplers"] as? [J] ?? [], fps: Float = 30; var end: Float = 0, rk: [Int: ([Float], [Float])] = [:], tk: [Int: ([Float], [Float])] = [:]
        for c in a["channels"] as? [J] ?? [] { guard let t = c["target"] as? J, let n = t["node"] as? Int, let j = jointOf[n], let s = c["sampler"] as? Int, s < sm.count, let ia = sm[s]["input"] as? Int, let oa = sm[s]["output"] as? Int, sm[s]["interpolation"] as? String != "CUBICSPLINE" else { continue }
            let I = try floats(ia).v, O = try floats(oa).v; if I.isEmpty { continue }; end = max(end, I.last!); if t["path"] as? String == "rotation" { rk[j] = (I, O) } else if t["path"] as? String == "translation" { tk[j] = (I, O) } }
        let fr = max(2, Int((end * fps).rounded()) + 1); guard fr < 40000 else { throw Fail("movement too long") }
        func at(_ k: [Float], _ t: Float) -> (Int, Int, Float) { var lo = 0, hi = k.count - 1; if t <= k[0] { return (0, 0, 0) }; if t >= k[hi] { return (hi, hi, 0) }; while hi - lo > 1 { let m = (lo + hi) / 2; if k[m] <= t { lo = m } else { hi = m } }; return (lo, hi, (t - k[lo]) / max(k[hi] - k[lo], 1e-9)) }
        var rot: [[simd_quatf]] = []; for (j, b) in bones.enumerated() { if let (I, O) = rk[j], O.count >= I.count * 4 { rot.append((0..<fr).map { f in let (x, y, u) = at(I, Float(f) / fps); func q(_ i: Int) -> simd_quatf { simd_normalize(simd_quatf(ix: O[i * 4], iy: O[i * 4 + 1], iz: O[i * 4 + 2], r: O[i * 4 + 3])) }; return simd_slerp(q(x), q(y), u) }) } else { rot.append(Array(repeating: b.r, count: fr)) } }
        let r0 = tk.keys.min() ?? 0; let root: [V3] = (0..<fr).map { f in if let (I, O) = tk[r0], O.count >= I.count * 3 { let (x, y, u) = at(I, Float(f) / fps); func q(_ i: Int) -> V3 { V3(O[i * 3], O[i * 3 + 1], O[i * 3 + 2]) }; return q(x) + (q(y) - q(x)) * u }; return bones[r0].t }
        return IClip(name: a["name"] as? String ?? "clip", fps: fps, bones: bones.map(\.name), rot: rot, root: root) }
}
extension Data { func u32(_ o: Int) -> UInt32 { withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) } } }
extension IMesh {
    /// normals where a file has none: area weighted, shared by position
    mutating func fixNormals() { guard n.contains(where: { simd_length_squared($0) < 0.1 }) else { return }; var acc: [V3: V3] = [:]; for t in stride(from: 0, to: idx.count, by: 3) { let a = p[Int(idx[t])], b = p[Int(idx[t + 1])], c = p[Int(idx[t + 2])], k = simd_cross(b - a, c - a); acc[a, default: .zero] += k; acc[b, default: .zero] += k; acc[c, default: .zero] += k }
        for i in n.indices where simd_length_squared(n[i]) < 0.1 { let k = acc[p[i]] ?? .zero; n[i] = simd_length_squared(k) > 1e-20 ? simd_normalize(k) : V3(0, 1, 0) } }
}

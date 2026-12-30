import Foundation
import Compression
import simd

/// Reads binary .fbx: meshes, materials, skins and recorded movements.
final class FBX {
    enum Prop { case i(Int64), d(Double), s(Data), ints([Int64]), dbls([Double]), none
        var int: Int64 { if case .i(let v) = self { return v }; if case .d(let v) = self { return Int64(v) }; return 0 }
        var dbl: Double { if case .d(let v) = self { return v }; if case .i(let v) = self { return Double(v) }; return 0 }
        var str: String { if case .s(let v) = self { return String(decoding: v.prefix { $0 != 0 }, as: UTF8.self) }; return "" }
        var da: [Double] { if case .dbls(let v) = self { return v }; if case .ints(let v) = self { return v.map(Double.init) }; return [] }
        var ia: [Int64] { if case .ints(let v) = self { return v }; return [] } }
    struct Nd { var name: String, props: [Prop] = [], kids: [Nd] = []
        subscript(_ n: String) -> Nd? { kids.first { $0.name == n } }
        func all(_ n: String) -> [Nd] { kids.filter { $0.name == n } }
        var id: Int64 { props.first?.int ?? 0 }; var type: String { props.count > 2 ? props[2].str : "" }; var title: String { props.count > 1 ? props[1].str : "" }
        /// Properties70 values by name
        func values(_ k: String) -> [Double]? { guard let p = self["Properties70"]?.kids.first(where: { $0.props.first?.str == k }), p.props.count > 4 else { return nil }; return p.props[4...].map(\.dbl) }
        func vec(_ k: String, _ d: SIMD3<Double>) -> SIMD3<Double> { if let v = values(k), v.count >= 3 { return SIMD3(v[0], v[1], v[2]) }; return d } }
    let d: Data, dir: URL, ver: UInt32; var top: [Nd] = []
    init(_ u: URL) throws {
        d = try Data(contentsOf: u); dir = u.deletingLastPathComponent(); guard d.count > 27, d.prefix(18) == Data("Kaydara FBX Binary".utf8) else { throw Fail("not a binary FBX: \(u.lastPathComponent)") }; ver = d.u32(23)
        var o = 27; while o < d.count - 13 { guard let n = try node(&o, 0) else { break }; top.append(n) } }
    private func rd<T>(_ o: Int, _ t: T.Type) throws -> T { guard o >= 0, o + MemoryLayout<T>.size <= d.count else { throw Fail("cut short") }; return d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: T.self) } }
    private func node(_ o: inout Int, _ depth: Int) throws -> Nd? {
        guard depth < 64 else { throw Fail("too deep") }; let end: Int, np: Int
        if ver >= 7500 { end = Int(try rd(o, UInt64.self)); np = Int(try rd(o + 8, UInt64.self)); o += 24 } else { end = Int(try rd(o, UInt32.self)); np = Int(try rd(o + 4, UInt32.self)); o += 12 }
        let nl = Int(try rd(o, UInt8.self)); o += 1; if end == 0 { o += nl; return nil }; guard end <= d.count, end > o, o + nl <= end, np < 10_000_000 else { throw Fail("damaged file") }
        var n = Nd(name: String(decoding: d[(o)..<(o + nl)], as: UTF8.self)); o += nl; for _ in 0..<np { n.props.append(try prop(&o)) }
        while o < end { guard let k = try node(&o, depth + 1) else { break }; n.kids.append(k) }; o = end; return n }
    private func prop(_ o: inout Int) throws -> Prop {
        let t = try rd(o, UInt8.self); o += 1
        switch t { case 89: defer { o += 2 }; return .i(Int64(try rd(o, Int16.self))); case 67, 66: defer { o += 1 }; return .i(Int64(try rd(o, UInt8.self))); case 73: defer { o += 4 }; return .i(Int64(try rd(o, Int32.self))); case 70: defer { o += 4 }; return .d(Double(try rd(o, Float.self))); case 68: defer { o += 8 }; return .d(try rd(o, Double.self)); case 76: defer { o += 8 }; return .i(try rd(o, Int64.self))
        case 83, 82: let n = Int(try rd(o, UInt32.self)); guard o + 4 + n <= d.count else { throw Fail("cut short") }; defer { o += 4 + n }; return .s(d.subdata(in: (o + 4)..<(o + 4 + n)))
        case 102, 100, 108, 105, 98, 99:
            let cnt = Int(try rd(o, UInt32.self)), enc = try rd(o + 4, UInt32.self), cl = Int(try rd(o + 8, UInt32.self)), sz = [102: 4, 100: 8, 108: 8, 105: 4, 98: 1, 99: 1][Int(t)]!, want = cnt * sz; o += 12; guard o + cl <= d.count, want < 400_000_000 else { throw Fail("array too big") }; defer { o += cl }
            var raw = d.subdata(in: o..<(o + cl)); if enc == 1 { guard cl > 2 else { return .none }; var out = Data(count: max(want, 1)); let got = out.withUnsafeMutableBytes { a in raw.withUnsafeBytes { b in compression_decode_buffer(a.baseAddress!.assumingMemoryBound(to: UInt8.self), want, b.baseAddress!.assumingMemoryBound(to: UInt8.self) + 2, cl - 2, nil, COMPRESSION_ZLIB) } }; guard got == want else { throw Fail("damaged array") }; raw = out }
            guard raw.count >= want else { throw Fail("cut short") }
            return raw.withUnsafeBytes { b in switch t { case 102: return .dbls((0..<cnt).map { Double(b.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self)) }); case 100: return .dbls((0..<cnt).map { b.loadUnaligned(fromByteOffset: $0 * 8, as: Double.self) }); case 108: return .ints((0..<cnt).map { b.loadUnaligned(fromByteOffset: $0 * 8, as: Int64.self) }); case 105: return .ints((0..<cnt).map { Int64(b.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self)) }); default: return .ints((0..<cnt).map { Int64(b[$0]) }) } }
        default: throw Fail("unknown value type \(t)") } }

    // MARK: scene
    typealias D3 = SIMD3<Double>; typealias D4 = simd_double4x4
    private static func euler(_ e: D3, _ order: Int) -> D4 { let r = e * .pi / 180, x = simd_double4x4(simd_quatd(angle: r.x, axis: D3(1, 0, 0))), y = simd_double4x4(simd_quatd(angle: r.y, axis: D3(0, 1, 0))), z = simd_double4x4(simd_quatd(angle: r.z, axis: D3(0, 0, 1)))
        switch order { case 1: return y * z * x; case 2: return x * z * y; case 3: return z * x * y; case 4: return y * x * z; case 5: return x * y * z; default: return z * y * x } }      // xyz means x first
    private static func tr(_ v: D3) -> D4 { var m = matrix_identity_double4x4; m.columns.3 = SIMD4(v, 1); return m }
    private static func sc(_ v: D3) -> D4 { simd_double4x4(diagonal: SIMD4(v, 1)) }
    struct Mdl { var nd: Nd, parent: Int64 = 0, order = 0, pre = D3(), post = D3(), rp = D3(), ro = D3(), sp = D3(), so = D3(), t = D3(), r = D3(), s = D3(1, 1, 1)
        init(_ n: Nd) { nd = n; order = Int(n.values("RotationOrder")?.first ?? 0); pre = n.vec("PreRotation", D3()); post = n.vec("PostRotation", D3()); rp = n.vec("RotationPivot", D3()); ro = n.vec("RotationOffset", D3()); sp = n.vec("ScalingPivot", D3()); so = n.vec("ScalingOffset", D3()); t = n.vec("Lcl Translation", D3()); r = n.vec("Lcl Rotation", D3()); s = n.vec("Lcl Scaling", D3(1, 1, 1)) }
        func local(_ t: D3, _ r: D3, _ s: D3) -> D4 { let a: D4 = FBX.tr(t + ro + rp) * FBX.euler(pre, 0); let b: D4 = FBX.euler(r, order) * simd_inverse(FBX.euler(post, 0)); let c: D4 = FBX.tr(so + sp - rp) * FBX.sc(s); let ab: D4 = a * b; return ab * c * FBX.tr(-sp) } }
    private static func rigid(_ m: D4, _ k: Double) -> simd_float4x4 { var u = [m.columns.0, m.columns.1, m.columns.2].map { D3($0.x, $0.y, $0.z) }; for i in 0..<3 { u[i] /= max(simd_length(u[i]), 1e-12) }; if simd_dot(simd_cross(u[0], u[1]), u[2]) < 0 { u[2] = -u[2] }; let t = m.columns.3 * k
        return simd_float4x4(V4(V3(u[0]), 0), V4(V3(u[1]), 0), V4(V3(u[2]), 0), V4(Float(t.x), Float(t.y), Float(t.z), 1)) }

    func model(skip: [String] = []) throws -> IModel {
        guard let objs = top.first(where: { $0.name == "Objects" }) else { throw Fail("no objects") }; let gs = top.first { $0.name == "GlobalSettings" }; var o = IModel()
        let unit = (gs?.values("UnitScaleFactor")?.first ?? 1) * 0.01, up = Int(gs?.values("UpAxis")?.first ?? 1), upS = gs?.values("UpAxisSign")?.first ?? 1, fr = Int(gs?.values("FrontAxis")?.first ?? 2), frS = gs?.values("FrontAxisSign")?.first ?? 1, co = Int(gs?.values("CoordAxis")?.first ?? 0), coS = gs?.values("CoordAxisSign")?.first ?? 1
        var ax = simd_double4x4(0); ax[3][3] = 1; if Set([up, fr, co]) == [0, 1, 2] { ax[co][0] = coS; ax[up][1] = upS; ax[fr][2] = frS; if simd_determinant(ax) < 0 { ax[fr][2] = -frS } } else { ax = matrix_identity_double4x4 }
        var mdl: [Int64: Mdl] = [:], ord: [Int64] = [], geo: [Int64: Nd] = [:], mat: [Int64: Nd] = [:], tex: [Int64: Nd] = [:], skin: Set<Int64> = [], clus: [Int64: Nd] = [:], cnode: Set<Int64> = [], curve: [Int64: Nd] = [:]
        for n in objs.kids { switch n.name { case "Model": mdl[n.id] = Mdl(n); ord.append(n.id); case "Geometry": if n["Vertices"] != nil, n.type == "Mesh" { geo[n.id] = n }; case "Material": mat[n.id] = n; case "Texture": tex[n.id] = n; case "Deformer": if n.type == "Skin" { skin.insert(n.id) } else if n.type == "Cluster" { clus[n.id] = n }; case "AnimationCurveNode": cnode.insert(n.id); case "AnimationCurve": curve[n.id] = n; default: break } }
        var geoOf: [Int64: Int64] = [:], matsOf: [Int64: [Int64]] = [:], skinOf: [Int64: Int64] = [:], clOf: [Int64: [Int64]] = [:], boneOf: [Int64: Int64] = [:], texOf: [Int64: [(String, Int64)]] = [:], nodeCurves: [Int64: [(Int, Int64)]] = [:], animOf: [Int64: [(String, Int64)]] = [:]
        for c in top.first(where: { $0.name == "Connections" })?.kids ?? [] where c.props.count >= 3 { let a = c.props[1].int, b = c.props[2].int, p = c.props.count > 3 ? c.props[3].str : ""
            if mdl[a] != nil, mdl[b] != nil { mdl[a]!.parent = b } else if geo[a] != nil, mdl[b] != nil { geoOf[b] = a } else if mat[a] != nil, mdl[b] != nil { matsOf[b, default: []].append(a) } else if skin.contains(a), geo[b] != nil { skinOf[b] = a } else if clus[a] != nil, skin.contains(b) { clOf[b, default: []].append(a) } else if mdl[a] != nil, clus[b] != nil { boneOf[b] = a } else if tex[a] != nil, mat[b] != nil { texOf[b, default: []].append((p, a)) }
            else if curve[a] != nil, cnode.contains(b) { nodeCurves[b, default: []].append((p.hasSuffix("X") ? 0 : p.hasSuffix("Y") ? 1 : 2, a)) } else if cnode.contains(a), mdl[b] != nil { animOf[b, default: []].append((p, a)) } }
        var g0: [Int64: D4] = [:]; func world(_ i: Int64, _ k: Int = 0) -> D4 { if let m = g0[i] { return m }; guard let m = mdl[i], k < 300 else { return ax }; let w = (m.parent != 0 ? world(m.parent, k + 1) : ax) * m.local(m.t, m.r, m.s); g0[i] = w; return w }
        // skeleton: every limb, parents first
        var bones: [Int64] = [], bix: [Int64: Int] = [:], linked: [Int64: D4] = [:]; for (c, b) in boneOf { if let t = clus[c]?["TransformLink"]?.props.first?.da, t.count == 16 { linked[b] = ax * D4(SIMD4(t[0], t[1], t[2], t[3]), SIMD4(t[4], t[5], t[6], t[7]), SIMD4(t[8], t[9], t[10], t[11]), SIMD4(t[12], t[13], t[14], t[15])) } }
        let limbs = Set(ord.filter { ["LimbNode", "Limb", "Root"].contains(mdl[$0]!.nd.type) } + linked.keys); func addB(_ i: Int64) { if bix[i] != nil { return }; if limbs.contains(mdl[i]!.parent) { addB(mdl[i]!.parent) }; bix[i] = bones.count; bones.append(i) }; for i in ord where limbs.contains(i) { addB(i) }
        let bind = bones.map { FBX.rigid(linked[$0] ?? world($0), unit) }
        for (k, i) in bones.enumerated() { let p = bix[mdl[i]!.parent] ?? -1, l = p >= 0 ? simd_inverse(bind[p]) * bind[k] : bind[k]; let (t, r, _) = unscaled(l); o.bones.append(IBone(name: mdl[i]!.nd.title, parent: p, t: t, r: r, s: V3(1, 1, 1), inv: simd_inverse(bind[k]))) }
        // meshes
        var mix: [Int64: Int] = [:]
        func matIndex(_ i: Int64?) -> Int { guard let i = i, let n = mat[i] else { if o.mats.isEmpty { o.mats.append(IMat()) }; return 0 }; if let k = mix[i] { return k }; var m = IMat(); m.name = n.title; let c = n.vec("DiffuseColor", D3(0.8, 0.8, 0.8)); m.tint = V4(Float(c.x), Float(c.y), Float(c.z), 1); let op = n.values("Opacity")?.first ?? 1; m.tint.w = Float(op)
            for (p, t) in texOf[i] ?? [] { guard let f = tex[t]?["RelativeFilename"]?.props.first?.str ?? tex[t]?["FileName"]?.props.first?.str else { continue }; let u = Pic(url: URL(fileURLWithPath: f.replacingOccurrences(of: "\\", with: "/")).lastPathComponent.isEmpty ? nil : dir.appendingPathComponent((f.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent), data: nil); switch p { case "DiffuseColor": m.color = u; m.tint = V4(1, 1, 1, 1); case "NormalMap", "Bump": m.normal = u; case "TransparentColor", "TransparencyFactor": m.opacity = u; case "SpecularColor", "SpecularFactor": m.specular = u; default: break } }
            mix[i] = o.mats.count; o.mats.append(m); return mix[i]! }
        for id in ord { guard let gi = geoOf[id], let g = geo[gi], let m = mdl[id], !skip.contains(where: { m.nd.title.contains($0) }) else { continue }
            let V = g["Vertices"]!.props.first?.da ?? [], PI = g["PolygonVertexIndex"]?.props.first?.ia ?? [], nv = V.count / 3
            let geoM = FBX.tr(m.nd.vec("GeometricTranslation", D3())) * FBX.euler(m.nd.vec("GeometricRotation", D3()), 0) * FBX.sc(m.nd.vec("GeometricScaling", D3(1, 1, 1))); var W = world(id) * geoM
            var inf = [[(Int, Double)]](repeating: [], count: 0); if let s = skinOf[gi], let cs = clOf[s] { inf = Array(repeating: [], count: nv); for c in cs { guard let n = clus[c], let b = boneOf[c], let k = bix[b], let ix = n["Indexes"]?.props.first?.ia, let w = n["Weights"]?.props.first?.da else { continue }; for (q, i) in ix.enumerated() where i >= 0 && i < nv && q < w.count { inf[Int(i)].append((k, w[q])) }
                if let t = n["Transform"]?.props.first?.da, t.count == 16, let l = linked[b] { W = l * D4(SIMD4(t[0], t[1], t[2], t[3]), SIMD4(t[4], t[5], t[6], t[7]), SIMD4(t[8], t[9], t[10], t[11]), SIMD4(t[12], t[13], t[14], t[15])) * geoM } } }
            let w3 = simd_double3x3(D3(W.columns.0.x, W.columns.0.y, W.columns.0.z), D3(W.columns.1.x, W.columns.1.y, W.columns.1.z), D3(W.columns.2.x, W.columns.2.y, W.columns.2.z)), nt = simd_transpose(simd_inverse(w3)), flip = simd_determinant(w3) < 0
            struct Lay { var v: [Double], ix: [Int64], mode: String, n: Int
                func at(_ corner: Int, _ vert: Int, _ poly: Int) -> Int? { var k = mode.hasPrefix("ByPolygonVertex") ? corner : mode.hasPrefix("ByVert") ? vert : mode == "ByPolygon" ? poly : 0; if !ix.isEmpty { guard k < ix.count else { return nil }; k = Int(ix[k]) }; return k >= 0 && k * n + n <= v.count ? k * n : nil } }
            func lay(_ e: String, _ vals: String, _ idx: String, _ n: Int) -> Lay? { guard let l = g[e], let v = l[vals]?.props.first?.da, !v.isEmpty else { return nil }; return Lay(v: v, ix: l["ReferenceInformationType"]?.props.first?.str == "IndexToDirect" ? l[idx]?.props.first?.ia ?? [] : [], mode: l["MappingInformationType"]?.props.first?.str ?? "", n: n) }
            let N = lay("LayerElementNormal", "Normals", "NormalsIndex", 3), T = lay("LayerElementUV", "UV", "UVIndex", 2), C = lay("LayerElementColor", "Colors", "ColorIndex", 4), ml = g["LayerElementMaterial"], mi = ml?["Materials"]?.props.first?.ia ?? [], byPoly = ml?["MappingInformationType"]?.props.first?.str == "ByPolygon", ms = matsOf[id] ?? []
            struct Key: Hashable { var v: Int, n: V3, t: V2 }; var seen: [Key: UInt32] = [:], poly: [UInt32] = [], pi = 0
            for (ci, raw) in PI.enumerated() { let last = raw < 0, vi = Int(last ? ~raw : raw); guard vi >= 0, vi < nv else { throw Fail("index out of range") }
                var n = V3(0, 0, 0), t = V2(0, 0); if let L = N, let k = L.at(ci, vi, pi) { let q = nt * D3(L.v[k], L.v[k + 1], L.v[k + 2]); n = simd_length(q) > 1e-12 ? V3(simd_normalize(q)) : n }; if let L = T, let k = L.at(ci, vi, pi) { t = V2(Float(L.v[k]), 1 - Float(L.v[k + 1])) }
                let key = Key(v: vi, n: (n * 512).rounded(.toNearestOrEven), t: t); let ix: UInt32; if let e = seen[key] { ix = e } else { ix = UInt32(o.mesh.p.count); seen[key] = ix; let q = W * SIMD4(V[vi * 3], V[vi * 3 + 1], V[vi * 3 + 2], 1); o.mesh.p.append(V3(Float(q.x * unit), Float(q.y * unit), Float(q.z * unit))); o.mesh.n.append(n); o.mesh.t.append(t); var c = V3(1, 1, 1); if let L = C, let k = L.at(ci, vi, pi) { c = V3(Float(L.v[k]), Float(L.v[k + 1]), Float(L.v[k + 2])) }; o.mesh.c.append(c)
                    if !bones.isEmpty { var j = SIMD4<UInt16>(), w = V4(0, 0, 0, 0); if !inf.isEmpty { let s = inf[vi].sorted { $0.1 > $1.1 }.prefix(4), tot = s.reduce(0) { $0 + $1.1 }; for (k, x) in s.enumerated() { j[k] = UInt16(x.0); w[k] = Float(x.1 / max(tot, 1e-9)) } } else { j[0] = UInt16(bix[mdl[id]!.parent] ?? 0) }; if w.sum() < 0.5 { w = V4(1, 0, 0, 0) }; o.mesh.j.append(j); o.mesh.w.append(w) } }
                poly.append(ix); if last { let mt = matIndex(ms.isEmpty ? nil : ms[min(ms.count - 1, max(0, Int(byPoly ? (pi < mi.count ? mi[pi] : 0) : (mi.first ?? 0))))]); if poly.count >= 3 { for k in 1..<(poly.count - 1) { o.mesh.idx += flip ? [poly[0], poly[k + 1], poly[k]] : [poly[0], poly[k], poly[k + 1]]; o.mesh.mat.append(mt) } }; poly = []; pi += 1 } } }
        o.mesh.fixNormals()
        // recorded movement
        if !bones.isEmpty, !curve.isEmpty { let sec = 46186158000.0; struct Cu { var t: [Double], v: [Double]; func at(_ x: Double) -> Double { if x <= t[0] { return v[0] }; if x >= t.last! { return v.last! }; var lo = 0, hi = t.count - 1; while hi - lo > 1 { let m = (lo + hi) / 2; if t[m] <= x { lo = m } else { hi = m } }; return v[lo] + (v[hi] - v[lo]) * (x - t[lo]) / max(t[hi] - t[lo], 1e-9) } }
            var ch: [Int64: [String: [Cu?]]] = [:], t0 = 1e18, t1 = -1e18; for (m, l) in animOf { for (p, cn) in l where p.hasPrefix("Lcl") { var a: [Cu?] = [nil, nil, nil]; for (k, c) in nodeCurves[cn] ?? [] { guard let n = curve[c], let kt = n["KeyTime"]?.props.first?.ia, let kv = n["KeyValueFloat"]?.props.first?.da, !kt.isEmpty, kt.count == kv.count else { continue }; let t = kt.map { Double($0) / sec }; if kt.count > 1 { t0 = min(t0, t[0]); t1 = max(t1, t.last!) }; a[k] = Cu(t: t, v: kv) }; ch[m, default: [:]][p] = a } }
            if t1 > t0, t1 - t0 < 600 { let fps = 30.0, fr = max(2, Int(((t1 - t0) * fps).rounded()) + 1); var c = IClip(name: "take", fps: Float(fps), bones: o.bones.map(\.name), rot: Array(repeating: [], count: bones.count), root: [])
                for f in 0..<fr { let x = t0 + Double(f) / fps; var gm: [Int64: D4] = [:]; func pick(_ m: Int64, _ p: String, _ d: D3) -> D3 { guard let a = ch[m]?[p] else { return d }; return D3(a[0]?.at(x) ?? d.x, a[1]?.at(x) ?? d.y, a[2]?.at(x) ?? d.z) }
                    func gw(_ i: Int64, _ k: Int = 0) -> D4 { if let m = gm[i] { return m }; guard let m = mdl[i], k < 300 else { return ax }; let w = (m.parent != 0 ? gw(m.parent, k + 1) : ax) * m.local(pick(i, "Lcl Translation", m.t), pick(i, "Lcl Rotation", m.r), pick(i, "Lcl Scaling", m.s)); gm[i] = w; return w }
                    let G = bones.map { FBX.rigid(gw($0), unit) }; for k in bones.indices { let p = o.bones[k].parent, l = p >= 0 ? simd_inverse(G[p]) * G[k] : G[k]; var q = simd_normalize(simd_quatf(upper(l))); if let b = c.rot[k].last, simd_dot(b, q) < 0 { q = -q }; c.rot[k].append(q); if k == 0 { c.root.append(V3(l.columns.3.x, l.columns.3.y, l.columns.3.z)) } } }
                o.clips.append(c) } }
        return o }
}

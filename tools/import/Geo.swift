import Foundation

typealias P2 = SIMD2<Double>
@inline(__always) func D(_ q: MM) -> P2 { P2(Double(q.x), Double(q.y)) }
@inline(__always) func R(_ q: P2) -> MM { MM(Int(q.x.rounded()), Int(q.y.rounded())) }
@inline(__always) func dot(_ a: P2, _ b: P2) -> Double { a.x * b.x + a.y * b.y }
@inline(__always) func cross(_ a: P2, _ b: P2) -> Double { a.x * b.y - a.y * b.x }
@inline(__always) func len(_ v: P2) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
@inline(__always) func unit(_ v: P2) -> P2 {
    let l = len(v)
    return l > 0 ? v / l : v
}
/// with an outline that runs the usual way round, the inner side of a -> b
@inline(__always) func inward(_ d: P2) -> P2 { P2(-d.y, d.x) }
/// the point of the line a b closest to p, and how far along it (0 to 1)
func onto(_ a: P2, _ b: P2, _ p: P2) -> (P2, Double) {
    let d = b - a, l = dot(d, d), t = l > 0 ? min(max(dot(p - a, d) / l, 0), 1) : 0
    return (a + d * t, t)
}
func away(_ p: P2, _ r: [MM]) -> Double {
    var m = 1e18
    for i in r.indices {
        let q = onto(D(r[i]), D(r[i + 1 == r.count ? 0 : i + 1]), p).0
        m = min(m, dot(p - q, p - q))
    }
    return m.squareRoot()
}
func mid(_ a: [Double], _ q: Double = 0.5) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * q))] }
/// m2 of outlines with their holes
func m2(_ r: [[MM]]) -> Double { Double(r.reduce(0) { $0 + area2($1) }) / 2e6 }
/// centre of gravity of an outline
func middle(_ r: [MM]) -> P2 {
    let o = D(r[0])
    var c = P2(0, 0), s = 0.0
    for i in r.indices {
        let a = D(r[i]) - o, b = D(r[i + 1 == r.count ? 0 : i + 1]) - o, k = cross(a, b)
        s += k
        c += (a + b) * k
    }
    return abs(s) < 1 ? o : o + c / (3 * s)
}
/// inside, counted by the outlines' turns; a point on the line counts as inside for one of the two sides only
func within(_ r: [[MM]], _ p: MM) -> Bool {
    var w = 0
    for q in r { w += winds(q, p) }
    return w != 0
}

/// Lambert-93 (EPSG 2154) on the GRS80 ellipsoid, the exact formulas. The town's frame: x = east - 650,000, z = 6,862,000 - north, in
/// millimetres.
enum Lambert {
    static let a = 6378137.0, f = 1 / 298.257222101, e = (2 * f - f * f).squareRoot(), rad = Double.pi / 180
    static func m(_ p: Double) -> Double { cos(p) / (1 - e * e * sin(p) * sin(p)).squareRoot() }
    static func t(_ p: Double) -> Double { tan(.pi / 4 - p / 2) / pow((1 - e * sin(p)) / (1 + e * sin(p)), e / 2) }
    static let p1 = 44 * rad, p2 = 49 * rad, p0 = 46.5 * rad, n = (log(m(p1)) - log(m(p2))) / (log(t(p1)) - log(t(p2))),
        F = m(p1) / (n * pow(t(p1), n)), r0 = a * F * pow(t(p0), n)
    static func metres(_ lon: Double, _ lat: Double) -> (east: Double, north: Double) {
        let r = a * F * pow(t(lat * rad), n), th = n * (lon - 3) * rad
        return (700_000 + r * sin(th), 6_600_000 + r0 - r * cos(th))
    }
    static func mm(_ lon: Double, _ lat: Double) -> MM {
        let q = metres(lon, lat)
        return MM(Int(((q.east - 650_000) * 1000).rounded()), Int(((6_862_000 - q.north) * 1000).rounded()))
    }
}

/// One record of a map file. Outlines run the usual way round, holes the other way, without the repeated last corner. n: place in the
/// file, from 0
struct Shape {
    var n: Int, rings: [[MM]], p: [String: Any], closed = true
    func text(_ k: String) -> String { p[k] as? String ?? "" }
    func num(_ k: String) -> Double? { (p[k] as? NSNumber)?.doubleValue ?? (p[k] as? String).flatMap(Double.init) }
    func int(_ k: String) -> Int { num(k).map { Int($0) } ?? 0 }
    var at: MM { rings[0][0] }
}

/// The files of one district, as they came. Nothing is changed here.
final class Source {
    enum Layer: String, CaseIterable {
        case road = "plan-de-voirie-chaussees", walk = "plan-de-voirie-trottoirs-emprises", isle = "plan-de-voirie-ilots-directionnels",
            strip = "plan-de-voirie-terre-pleins", mixed = "plan-de-voirie-aires-mixtes-vehicules-et-pietons",
            cross = "plan-de-voirie-passages-pietons", gate = "plan-de-voirie-portes-cocheres", lane =
            "plan-de-voirie-pistes-cyclables-et-couloirs-de-bus", stairs = "plan-de-voirie-voies-en-escalier", metro =
            "plan-de-voirie-acces-pietons-metro-et-parkings",
            kerb = "plan-de-voirie-trottoirs", height = "plan-de-voirie-points-de-nivellement-etiquettes", post =
            "plan-de-voirie-mobiliers-urbains-bornes-barrieres-potelets", bench =
            "plan-de-voirie-mobiliers-urbains-jardinieres-bancs-corbeilles-de-rue",
            tree = "les-arbres", lamp = "eclairage-public", signal = "signalisation-tricolore", parking =
            "stationnement-voie-publique-emplacements", built = "volumesbatisparis", open = "volumesnonbatisparis", house = "apur-houses",
            shop = "apur-shop-types"
    }
    private(set) var all: [Layer: [Shape]] = [:], bytes = 0
    subscript(_ l: Layer) -> [Shape] { all[l] ?? [] }

    var prior: [Layer: Int] = [:]

    // Preserve survey order for ties and generated identifiers. Repeated records at one point
    // (notably signal heads) must retain their multiplicity.
    func extend(_ original: Source, into border: [MM]) {
        for layer in Layer.allCases {
            let first = original[layer]
            prior[layer] = first.count
            var count: [[[MM]]: Int] = [:]
            for s in first { count[s.rings, default: 0] += 1 }
            var merged = first
            for var s in self[layer] {
                if let n = count[s.rings], n > 0 {
                    count[s.rings] = n - 1
                    continue
                }
                let centre = s.closed && s.rings[0].count > 2 ? R(middle(s.rings[0])) : s.at
                if !within([border], centre) {
                    if layer == .house || s.rings[0].count == 1 { continue }
                    if !s.rings[0].contains(where: { within([border], $0) }) && away(D(centre), border) > 60_000 { continue }
                }
                s.n = merged.count
                merged.append(s)
            }
            all[layer] = merged
        }
    }

    init(_ dir: String) {
        var names: [(Layer, String)] = []
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        for layer in Layer.allCases {
            let prefix = layer.rawValue + "-"
            let parts = files.compactMap { file -> Int? in
                guard file.hasPrefix(prefix), file.hasSuffix(".geojson") else { return nil }
                return Int(file.dropFirst(prefix.count).dropLast(8))
            }.sorted()
            if parts.isEmpty {
                names.append((layer, layer.rawValue))
            } else {
                guard parts == Array(1...parts.count) else { fatalError("Missing part of \(layer)") }
                names += parts.map { (layer, prefix + String($0)) }
            }
        }
        let got = Many1.map(names.count) { Source.read(dir + "/" + names[$0].1 + ".geojson") }
        for (i, q) in names.enumerated() {
            guard let g = got[i] else {
                print("cannot read \(q.1).geojson")
                exit(1)
            }
            bytes += g.1
            let n = all[q.0]?.count ?? 0
            all[q.0, default: []] += g.0.map {
                var s = $0
                s.n += n
                return s
            }
        }
    }

    static func read(_ path: String) -> ([Shape], Int)? {
        guard let d = FileManager.default.contents(atPath: path), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
            let fs = j["features"] as? [[String: Any]]
        else { return nil }
        var out: [Shape] = []
        out.reserveCapacity(fs.count)
        func at(_ c: Any) -> MM? {
            guard let q = c as? [NSNumber], q.count > 1 else { return nil }
            return Lambert.mm(q[0].doubleValue, q[1].doubleValue)
        }
        func line(_ c: Any) -> [MM] {
            var o: [MM] = []
            for q in c as? [Any] ?? [] { if let p = at(q), p != o.last { o.append(p) } }
            return o
        }
        func ring(_ c: Any, hole: Bool) -> [MM] {
            var o = line(c)
            if o.count > 1 && o.first == o.last { o.removeLast() }
            return (area2(o) < 0) != hole ? o.reversed() : o
        }
        for (n, f) in fs.enumerated() {
            guard let g = f["geometry"] as? [String: Any], let c = g["coordinates"] else { continue }
            var s = Shape(n: n, rings: [], p: f["properties"] as? [String: Any] ?? [:])
            switch g["type"] as? String {
            case "Point": if let p = at(c) { s.rings = [[p]] }
            case "LineString":
                s.rings = [line(c)]
                s.closed = false
            case "Polygon": s.rings = (c as? [Any] ?? []).enumerated().map { ring($1, hole: $0 > 0) }
            case "MultiPolygon": for p in c as? [Any] ?? [] { s.rings += (p as? [Any] ?? []).enumerated().map { ring($1, hole: $0 > 0) } }
            default: continue
            }
            if let q = s.rings.first, !q.isEmpty { out.append(s) }
        }
        return (out, d.count)
    }
}

/// Lines in squares: nearest line, lines hit by a ray.
final class Segs {
    let c: Double
    private(set) var s: [(a: P2, b: P2, id: Int)] = []
    private var g: [SIMD2<Int>: [Int32]] = [:]
    init(_ c: Double = 4000) { self.c = c }
    @inline(__always) private func k(_ v: Double) -> Int { Int((v / c).rounded(.down)) }
    func add(_ a: P2, _ b: P2, _ id: Int = 0) {
        let i = Int32(s.count)
        s.append((a, b, id))
        for x in k(min(a.x, b.x))...k(max(a.x, b.x)) {
            for y in k(min(a.y, b.y))...k(max(a.y, b.y)) { g[SIMD2(x, y), default: []].append(i) }
        }
    }
    func add(_ r: [MM], _ id: Int = 0, closed: Bool = true) {
        for i in r.indices where closed || i + 1 < r.count { add(D(r[i]), D(r[(i + 1) % r.count]), id) }
    }
    /// every line that comes near a box
    func near(_ lo: P2, _ hi: P2, _ f: (Int) -> Void) {
        var seen = Set<Int32>()
        for x in k(lo.x)...k(hi.x) {
            for y in k(lo.y)...k(hi.y) { for i in g[SIMD2(x, y)] ?? [] where seen.insert(i).inserted { f(Int(i)) } }
        }
    }
    /// nearest line within `far`: distance, number (-1: none). Of equals the lower number
    func nearest(_ p: P2, _ far: Double, _ ok: (Int) -> Bool = { _ in true }) -> (d: Double, i: Int) {
        var best = far, id = -1
        let x = k(p.x), y = k(p.y), n = Int(far / c) + 1
        for r in 0...n {
            if Double(r - 1) * c > best { break }
            for u in -r...r {
                for v in -r...r where max(abs(u), abs(v)) == r {
                    for j in g[SIMD2(x + u, y + v)] ?? [] {
                        let i = Int(j), h = len(p - onto(s[i].a, s[i].b, p).0)
                        if (h < best || (h == best && i < id)) && ok(i) {
                            best = h
                            id = i
                        }
                    }
                }
            }
        }
        return (best, id)
    }
    /// first line hit from p in direction d within `far`: distance, number (-1: none)
    func ray(_ p: P2, _ d: P2, _ far: Double, _ ok: (Int) -> Bool = { _ in true }) -> (d: Double, i: Int) {
        var best = far, id = -1, t = 0.0
        var seen = Set<SIMD2<Int>>()
        while true {
            let q = p + d * min(t, far), kx = k(q.x), ky = k(q.y)
            for u in -1...1 {
                for v in -1...1 {
                    let key = SIMD2(kx + u, ky + v)
                    if !seen.insert(key).inserted { continue }
                    for j in g[key] ?? [] {
                        let i = Int(j), a = s[i].a, e = s[i].b - a, den = cross(d, e)
                        if abs(den) < 1e-9 { continue }
                        let w = a - p, x = cross(w, e) / den, y = cross(w, d) / den
                        if x >= 0 && y >= 0 && y <= 1 && (x < best || (x == best && i < id)) && ok(i) {
                            best = x
                            id = i
                        }
                    }
                }
            }
            if t >= best + c || t >= far { return (best, id) }
            t += c * 0.9
        }
    }
}

/// Points in squares.
struct Dots {
    let c: Int
    private(set) var p: [MM] = []
    private var g: [SIMD2<Int>: [Int32]] = [:]
    init(_ c: Int, _ p: [MM] = []) {
        self.c = c
        for q in p { add(q) }
    }
    @inline(__always) private func k(_ v: Int) -> Int { v >= 0 ? v / c : -((-v + c - 1) / c) }
    mutating func add(_ q: MM) {
        g[SIMD2(k(q.x), k(q.y)), default: []].append(Int32(p.count))
        p.append(q)
    }
    /// all in the box round an outline
    func box(_ r: [MM], _ pad: Int) -> [Int] {
        var o: [Int] = []
        let a = MM(r.map(\.x).min()! - pad, r.map(\.y).min()! - pad), b = MM(r.map(\.x).max()! + pad, r.map(\.y).max()! + pad)
        for x in k(a.x)...k(b.x) {
            for y in k(a.y)...k(b.y) {
                for i in g[SIMD2(x, y)] ?? [] {
                    let q = p[Int(i)]
                    if q.x >= a.x && q.x <= b.x && q.y >= a.y && q.y <= b.y { o.append(Int(i)) }
                }
            }
        }
        return o.sorted()
    }
    /// all within r, nearest first, of equals the lower number
    func around(_ q: MM, _ r: Int) -> [(d: Double, i: Int)] {
        var o: [(d: Double, i: Int)] = []
        let rr = r * r
        for x in k(q.x - r)...k(q.x + r) {
            for y in k(q.y - r)...k(q.y + r) {
                for i in g[SIMD2(x, y)] ?? [] {
                    let s = (p[Int(i)] - q).sq
                    if s <= rr { o.append((Double(s).squareRoot(), Int(i))) }
                }
            }
        }
        return o.sorted { ($0.d, $0.i) < ($1.d, $1.i) }
    }
}

/// Which triangle of a plan a point lies in.
final class Finder {
    let f: Flat, lo: MM, c = 4000, nx: Int, ny: Int
    private var head: [Int32], next: [Int32] = [], tri: [Int32] = []
    init(_ f: Flat) {
        self.f = f
        lo = f.lo
        nx = (f.hi.x - lo.x) / c + 1
        ny = (f.hi.y - lo.y) / c + 1
        head = Array(repeating: -1, count: nx * ny)
        for t in 0..<f.count {
            let v = f.tri(t), a = f.pts[v.0], b = f.pts[v.1], q = f.pts[v.2]
            for x in (min(a.x, b.x, q.x) - lo.x) / c...(max(a.x, b.x, q.x) - lo.x) / c {
                for y in (min(a.y, b.y, q.y) - lo.y) / c...(max(a.y, b.y, q.y) - lo.y) / c {
                    tri.append(Int32(t))
                    next.append(head[y * nx + x])
                    head[y * nx + x] = Int32(tri.count - 1)
                }
            }
        }
    }
    func at(_ p: MM) -> Int? {
        guard p.x >= f.lo.x, p.y >= f.lo.y, p.x <= f.hi.x, p.y <= f.hi.y else { return nil }
        var i = head[(p.y - lo.y) / c * nx + (p.x - lo.x) / c]
        while i >= 0 {
            let t = Int(tri[Int(i)]), v = f.tri(t), a = f.pts[v.0], b = f.pts[v.1], q = f.pts[v.2]
            if turn(a, b, p) >= 0 && turn(b, q, p) >= 0 && turn(q, a, p) >= 0 { return t }
            i = next[Int(i)]
        }
        return nil
    }
}

/// What was put right on the way, and where: every repair is counted, the notable ones are listed.
final class Log {
    private(set) var counts: [(String, Int)] = [], notes: [(String, String)] = []
    private var at: [String: Int] = [:]
    func add(_ k: String, _ n: Int = 1) {
        if let i = at[k] {
            counts[i].1 += n
        } else {
            at[k] = counts.count
            counts.append((k, n))
        }
    }
    func note(_ k: String, _ s: String) { notes.append((k, s)) }
    static func place(_ p: P2) -> String { "\(Int((p.x / 1000).rounded())),\(Int((p.y / 1000).rounded()))" }
    static func place(_ p: MM) -> String { place(D(p)) }
}

/// the same work for many things, on all processor cores; the results in their order
enum Many1 {
    static func map<T>(_ n: Int, _ f: @escaping (Int) -> T) -> [T] {
        if n == 0 { return [] }
        let p = UnsafeMutablePointer<T?>.allocate(capacity: n)
        p.initialize(repeating: nil, count: n)
        defer {
            p.deinitialize(count: n)
            p.deallocate()
        }
        let workers = min(n, 4)
        DispatchQueue.concurrentPerform(iterations: workers) { first in
            for i in stride(from: first, to: n, by: workers) {
                p[i] = f(i)
            }
        }
        return (0..<n).map { p[$0]! }
    }
}

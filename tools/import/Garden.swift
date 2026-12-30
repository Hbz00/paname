import Foundation

/// Raw cell centres run west to east and north to south. Invert the local projected
/// basis rather than using the axis-aligned Lambert bounding box (grid north differs).
struct Terrain {
    struct Header: Decodable {
        let width, height: Int
        let south, west, north, east: Double
    }
    let info: Header, origin: P2, across: P2, down: P2, samples: Data

    init(_ path: String) throws {
        let url = URL(fileURLWithPath: path + "/rgealti-heights")
        info = try JSONDecoder().decode(Header.self, from: Data(contentsOf: url.appendingPathExtension("json")))
        samples = try Data(contentsOf: url.appendingPathExtension("f32"), options: .mappedIfSafe)
        precondition(samples.count == info.width * info.height * 4)
        origin = D(Lambert.mm(info.west, info.north))
        across = D(Lambert.mm(info.east, info.north)) - origin
        down = D(Lambert.mm(info.west, info.south)) - origin
    }

    func cm(_ p: MM) -> Int {
        let q = D(p) - origin
        let x = cross(q, down) / cross(across, down) * Double(info.width)
        let y = cross(across, q) / cross(across, down) * Double(info.height)
        let i = min(max(Int(x), 0), info.width - 1)
        let j = min(max(Int(y), 0), info.height - 1)
        let h = samples.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4 * (j * info.width + i), as: Float.self) }
        // City levelling and NGF-IGN69 use different reference surfaces.
        return Int((h * 100).rounded()) - 33
    }
}

final class Gardens {
    let terrain: Terrain
    let places, basins, woods, sports, paths, walls, buildings: [Shape]
    let park: [[MM]]
    let trails = Segs(8000)
    let steps = Segs(5000)
    var start = 0

    init(_ dir: String, _ roads: [Shape], _ t: Town) throws {
        terrain = try Terrain(dir)
        func read(_ name: String) -> [Shape] {
            guard let shapes = Source.read(dir + "/bdtopo-" + name + ".geojson")?.0 else { fatalError("Missing IGN " + name) }
            return shapes
        }
        let zones = read("zone_d_activite_ou_d_interet-1")
        park = zones.first { $0.text("toponyme") == "Jardin du Luxembourg" }!.rings
        func near(_ p: MM) -> Bool { p.x > 995000 && p.x < 1595000 && p.y > 750000 && p.y < 1350000 }
        let sites = zones.filter { ["Square", "Parc", "Esplanade"].contains($0.text("nature_detaillee")) }
        places = (sites + read("cimetiere-1")).filter {
            let p = R(middle($0.rings[0]))
            return !Area.core(p) && (t.inside(p) || $0.rings[0].contains(where: t.inside))
        }
        let parks = places
        func publicPlot(_ p: MM) -> Bool {
            parks.contains { within($0.rings, p) }
        }
        basins = read("surface_hydrographique-1").filter { $0.text("nature") == "Réservoir-bassin" && publicPlot($0.at) }
        sports = read("terrain_de_sport-1").filter { publicPlot($0.at) }
        let outline = park[0]
        woods = read("zone_de_vegetation-1").filter {
            let centre = R(middle($0.rings[0]))
            if $0.text("nature") == "Haie", near(centre), away(D(centre), outline) < 45000 { return true }
            return publicPlot(R(middle($0.rings[0]))) || $0.rings[0].contains(where: publicPlot)
        }
        walls = read("construction_lineaire-1").filter {
            $0.text("nature") == "Mur de soutènement" && $0.at.y > 910000 && $0.at.y < 1140000 && (1260000...1460000).contains($0.at.x)
        }
        buildings = (read("batiment-1") + read("batiment-2")).filter { near($0.at) && m2($0.rings) > 20 }
        paths = roads.filter {
            ["Sentier", "Escalier"].contains($0.text("nature")) && $0.rings[0].contains(where: publicPlot)
        }
        for (i, s) in paths.enumerated() {
            trails.add(s.rings[0], i, closed: false)
            if s.text("nature") == "Escalier" { steps.add(s.rings[0], i, closed: false) }
        }
        for s in places { t.log.note("public garden", s.text("toponyme")) }
        t.log.add("IGN garden paths", paths.count)
        t.log.add("IGN garden stairs", paths.filter { $0.text("nature") == "Escalier" }.count)
        t.log.add("IGN terrace wall sections", walls.count)
    }

    // These constraints partition open plots only. A road, footway or house already
    // supported by the city survey always wins at the perimeter.
    func constrain(_ t: Town, _ f: Flat) {
        start = t.labels.count
        func add(_ kind: Ground, _ rings: [[MM]]) {
            guard !rings.isEmpty else { return }
            let id = t.labels.count
            t.labels.append(Label(kind: kind, from: nil, n: -100, rank: -2))
            f.add(rings, area: Int32(id))
        }
        for s in places { add(s.text("nature") == "Civil" ? .cemetery : .lawn, s.rings) }
        // The central parterre is bounded by the retaining walls. Widen the promenade
        // around the octagon and leave the two longitudinal lawns on either side.
        func plot(_ points: [(Double, Double)]) -> [MM] {
            let r = points.map { R(P2($0.0, $0.1) * 1000) }
            return area2(r) < 0 ? r.reversed() : r
        }
        add(
            .sand,
            [
                plot([
                    (1296, 925), (1444, 922), (1445, 944), (1419, 956), (1413, 989), (1450, 1022),
                    (1449, 1050), (1402, 1080), (1397, 1131), (1351, 1182), (1310, 1129), (1312, 1077), (1270, 1043),
                    (1270, 1017), (1312, 984), (1314, 949)
                ])
            ])
        for (x, y, w, h) in [(1333, 950, 24, 32), (1368, 952, 23, 32), (1329, 1078, 22, 49), (1361, 1080, 22, 49)] {
            let a = P2(Double(x), Double(y)) * 1000
            let u = unit(P2(1, 0.045)) * Double(w * 1000)
            let v = inward(unit(u)) * Double(h * 1000)
            add(.lawn, [[R(a), R(a + u), R(a + u + v), R(a + v)]])
        }
        for s in woods where s.text("nature") == "Haie" { add(.hedge, s.rings) }
        for s in sports { add(.sport, s.rings) }
        for stair in [false, true] {
            let mask = Flat(t.lo, t.hi)
            for s in paths where (s.text("nature") == "Escalier") == stair {
                let r = s.rings[0].map(D)
                let width = stair ? 3200.0 : max(1500, (s.num("largeur_de_chaussee") ?? 0) * 500)
                for (a, b) in zip(r, r.dropFirst()) {
                    let d = unit(b - a), v = inward(d) * width
                    let x = a - d * 650, y = b + d * 650
                    mask.add([[R(x - v), R(y - v), R(y + v), R(x + v)]], area: 0)
                }
            }
            mask.build()
            add(stair ? .gardenSteps : .sand, mask.rings { mask.has($0, 0) })
        }
        for s in basins { add(.water, s.rings) }
    }

    func finish(_ t: Town) {
        let f = t.map!
        let highest = f.regions.map { r in r.filter { $0.turn != 0 && $0.area >= start }.map(\.area).max() }
        for i in t.piece.indices {
            let l = t.labels[Int(t.piece[i])]
            guard l.kind == .lawn || l.kind == .yard, let k = highest[Int(f.region[i])] else { continue }
            let v = f.tri(i)
            let p = R((D(f.pts[v.0]) + D(f.pts[v.1]) + D(f.pts[v.2])) / 3)
            if l.kind == .lawn || places.contains(where: { within($0.rings, p) }) { t.piece[i] = k }
        }
    }
}

extension Gardens {
    // Keep the surveyed paths as a graph. A path can end on either side of the
    // surveyed fence, so intersect the local tangent with the actual block line.
    func connect(_ t: Town, _ w: Walks, _ yards: [Int], _ street: [Int]) -> Set<Int> {
        let edge = Segs(5000)
        let level = t.street!
        for q in level.parts where q.label.kind.inner && q.label.kind != .yard {
            for (r, ring) in q.rings.enumerated() {
                for j in ring.indices {
                    let b = Int(q.beside[r][j])
                    if b >= 0 && level.parts[b].label.kind.dry {
                        edge.add(D(ring[j]), D(ring[(j + 1) % ring.count]))
                    }
                }
            }
        }
        var vertices: [MM: Int] = [:], gates = Set<Int>(), entrances = Dots(5000)
        func node(_ p: MM) -> Int {
            if let v = vertices[p] { return v }
            let v = w.node(D(p), 0)
            vertices[p] = v
            return v
        }
        func group(_ p: P2) -> Int? {
            guard let k = t.streetFind.at(R(p)), yards[k] >= 0 else { return nil }
            let kind = level.parts[Int(level.of[k])].label.kind
            return kind == .water || kind == .hedge || kind == .yard ? nil : yards[k]
        }
        for path in paths {
            let r = path.rings[0]
            let stair = path.text("nature") == "Escalier"
            for (a, b) in zip(r, r.dropFirst()) {
                let u = D(a), v = D(b), d = unit(v - u), l = len(v - u)
                let n = max(1, Int(ceil(l / 800)))
                var last: (Int, Int)?
                for j in 0...n {
                    let p = u + (v - u) * (Double(j) / Double(n))
                    guard let g = group(p) else {
                        last = nil
                        continue
                    }
                    let m = node(R(p))
                    if let (other, k) = last, k == g {
                        if !stair && within(park, R(p)) {
                            w.seg(other, m, 2500, g)
                        } else {
                            w.link(other, m, 2500, PlanPath.yard | (stair ? PlanPath.stairs : 0))
                        }
                    }
                    last = (m, g)
                }
                for (p, dir) in [(u, d), (v, -d)] {
                    let start = p - dir * 6000
                    let hit = edge.ray(start, dir, 6000 + l)
                    if hit.i < 0 { continue }
                    let e = edge.s[hit.i], length = len(e.b - e.a)
                    if length < 1000 { continue }
                    let along = unit(e.b - e.a)
                    let at = e.a + along * min(length - 400, max(400, dot(start + dir * hit.d - e.a, along)))
                    let normal = inward(along)
                    if !entrances.around(R(at), 4000).isEmpty { continue }
                    guard let k = t.streetFind.at(R(at - normal * 450)), street[k] >= 0,
                        let g = group(at + normal * 400)
                    else { continue }
                    let outside = w.node(at - normal * 450, 0)
                    guard w.tie(outside, street[k], 1500, 0) else { continue }
                    let inside = w.node(at + normal * 400, 0)
                    let candidate = vertices.min { (($0.key - R(at)).sq, $0.value) < (($1.key - R(at)).sq, $1.value) }
                    if let v = candidate, (v.key - R(at)).sq < 8000 * 8000 {
                        w.link(inside, v.value, 1800, PlanPath.yard)
                    }
                    if !w.tie(inside, g, 1500, PlanPath.yard) && candidate == nil { continue }
                    w.link(outside, inside, 2200, PlanPath.gate | PlanPath.yard)
                    t.openings.append((at, 3000))
                    entrances.add(R(at))
                    gates.insert(g)
                    t.log.note("path gate", Log.place(at))
                }
            }
        }
        t.log.add("gates at IGN path ends and street intersections", entrances.p.count)
        return gates
    }

    func trees(_ t: Town) {
        // A wood can extend across the fence onto a row of surveyed street trees.
        // Only trees on the garden side count towards its inventory.
        let recorded = Dots(
            10000,
            t.src[.tree].map(\.at).filter { p in
                places.contains { within($0.rings, p) } && t.ground(at: p)?.kind == .lawn
            })
        var trees = Dots(10000, t.items.filter { $0.kind == .tree }.map(\.p))
        var next = t.items.map(\.id).max() ?? 0
        let first = next
        t.log.add("wood and hedge polygons", woods.count)
        for shape in woods where shape.text("nature") != "Haie" {
            let ring = shape.rings[0]
            if recorded.box(ring, 0).contains(where: { within(shape.rings, recorded.p[$0]) }) { continue }
            let near = trails.nearest(middle(ring), 100000)
            guard near.i >= 0 else { continue }
            let line = trails.s[near.i]
            let u = unit(line.b - line.a), v = inward(u)
            let frame = span(ring.map(D), u)
            let step = 7800.0
            let m = Int(frame.w / (2 * step)), n = Int(frame.h / (2 * step))
            for i in -m...m {
                for j in -n...n {
                    let p = R(frame.c + u * (Double(i) * step) + v * (Double(j) * step))
                    guard within(shape.rings, p), places.contains(where: { within($0.rings, p) }), t.ground(at: p)?.kind == .lawn,
                        trees.around(p, 5000).isEmpty, trails.nearest(D(p), 2400).i < 0
                    else { continue }
                    next += 1
                    trees.add(p)
                    t.items.append(
                        PlanItem(id: next, kind: .tree, p: p, turn: Town.bearing(u), size: 1380, sort: PlanItem.invented + 2, wide: 35))
                }
            }
        }
        t.log.add("invented trees on a grid parallel to the nearest path", next - first)
    }
}

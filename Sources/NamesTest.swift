import Foundation
import simd

extension SelfTest {
    static func townNames(_ t: Town) {
        begin()
        t.arrive(t.start, whole: true)
        guard let signs = t.tiles.values.compactMap({ $0.plans.first?.H.streets }).first, let ink = r.mats.streetInk else {
            return check(false, "town names needs a Paris plan")
        }
        let graph = t.graph, all = signs.byFront.values.flatMap { $0 }
        let withHouses = signs.crossings.filter { $0.fronts > 0 }
        let served = withHouses.filter { $0.placed > 0 }.count
        for (i, c) in signs.crossings.enumerated() {
            let streets = c.names.sorted().map { graph.names[$0] }.joined(separator: " / ")
            log("Crossing \(i) at \(graph.p[c.nodes[0]])  \(streets)  \(c.placed) plates\(c.fronts == 0 ? " (no facing house)" : "")")
        }
        let share = Double(served) / Double(max(withHouses.count, 1))
        log(String(format: "%@: %d plates, %d junctions, %.1f ms for placement", t.file.name, all.count, signs.crossings.count, signs.ms))
        check(share >= 0.85, String(format: "%d of %d built crossings signed (%.1f%%)", served, withHouses.count, share * 100))
        let wrong = graph.names.indices.filter {
            !graph.names[$0].isEmpty && ink.lines[$0]?.joined(separator: " ") != graph.names[$0].uppercased()
        }
        check(wrong.isEmpty && ink.bad == 0, "\(ink.lines.count) street names, \(wrong.count) misspelt, \(ink.bad) outside the ink limits")
        check(
            ink.bytes <= 12_000_000 && ink.waitMS <= 40,
            String(format: "Lettering with mips %d bytes, worker %.2f ms, wait and submit %.2f ms", ink.bytes, ink.drawMS, ink.waitMS))

        var missing = 0, clash = 0, low = 0, floating = 0, wrongStreet = 0, far = 0, tested = 0
        var minimum = Float.infinity, gap: Float = 0
        // Stream the actual fronts, including the roofs and lamps of the neighbouring tiles.
        let groups = Dictionary(grouping: signs.byFront.keys, by: { $0.tile })
        for key in groups.keys.sorted() {
            guard let tile = t.ready[key] else {
                missing += 1
                continue
            }
            if t.tiles[key] == nil { t.arrive(V2(Float(tile.x), Float(tile.z)) * 256 + 128, whole: true) }
            guard let live = t.tiles[key] else {
                missing += 1
                continue
            }
            for f in live.plans {
                guard let list = signs.byFront[f.entry] else { continue }
                var s = TownFront.Parts()
                let wall = Mesh()
                f.built(g.city.kit, wall, Mesh(), &s)
                var busy = f.obstacles(s.lamps) + f.fittings(s.lamps).map(\.area)
                for p in list {
                    let a = p.rect, k = f.run.piece(a.mid)
                    tested += 1
                    if busy.contains(where: { $0.touches(a) }) || a.top > f.detailCeiling { clash += 1 }
                    busy.append(a)
                    if a.a < f.run.s[k] || a.b > f.run.s[k + 1] || abs(a.mid - p.anchor) > 1.501 { far += 1 }
                    if !signs.crossings[p.junction].names.contains(p.name) || ink.lines[p.name] == nil { wrongStreet += 1 }
                    let world = V2(live.origin.x, live.origin.z)
                    for x in [a.a, a.mid, a.b] {
                        let q = f.run.at(x, 0.3) + world
                        guard let (l, u) = t.lay(q), let y = l.stand(u)?.0 else {
                            low += 1
                            continue
                        }
                        minimum = min(minimum, a.bottom - y)
                        if a.bottom - y < 2.2 { low += 1 }
                    }
                    guard let model = signs.models[p.name],
                        let inst = s.m[model]?.first(where: { simd_distance($0.pos, f.P(a.mid, a.bottom, 0.001)) < 0.002 })
                    else {
                        missing += 1
                        continue
                    }
                    let normal = V3(inst.r0.z, inst.r1.z, inst.r2.z)
                    let separation = wallGap(wall, f, inst, a)
                    gap = max(gap, separation)
                    if separation > 0.002 || simd_distance(normal, v3(p.out, 0)) > 0.001 { floating += 1 }
                }
            }
        }
        check(tested == all.count && missing == 0, "\(tested) plates checked against loaded fronts, \(missing) missing")
        check(
            clash == 0 && far == 0 && wrongStreet == 0,
            "\(clash) over openings or fittings, \(far) outside corner, \(wrongStreet) wrong name")
        check(
            low == 0 && floating == 0,
            String(format: "%d too low, bottom at least %.2f m, %d unsupported, largest gap %.3f mm", low, minimum, floating, gap * 1000))
        if !blind { nameViews(t, all) }
        nameMaps(t)
    }

    // Intersect the back of the installed board with actual masonry triangles in wall coordinates.
    private static func wallGap(_ mesh: Mesh, _ front: TownFront, _ inst: SInst, _ rect: TownFront.WallRect) -> Float {
        let out = V3(inst.r0.z, inst.r1.z, inst.r2.z), right = V3(out.z, 0, -out.x)
        let points = mesh.v.map { v -> V3 in
            let p = V3(v.px, v.py, v.pz) - inst.pos
            return V3(simd_dot(p, right), p.y, simd_dot(p, out))
        }
        let ids = mesh.idx[front.look.foot.rawValue]
        var worst: Float = 0
        for x in [-rect.width * 0.48, 0, rect.width * 0.48] {
            for y in [Float(0.01), 0.18 * rect.width / 0.90, 0.39 * rect.width / 0.90] {
                var best = Float.infinity
                for i in stride(from: 0, to: ids.count, by: 3) {
                    let a = points[Int(ids[i])], b = points[Int(ids[i + 1])] - a, c = points[Int(ids[i + 2])] - a
                    let d = V2(x - a.x, y - a.y), u = V2(b.x, b.y), v = V2(c.x, c.y), det = cross2(u, v)
                    if abs(det) < 0.000001 { continue }
                    let m = cross2(d, v) / det, n = cross2(u, d) / det
                    if m >= -0.0001 && n >= -0.0001 && m + n <= 1.0001 { best = min(best, abs(a.z + m * b.z + n * c.z)) }
                }
                worst = max(worst, best)
            }
        }
        return worst
    }

    private static func nameViews(_ t: Town, _ all: [StreetPlates.Plate]) {
        noHud = true
        for at in [V2(1160, 263), V2(1471, 414), V2(1073, 588), V2(1871, 288)] {
            t.arrive(at, whole: true)
            let nearby = all.filter { dist($0.point, at) < 100 }.sorted { dist($0.point, at) < dist($1.point, at) }
            var view: (StreetPlates.Plate, V2)?
            for p in nearby {
                for angle: Float in [0, 0.25, -0.25, 0.50, -0.50, 0.70, -0.70] {
                    let d = p.out * cos(angle) + perp(p.out) * sin(angle), eye = p.point + d * 12
                    let clear = (1...24).allSatisfy { j in
                        let q = p.point + d * (Float(j) / 2)
                        return t.known(q) && t.what(q) != .house
                    }
                    if clear && t.ray(p.point + d * 0.20, eye, p.centre.y, p.centre.y - 0.6) > 0.999 {
                        view = (p, d)
                        break
                    }
                }
                if view != nil { break }
            }
            guard let (p, d) = view else {
                check(false, "No clear plate view near \(at)")
                continue
            }
            log("Near \(at)  \(t.graph.names[p.name]) at \(p.centre), \(p.district)  width \(p.rect.width)")
            put(g.walkSpot(p.point + d * 3), headingOf(-d))
            for (weather, hour, rain) in [("day", Float(14), Float(0)), ("night", 22, 0), ("rain", 15, 1)] {
                g.sky.hour = hour
                g.fixedRain = rain
                g.sky.stale = true
                sim(1.2)
                g.player.fig.node.isHidden = true
                for metres: Float in [3, 12] {
                    let reach = sqrt(metres * metres - 0.36)
                    let eye = v3(p.point + d * reach, p.centre.y - 0.6)
                    g.scene.cam.pos = eye
                    g.camPos = eye
                    g.scene.cam.look = p.centre
                    g.scene.cam.fieldOfView = 55
                    g.scene.cut = true
                    shot("plate_\(Int(at.x))_\(Int(at.y))_\(Int(metres))m_\(weather)")
                }
            }
        }
        g.player.fig.node.isHidden = false
        noHud = false
    }

    private static func nameMaps(_ t: Town) {
        let hud = g.hud
        guard let map = hud.townMap else { return check(false, "Survey map loaded") }
        let old = french
        defer {
            french = old
            g.mode = .play
        }
        g.mode = .map
        g.player.pos = t.start
        for fr in [true, false] {
            french = fr
            let lang = fr ? "fr" : "en"
            hud.size = CGSize(width: 900, height: 520)
            hud.update(Float.zero)
            check(
                CGRect(origin: .zero, size: hud.size).contains(map.centreButton) && map.frame.size.height > 440,
                "\(lang) legend fits small window")
            let pivot = CGPoint(x: 422, y: 306)
            let before = hud.world(pivot)
            map.zoom(1.25, pivot)
            hud.update(Float.zero)
            check(dist(hud.world(pivot), before) < 0.01, "Zoom keeps the place under the pointer")
            map.pan(71, -45)
            map.click(CGPoint(x: map.centreButton.midX, y: map.centreButton.midY), g)
            check(dist(map.frame.centre, t.start) < 0.01, "Centre button returns to the player")
            hud.size = CGSize(width: 1280, height: 800)
            hud.update(Float.zero)
            for (i, z) in [map.minimum, sqrt(map.minimum * MapFrame.maximum), MapFrame.maximum].enumerated() {
                map.frame.scale = z
                map.frame.centre = i == 0 ? (t.box.0 + t.box.1) / 2 : t.start
                let start = Town.clock
                repeat {
                    hud.update(Float.zero)
                    if map.shown == map.frame && map.language == fr { break }
                    usleep(3000)
                } while Town.clock - start < 8
                let labels = map.labels
                let overlaps = labels.indices.reduce(0) { n, j in n + labels[..<j].filter { labels[j].intersects($0) }.count }
                check(
                    map.shown == map.frame && map.language == fr && !labels.isEmpty && overlaps == 0,
                    "\(lang) map \(i), \(labels.count) names, \(overlaps) overlaps")
                shot("map_\(lang)_\(i)", 3)
            }
        }
        check(map.peakMS <= 2, String(format: "Slowest map update %.3f ms", map.peakMS))
    }
}

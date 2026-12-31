import Foundation
import simd

extension SelfTest {
    // Keep the actual roofs for the timing pass, including the cost of fitting dormers.
    static func townFoot(_ t: Town, _ w: TownPlaces) {
        begin()
        do { try FrontSurvey.trials() } catch { check(false, String(describing: error)) }
        let places = [w.walks[0], w.walks[1], w.walks[t.invented ? 2 : 6]]
        var fronts: [TownFront.Entrance: TownFront] = [:]
        var grounds: [Int: TileGround] = [:], lays: [Int: TownLay] = [:]
        for p in places {
            t.arrive(p, whole: true)
            let loaded = there(t, p)
            check(loaded.squares.0 == loaded.squares.1, loaded.text)
            var n = 0
            for (key, tile) in t.tiles {
                grounds[key] = tile.ground
                let local = p - V2(tile.origin.x, tile.origin.z)
                for f in tile.plans {
                    let r = f.run.p
                    guard r.indices.dropFirst().contains(where: { dist(local, closestOnSeg(r[$0 - 1], r[$0], local).0) <= 300 }) else {
                        continue
                    }
                    fronts[f.entry] = f
                    lays[key] = tile.ground.lay
                    n += 1
                }
            }
            check(n > 0, "\(n) fronts within 300 m of \(p)")
        }
        guard let kit = fronts.values.first?.H else { return check(false, "fronts loaded") }
        let K = g.city.kit!
        var counts: [TownFront.Detail: Int] = [:], length: Float = 0, clashes = 0, buried = 0, off = 0
        var reversed = 0, bright = 0, otherPaint = 0, wrongSurface = 0, wrongShade = 0, loose = 0
        let real = !HouseNumbers.all.isEmpty
        var listed = 0, bare = 0
        var entries = 0, unnumbered = 0, wrong = 0, missing = 0, shapes = Set<Int>()
        var oldMissing = 0, blocks: [TownFront.Block: Int] = [:], avoidable = 0, unsupported = 0
        var served: [String: Int] = [:], unserved: [String: Int] = [:], left: [String: Int] = [:]
        var fallback = ["courtyards": 0, "passages": 0, "quays": 0, "squares": 0, "named footways": 0, "beyond survey fence": 0]
        var seen: [TownFront.Entrance: [TownFront.Fitting]] = [:], signs: [Int: [TownFront.Address]] = [:]
        for (key, f) in fronts {
            var s = TownFront.Parts()
            let wall = Mesh()
            f.built(K, wall, Mesh(), &s)
            let list = f.fittings(s.lamps), reserved = f.obstacles(s.lamps)
            seen[key] = list
            length += f.W
            let origin = V2(Float(f.lay.x), Float(f.lay.z)) * 256
            let footing = f.plan.feet.max() ?? f.low
            var numbered = Set<Int>()
            for (j, q) in list.enumerated() {
                let a = q.area
                counts[q.kind, default: 0] += 1
                shapes.insert(q.model)
                // Check both meshes, including small protrusions such as the feet of a scraper.
                for m in kit.world.models[q.model].lods {
                    let extent = (abs(m.center.x) + m.half.x) * abs(q.scale.x)
                    if extent > a.width / 2 + 0.001 || (m.center.y - m.half.y) * q.scale.y < -0.001
                        || m.hi * q.scale.y > a.top - a.bottom + 0.001 || (m.center.z + m.half.z) * q.scale.z + q.depth > 0.0901
                    {
                        off += 1
                    }
                }
                var host = -1
                if q.kind == .number {
                    if !f.supported(q, wall, s) {
                        unsupported += 1
                        let p = f.run.at(a.mid) + origin
                        log("Unsupported plate at \(p), y \(a.bottom), depth \(q.depth), \(q.mount), \(key), item \(q.item)")
                    } else if case .pier(let k) = q.mount {
                        host = k
                    } else if q.mount == .surround {
                        host = q.item
                    }
                }
                // On a measured front the plate may lie on the cut stone of its own door.
                let onStone = q.mount == .surround && f.plan.observed?.replacesEntries == true
                if !onStone && reserved.indices.contains(where: { $0 != host && a.touches(reserved[$0]) })
                    || list[..<j].contains(where: { a.touches($0.area) })
                {
                    clashes += 1
                }
                if a.a < 0 || a.b > f.W || f.run.piece(a.a) != f.run.piece(a.b) { off += 1 }
                let pos = f.P(a.mid, a.bottom, q.depth)
                if let inst = s.m[q.model]?.first(where: { simd_distance($0.pos, pos) < 0.003 }) {
                    func row(_ v: V4) -> V3 { V3(v.x, v.y, v.z) }
                    let determinant = simd_dot(row(inst.r0), simd_cross(row(inst.r1), row(inst.r2)))
                    if !(determinant > 0) { reversed += 1 }
                    if q.kind == .meter {
                        let wall = f.footTone(a, footing) * TownFront.albedo(f.look.foot), paint = row(inst.tint)
                        let ratio = paint / wall
                        if (paint - wall).max() > 0 { bright += 1 }
                        if ratio.min() < 0.7999 || ratio.max() > 0.9001 || ratio.max() - ratio.min() > 0.0001 {
                            otherPaint += 1
                            if paint.min() != paint.max() && paint != V3(0.035, 0.085, 0.055) { wrongShade += 1 }
                        }
                    }
                } else {
                    off += 1
                }
                let material = q.depth == 0.033 ? f.skirtMaterial : f.look.foot
                switch q.kind {
                case .cable:
                    if !list.contains(where: {
                        $0.kind == .box && $0.area.mid > a.a && $0.area.mid < a.b && abs($0.area.top - a.bottom) < 0.0001
                    }) {
                        loose += 1
                    }
                case .paint:
                    if kit.fittings.paint[material] != q.model || !f.canPaint(a) { wrongSurface += 1 }
                    if f.grand && f.paintedCourse(a, footing) == nil { wrongSurface += 1 }
                case .plaster:
                    if material != .plaster { wrongSurface += 1 }
                case .mortar:
                    if material != .ashlar { wrongSurface += 1 }
                default: break
                }
                for x in [a.a, a.mid, a.b] + f.plan.items.filter({ $0.s > a.a && $0.s < a.b }).map(\.s) {
                    if f.pavement(x) >= a.bottom { buried += 1 }
                    let p = f.run.at(x, 0.35)
                    if let lay = lays[key.tile], lay.what(p) != .house, let y = lay.stand(p)?.0, y >= a.bottom { buried += 1 }
                }
                if q.kind == .number {
                    var door = key
                    door.index = q.item
                    if !numbered.insert(q.item).inserted { wrong += 1 }
                    guard let address = kit.addresses[door] else {
                        wrong += 1
                        continue
                    }
                    if kit.fittings.plates[address.number] != q.model { wrong += 1 }
                    signs[address.street, default: []].append(address)
                }
            }
            // Measured fronts have their own doors and frames, and carry the numbers of the city's list or none.
            if f.plan.observed?.replacesEntries == true {
                if !real && !numbered.isEmpty { wrong += 1 }
                for (j, i) in f.plan.items.enumerated() where i.kind == .door || i.kind == .gate {
                    var door = key
                    door.index = j
                    guard kit.addresses[door] != nil else { continue }
                    listed += 1
                    if !numbered.contains(j) { bare += 1 }
                }
                continue
            }
            let old = f.oldPlates(reserved)
            oldMissing += old.count
            for reasons in old.values { for reason in reasons { blocks[reason, default: 0] += 1 } }
            for (j, i) in f.plan.items.enumerated() where i.kind == .door || i.kind == .gate {
                var door = key
                door.index = j
                let p = f.run.at(i.s, 0.5) + origin
                let edge = key.house >= TownRim.id ? nil : TownFront.serving(f.run, i.s, origin, t.lays, t.graph)
                let name = edge.map { Int(t.graph.edges[$0].name) } ?? 0
                let street = name > 0 && t.graph.names.indices.contains(name) ? t.graph.names[name].lowercased() : ""
                let ground = t.what(p) ?? f.lay.what(p - origin)
                let category: String
                if key.house >= TownRim.id {
                    category = "beyond survey fence"
                } else if street.hasPrefix("quai") || ground == .quay {
                    category = "quays"
                } else if street.hasPrefix("place") || street.hasPrefix("square") || ground == .square {
                    category = "squares"
                } else if street.hasPrefix("passage") {
                    category = "passages"
                } else if ground == .yard || f.run.pieces[f.run.piece(i.s)].ring > 0 {
                    category = "courtyards"
                } else if let edge, name > 0 && !t.graph.edges[edge].cars {
                    category = "named footways"
                } else {
                    category = ground.map { String(describing: $0) } ?? "outside plan"
                }
                // The old test counted only *placed* fallback numbers as unindexed.
                if old[j] == nil && (t.file.index[key.tile] == nil || t.graph.nearest(f.run.at(i.s, 2) + origin) == nil) {
                    fallback[category, default: 0] += 1
                }
                guard let edge else {
                    unserved[category, default: 0] += 1
                    if kit.addresses[door] != nil || numbered.contains(j) { wrong += 1 }
                    continue
                }
                served[category, default: 0] += 1
                if !real || kit.addresses[door] != nil { entries += 1 }
                if let address = kit.addresses[door] {
                    if !real && address.street != (name > 0 ? name : -edge - 1) { wrong += 1 }
                } else if real {
                    continue
                } else {
                    missing += 1
                }
                if !numbered.contains(j) {
                    unnumbered += 1
                    let foot = f.plan.feet.max() ?? f.low, high = f.plan.items.reduce(foot) { max($0, $1.foot) }
                    let fixed = reserved + list.filter { $0.kind == .number }.map(\.area)
                    if f.plate(j, 0, 1, fixed, foot, high) != nil { avoidable += 1 }
                    let reason =
                        f.detailCeiling - i.foot < 2.365
                        ? "height" : (f.run.piece(i.s - i.w / 2) != f.run.piece(i.s + i.w / 2) ? "bend" : "no clear solid face")
                    left[reason, default: 0] += 1
                }
            }
        }
        func report(_ title: String, _ counts: [String: Int]) {
            let total = counts.values.reduce(0, +)
            log("\(title) \(total)  " + counts.keys.sorted().map { "\($0) \(counts[$0]!)" }.joined(separator: ", "))
        }
        log("Old search, \(oldMissing) without plates, overlapping causes per entrance")
        for reason in TownFront.Block.allCases { log("  \(reason.rawValue) \(blocks[reason, default: 0])") }
        report("Previously unindexed plates", fallback)
        report("Served by a street edge", served)
        report("No serving street edge", unserved)
        report("Still without plates", left)
        let total = counts.values.reduce(0, +)
        check(
            length > 0 && Float(total) <= length * 1.05,
            String(format: "%d fronts, %.0f m, %.2f instances per 10 m", fronts.count, length, Float(total) * 10 / length))
        for k in TownFront.Detail.allCases {
            let n = counts[k] ?? 0
            check(n > 0, String(format: "%@  %d, %.2f per 100 m", k.rawValue, n, Float(n) * 100 / length))
        }
        check(clashes == 0 && buried == 0 && off == 0, "\(clashes) overlaps, \(buried) below pavement, \(off) off the wall")
        check(reversed == 0, "\(reversed) non-positive fitting determinants")
        check(
            bright == 0 && wrongShade == 0,
            "\(bright) meters brighter than the wall, \(wrongShade) wrong shade, \(otherPaint) grey or green")
        check(loose == 0 && counts[.cable] == counts[.box], "\(loose) cable runs without a connected drop")
        check(wrongSurface == 0, "\(wrongSurface) mismatched paint or repairs")
        // On a measured front two plates in a hundred may touch a ledge that its entry does not name.
        check(unsupported * (real ? 50 : 1000) <= counts[.number]!, "\(unsupported) unsupported plates or wrong depths")
        let coverage = 100 * Float(entries - unnumbered) / Float(max(1, entries))
        check(
            entries > 0 && unnumbered * 100 <= 3 * entries && avoidable == 0 && wrong == 0 && missing == 0,
            "\(entries) entries, \(unnumbered) without a plate, \(avoidable) avoidable, \(wrong) wrong, \(missing) unindexed, "
                + String(format: "%.2f%% covered", coverage))
        if real {
            check(listed > 500 && bare * 100 <= 8 * listed, "\(listed) numbered doors on measured fronts, \(bare) without room for a plate")
        }
        let models = kit.world.models
        let fittings = kit.fittings
        check(Set(fittings.shutter).count == 2 && Set(fittings.paper).count == 5, "two shutter hands and five paper designs")
        for mesh in models[fittings.meter].lods {
            let vertices = (mesh.vb.contents() + mesh.vo).assumingMemoryBound(to: PV.self)
            let door = mesh.order(mesh.opaque).map { vertices[Int($0)] }.filter { Int($0.aux & 255) == M.flat.rawValue }
            check(!door.isEmpty && door.allSatisfy { $0.aux & 256 != 0 }, "meter door takes the instance colour")
        }
        shapes.formUnion(fittings.lines.flatMap { $0 })
        shapes.formUnion(fittings.plates.values)
        shapes.formUnion(fittings.shutter)
        shapes.formUnion(fittings.paper)
        shapes.formUnion(fittings.paint.values)
        shapes.formUnion([
            kit.grille, fittings.arch, fittings.meter, fittings.phone, fittings.bells, fittings.drop,
            fittings.scraper, fittings.mortar, fittings.plaster
        ])
        var high = 0, next = 0
        for id in shapes {
            let model = models[id]
            high = max(high, model.lods[0].tris)
            next = max(next, model.lods[1].tris)
            if model.shadow != 0 || !(22...45).contains(model.dist.last!) { check(false, "shadow or distance for part \(id)") }
        }
        check(high < 400 && next < 60, "most triangles per part \(high) near, \(next) at distance")

        // Only part of each street may be in the circles. Verify the step on the complete street.
        var tested = Set<Int>(), bad = 0
        for (street, rows) in signs {
            for right in [true, false] {
                let side = rows.filter { $0.right == right }.sorted { $0.along < $1.along }
                if street > 0 && side.count > 1 { tested.insert(street) }
                for (a, b) in zip(side, side.dropFirst()) where a.along < b.along && a.number >= b.number { bad += 1 }
                if side.contains(where: { $0.number.isMultiple(of: 2) != right }) { bad += 1 }
            }
        }
        let all = Dictionary(grouping: kit.addresses.values, by: { $0.street })
        if real {
            // The city counts evens on one side and odds on the other. A few houses round a corner or on a square break the rule.
            var pairs = 0
            bad = 0
            for (street, rows) in all where street > 0 {
                for right in [true, false] {
                    let side = rows.filter { $0.right == right }.map { $0.number % 1000 % 2 }
                    pairs += side.count
                    bad += min(side.filter { $0 == 0 }.count, side.filter { $0 == 1 }.count)
                }
            }
            check(
                pairs > 2000 && bad * 100 <= 8 * pairs,
                "\(pairs) doors with the numbers of the city, \(bad) on the other side than their neighbours")
        }
        for street in real ? [] : tested {
            for right in [true, false] {
                let side = all[street]!.filter { $0.right == right }.sorted { ($0.along, $0.number) < ($1.along, $1.number) }
                for (j, a) in side.enumerated() where a.number != j * 2 + (right ? 2 : 1) { bad += 1 }
            }
        }
        if !real { check(tested.count >= 20 && bad == 0, "\(tested.count) named streets with neighbours, \(bad) order or parity errors") }

        // Reload through the same land source as the loader, in reverse order, without relying on the loader evicting a tile.
        var changed = 0, reloaded = Set<TownFront.Entrance>(), generated = 0
        let source = t.invented ? t.file.places.compactMap { t.file.tile($0.0, $0.1) } : Array(t.ready.values)
        let book = TownFront.addresses(Array(source.reversed()), t.lays, t.graph)
        for key in lays.keys.sorted().reversed() {
            let lay = lays[key]!
            guard let (tile, shift) = t.land(lay.x, lay.z) else { continue }
            let lo = tile.lo
            let origin = V2(Float(tile.x), Float(tile.z)) * 256
            func L(_ p: MM) -> V2 { V2(Float(p.x - lo.x) / 1000, Float(p.y - lo.y) / 1000) }
            func foot(_ p: V2) -> Float { TownFront.ground(p, lay, tile) }
            for house in tile.houses.reversed() where house.home {
                let monument = Monument.of(house)
                if monument?.own == true { continue }
                let h = monument?.plain(house) ?? house, look = HouseLook(h)
                let low = h.rings.flatMap { $0 }.map { PlanTile.height(tile.heights, lo, $0) }.min()!
                TownFront.layouts(
                    h, L, origin, foot,
                    { p in
                        guard let n = t.graph.nearest(p - shift, reach: 2) else { return (0, 2) }
                        let e = t.graph.edges[n.0]
                        return (Int(e.cls), max(n.2 - e.wide / 2, 0))
                    }
                ) { n, plan, v, walk, first in
                    let id = TownFront.Entrance(tile: key, house: h.id, run: n, index: 0)
                    guard let f = fronts[id] else { return }
                    let again = TownFront(
                        run: plan.run, v: v, plan: plan, look: plan.dressed(look), H: kit, walk: walk, seed: look.seed &+ UInt64(n & 63),
                        low: min(plan.feet.min()!, Float(low) / 100), steep: f.steep,
                        first: first, loft: f.loft, entry: id, inUse: (h.more?.flags ?? 0) & PlanMore.closed == 0, lay: lay)
                    var s = TownFront.Parts()
                    again.built(K, Mesh(), Mesh(), &s)
                    if !reloaded.insert(id).inserted || again.fittings(s.lamps) != seen[id] { changed += 1 }
                    if t.file.index[key] == nil { generated += 1 }
                }
            }
        }
        check(
            book == kit.addresses && changed == 0 && reloaded == Set(fronts.keys),
            "\(reloaded.count) fronts reloaded (\(generated) generated outside file), "
                + "\(changed) changed, same addresses \(book == kit.addresses)"
        )

        func measure(_ enabled: Bool) -> Double {
            let start = Town.clock
            for f in fronts.values {
                var s = TownFront.Parts()
                f.built(K, Mesh(), Mesh(), &s, details: enabled)
            }
            return (Town.clock - start) * 1e6 / Double(fronts.count)
        }
        var before: [Double] = [], after: [Double] = []
        for k in 0..<5 {
            if k.isMultiple(of: 2) { before.append(measure(false)) }
            after.append(measure(true))
            if !k.isMultiple(of: 2) { before.append(measure(false)) }
        }
        let a = before.sorted()[2], b = after.sorted()[2]
        check(b <= a * 1.05, String(format: "median microseconds per front %.2f without, %.2f with, %+.2f%%", a, b, 100 * (b / a - 1)))
        footViews(t, fronts, seen, grounds)
    }
}

private extension TownFront {
    enum Block: String, CaseIterable {
        case room = "no room beside", shop = "shop next door", surround, tall = "door too tall", pipe, quoins, bend, height
    }

    // Replay the old two widths and three heights, including its 2.90 m limit over the door.
    // Record each contributing reason once per failed entrance, not once per attempt.
    func oldPlates(_ reserved: [WallRect]) -> [Int: Set<Block>] {
        var busy = reserved, failures: [Int: Set<Block>] = [:], d = RNG(seed ^ 0xD748_950A)
        let foot = plan.feet.max() ?? low, high = plan.items.reduce(foot) { max($0, $1.foot) }
        let quoins = quoinSize(foot) != nil ? 2 : 0, pipe = pipePosition != nil
        for (j, i) in plan.items.enumerated() where i.kind == .door || i.kind == .gate {
            var blocked = Set<Block>()
            let side: Float = d.chance(0.5) ? 1 : -1
            if inUse { _ = d.chance(0.38) }
            if look.family == .old && i.kind == .door { _ = d.chance(0.25) }
            func fits(_ r: WallRect) -> Bool {
                if r.a < 0.025 || r.b > W - 0.025 {
                    blocked.insert(.room)
                    return false
                }
                if r.top > detailCeiling || (grand && r.bottom < foot + 0.61) {
                    blocked.insert(.height)
                    return false
                }
                if run.piece(r.a) != run.piece(r.b) {
                    blocked.insert(.bend)
                    return false
                }
                var clear = true
                for k in busy.indices where r.touches(busy[k]) {
                    clear = false
                    if plan.items.indices.contains(k) {
                        blocked.insert(plan.items[k].kind == .shop ? .shop : .surround)
                    } else if k >= reserved.count {
                        blocked.insert(.room)
                    } else if k >= reserved.count - quoins {
                        blocked.insert(.quoins)
                    } else if pipe && k == reserved.count - quoins - 1 {
                        blocked.insert(.pipe)
                    } else {
                        blocked.insert(.surround)
                    }
                }
                if !clear { return false }
                if !abovePavement(r, high) {
                    blocked.insert(.height)
                    return false
                }
                busy.append(r)
                return true
            }
            func found() -> Bool {
                for w in [Float(0.25), 0.215] {
                    let h = w * 0.68
                    for gap in [Float(0.009), 0.15, 0.32, 0.50] {
                        for dir in [side, -side] {
                            let x = i.s + dir * (busy[j].width / 2 + w / 2 + gap)
                            for u in [Float(2.55), 2.82, 2.31] {
                                if fits(WallRect(x, w, pavement(x) + u - h / 2, h)) { return true }
                            }
                        }
                    }
                    let bottom = max(busy[j].top + 0.018, i.foot + 2.30 - h / 2)
                    if bottom + h / 2 > i.foot + 2.90 { blocked.insert(.tall) } else if fits(WallRect(i.s, w, bottom, h)) { return true }
                }
                return false
            }
            if !found() { failures[j] = blocked }
        }
        return failures
    }
}

private extension TownFront {
    // Work in metres relative to the back of the actual plate instance. Clip triangles to
    // its footprint, sum flat bearing area and also catch ribs crossing between corners.
    func supported(_ plate: Fitting, _ wall: Mesh, _ s: Parts) -> Bool {
        let r = plate.area, h = r.top - r.bottom, w = r.width
        guard plan.items.indices.contains(plate.item),
            (abs(w - 0.25) < 0.0001 && abs(h - 0.17) < 0.0001) || (abs(w - 0.20) < 0.0001 && abs(h - 0.13) < 0.0001),
            let placed = s.m[plate.model]?.first(where: { simd_distance($0.pos, P(r.mid, r.bottom, plate.depth)) < 0.003 })
        else { return false }
        let i = plan.items[plate.item], y = r.bottom + h / 2 - pavement(r.mid)
        let measured = plan.observed?.replacesEntries == true
        guard i.kind == .door || i.kind == .gate, y >= (measured ? 2.1 : 2.299), y <= (measured ? 5.5 : 3.601) else { return false }
        let out = v3(-perp(run.dir(run.piece(r.mid))), 0), right = V3(out.z, 0, -out.x)
        let x = V3(placed.r0.x, placed.r1.x, placed.r2.x), up = V3(placed.r0.y, placed.r1.y, placed.r2.y)
        guard simd_distance(x * 0.25, right * w) < 0.0001, simd_distance(up * 0.17, V3(0, h, 0)) < 0.0001,
            simd_distance(V3(placed.r0.z, placed.r1.z, placed.r2.z), out) < 0.0003
        else { return false }
        var covered: Float = 0, cut = false
        func local(_ point: V3) -> V3 {
            let p = point - placed.pos
            return V3(simd_dot(p, right), p.y, simd_dot(p, out))
        }
        func triangle(_ a: V3, _ b: V3, _ c: V3, _ stone: Bool) {
            if max(a.y, b.y, c.y) <= 0 || min(a.y, b.y, c.y) >= h || max(a.z, b.z, c.z) < -0.0013
                || max(a.x, b.x, c.x) <= -w / 2 || min(a.x, b.x, c.x) >= w / 2
            {
                return
            }
            var poly = [a, b, c]
            for plane in [V3(1, 0, w / 2), V3(-1, 0, w / 2), V3(0, 1, 0), V3(0, -1, h)] {
                guard var prev = poly.last else { return }
                var next: [V3] = []
                var d = prev.x * plane.x + prev.y * plane.y + plane.z
                for p in poly {
                    let e = p.x * plane.x + p.y * plane.y + plane.z
                    if (d < 0) != (e < 0) { next.append(prev + (p - prev) * (d / (d - e))) }
                    if e >= 0 { next.append(p) }
                    prev = p
                    d = e
                }
                poly = next
            }
            if poly.contains(where: { $0.z > -0.0007 }) { cut = true }
            if stone && poly.allSatisfy({ abs($0.z + 0.001) < 0.0003 }) {
                covered += abs(polyArea(poly.map { V2($0.x, $0.y) }))
            }
        }
        func onWall(_ m: Mesh) {
            let points = m.v.map { local(V3($0.px, $0.py, $0.pz)) }
            for (mat, ids) in m.idx.enumerated() {
                for k in stride(from: 0, to: ids.count, by: 3) {
                    triangle(
                        points[Int(ids[k])], points[Int(ids[k + 1])], points[Int(ids[k + 2])],
                        mat == look.foot.rawValue || mat == M.ashlar.rawValue)
                }
            }
        }
        // Test the wall even under a projecting support. A course or cornice might cut into the plate.
        onWall(wall)
        if cut { return false }
        // Panels and joints of a measured front differ in depth by a few millimetres: nothing may stand before the plate, that is all.
        if measured { return true }
        let model: Int, host: FrontPlan.Item
        switch plate.mount {
        case .wall, .above:
            if plate.mount == .wall && y > 2.901 { return false }
            if plate.mount == .above && (r.bottom <= surround(i).top || abs(r.mid - i.s) > i.w / 2) { return false }
            if r.top > detailCeiling + 0.0001 {
                guard plate.mount == .above, let (bottom, top) = aboveCourse,
                    r.bottom >= bottom, r.top <= top + 0.0001
                else { return false }
            }
            return abs(covered - w * h) < 0.00001
        case .surround:
            host = i
            if i.kind == .door {
                model = H.door[look.door]
            } else if i.w < 1.95 {
                model = H.door[2]
            } else {
                model = H.gate[look.gate][i.w < 2.75 ? 0 : 1]
            }
        case .pier(let k):
            guard abs(k - plate.item) == 1, plan.items.indices.contains(k), y <= 2.901 else { return false }
            host = plan.items[k]
            let (n, sx) = Town.HouseKit.shopFit(host.w)
            guard host.kind == .shop, !awned(host), r.top < host.foot + 2.44 * shop(host),
                abs(r.mid - host.s) - w / 2 >= host.w / 2 - 0.34 * sx, abs(r.mid - host.s) + w / 2 <= host.w / 2,
                (r.mid - host.s) * (i.s - host.s) > 0,
                let id = H.shop[4...5].map({ $0[n] }).first(where: { id in
                    s.m[id]?.contains(where: { simd_distance($0.pos, P(host.s, host.foot)) < 0.003 }) == true
                })
            else { return false }
            model = id
        }
        guard let inst = s.m[model]?.first(where: { simd_distance($0.pos, P(host.s, host.foot)) < 0.003 }) else { return false }
        // Both versions of the host visible before the number disappears must carry it.
        for mesh in H.world.models[model].lods.prefix(2) {
            covered = 0
            let vertices = (mesh.vb.contents() + mesh.vo).assumingMemoryBound(to: PV.self), ids = mesh.order(mesh.opaque)
            func point(_ j: Int) -> V3 {
                let p = vertices[Int(ids[j])], u = V4(p.px, p.py, p.pz, 1)
                return local(V3(simd_dot(inst.r0, u), simd_dot(inst.r1, u), simd_dot(inst.r2, u)))
            }
            for k in stride(from: 0, to: ids.count, by: 3) {
                let mat = Int(vertices[Int(ids[k])].aux & 255)
                triangle(point(k), point(k + 1), point(k + 2), mat == M.plain.rawValue)
            }
            if cut || abs(covered - w * h) > 0.00001 { return false }
        }
        return true
    }
}

private extension SelfTest {
    static func footViews(
        _ t: Town, _ fronts: [TownFront.Entrance: TownFront], _ seen: [TownFront.Entrance: [TownFront.Fitting]],
        _ grounds: [Int: TileGround]
    ) {
        var houses = Set<Int>()
        let keys = fronts.keys.sorted { ($0.tile, $0.house, $0.run) < ($1.tile, $1.house, $1.run) }
        func view(_ f: TownFront, _ q: TownFront.Fitting) -> String? {
            let a = q.area, x = a.mid, k = f.run.piece(x), out = -perp(f.run.dir(k))
            let origin = V2(Float(f.lay.x), Float(f.lay.z)) * 256
            let shape = f.H.world.models[q.model].lods[0]
            let at = f.P(x, a.bottom + shape.center.y * q.scale.y, q.depth + shape.center.z * q.scale.z)
            let target = V2(at.x, at.z) + origin, distance: Float = q.kind == .cable ? 3.5 : 2.6, eye = target + out * distance
            guard f.run.pieces[k].ring == 0, f.entry.house < TownRim.id, t.invented || t.known(eye),
                TownFront.serving(f.run, x, origin, t.lays, t.graph) != nil,
                !f.plan.items.contains(where: { $0.kind == .shop && abs(x - $0.s) < $0.w / 2 + 0.35 })
            else { return nil }
            // Use the collision data captured at each visit. The loader may have dropped
            // the first neighbourhood by now. Check a clear strip all the way to the eye.
            var pavement: Float = 0
            for j in 0...16 {
                let p = target + out * mix(0.32, distance, Float(j) / 16)
                let u = Int(floor(p.x / 256)), v = Int(floor(p.y / 256))
                guard let ground = grounds[PlanFile.key(u, v)] else { return nil }
                var local = p - V2(Float(u), Float(v)) * 256, normal = V2.zero
                guard let kind = ground.what(local), [.walk, .square, .setts, .mixed, .quay].contains(kind),
                    let y = ground.lay.stand(local)?.0, !ground.push(&local, 0.28, &normal),
                    t.street?.table(p) != true
                else { return nil }
                pavement = y
            }
            // at: adds height to bare ground, which does not include the kerb.
            let height = pavement + 1.70 - t.height(eye), down = atan2(pavement + 1.70 - at.y, distance) * 180 / Float.pi
            return String(format: "%.4f %.4f %.6f %.4f 12 0 %.3f", eye.x, eye.y, headingOf(-out), height, down)
        }
        for kind in TownFront.Detail.allCases {
            var count = 0
            for key in keys where !houses.contains(key.house) {
                guard let f = fronts[key], let list = seen[key] else { continue }
                for q in list where q.kind == kind {
                    guard let row = view(f, q) else { continue }
                    count += 1
                    houses.insert(key.house)
                    log("LOOK \(kind.rawValue)\(count) \(row)")
                    break
                }
                if count == 3 { break }
            }
        }
    }
}

// Exercise the survey without a Metal device or a local plan.
extension FrontSurvey {
    static func trials() throws {
        let house = PlanHouse(id: 1, rings: [], tall: 1342, floors: 4, age: 3, roof: 1)
        let run = FrontRun(p: [.zero, V2(12, 0)], s: [0, 12], pieces: [.init(ring: 0, side: 0, at: 0, long: 12)])
        func fit(_ text: String) throws -> FrontPlan {
            let data = Data("front 1 2\nground 4\n\(text.contains("floors") ? "" : "floors 3 3\n")clear\n\(text)".utf8)
            let b = try parse(data, "test.txt")[0]
            var v = HouseLevels(house, low: 0, mid: 0, high: 0), rng = RNG(1)
            var plan = FrontPlan(run, v, spots: [], known: true, cls: 0, look: &rng, foot: { _ in 0 })
            b.apply(&plan, &v) { _ in 0 }
            try b.validate(plan, v)
            return plan
        }
        func issue(_ why: String) -> Problem { Problem(line: 1, why: why, file: "survey test") }
        for bad in [
            "floors 3 3 4", "row 2 balcony running 1 6 5 9", "row 2 at 1x", "row 1 at 3 2", "row 2 at 2x2 3",
            "row 3 grid 4 balcony rail only 5",
            "row * grid 2 balcony running 1 13", "row * grid 3 width 3.9 balcony single",
            "row 1 height 3.2", "row 1 balcony rail pattern cast", "row 1 grid 3 width 1\npipe 6",
            "door 2 1\ngate 3 3", "door 2 1\nshop 2 3 dbebff", "shop 6 4 113322 kind unknown",
            "bay 4 width 2 depth 0.7 rows 1 4", "bay 3 width 2 depth 1 rows 1 2\nrow * at 4 width 1",
            "course 4 0.3\ncourse 4.2 0.2", "panel 1 5 1 5 brick aabbcc\npanel 3 7 4 6 plaster ffffff",
            "roof flat\ndormers round", "dormers square width 2 count 8", "chimney left 2\nchimney left 3",
            "wall brick 00zz00", "crown dome at 1 width 3", "grooves rows 2 1", "relief mask along 1 1 3 width 1"
        ] {
            do { _ = try fit(bad) } catch let e as Problem {
                if e.file == "test.txt" && e.line > 0 && !e.why.isEmpty { continue }
                throw e
            }
            throw issue("accepted \(bad)")
        }
        let plan = try fit(
            """
            wall brick fceadc
            row * at 2x1.2 6x0.8 10 width 1 frame stone balcony rail pattern geometric
            row 1 balcony single only 1 3
            row 2 balcony running 1 11 pattern stone
            row 3 window studio blind 1
            shop 3 4 133224 kind cafe arch awning 84101b
            door 8 2 3 arch 374532 canopy
            bay 6 width 2 depth 0.7 rows 2 3 iron
            dormers round width 1 count 3
            """)
        let levels = try fit("floors 3 4 3 2.5\nrow * at 3 9 width 1").observed!.storeys
        guard levels == [4, 3, 2.5] else { throw issue("storeys of their own height") }
        let b = plan.observed!, r = b.row(1)
        guard plan.axes == [2, 6, 10], r.width(1, 0) == 1.2, r.width(2, 0) == 0.8, !r.selected(2), r.pattern == .geometric,
            plan.items.first?.entry?.canopy == true, plan.items.last?.shop?.surround == .stone
        else { throw issue("row or entrance inheritance") }
        let target = b.colour!
        for mat in [M.brick, .plaster, .plain, .ashlar] {
            let tone = target / TownFront.albedo(mat)
            let mesh = Mesh()
            mesh.wind = -1
            _ = mesh.add(.zero, V3(0, 0, 1), .zero, tone)
            let pv = Geo.pack(mesh.v[0], mat.rawValue)
            let scale: Float = (pv.aux >> 9 & 127) == 126 ? 8 : 1
            let c = V3(Float(pv.c & 255), Float(pv.c >> 8 & 255), Float(pv.c >> 16 & 255)) / 255
            if abs(c * c * scale * TownFront.albedo(mat) - target).max() > 0.014 { throw issue("clipped \(mat) paint") }
        }
        for part in FrontPart.all {
            for level in 0...2 {
                let m = Mesh()
                part.draw(m, level)
                guard m.faces > 0, m.v.allSatisfy({ $0.px.isFinite && $0.py.isFinite && $0.pz.isFinite }),
                    m.idx.joined().allSatisfy({ Int($0) < m.v.count })
                else { throw issue("bad mesh for \(part), level \(level)") }
                // The four reveal edges at the back must meet the pane exactly.
                if case .sash = part {
                    let ids = m.idx[M.window.rawValue]
                    let corners = Set(
                        ids.map { i in
                            let p = m.v[Int(i)]
                            return V3(p.px, p.py, p.pz)
                        })
                    let reveal = Mesh()
                    FrontPart.jamb(.none).draw(reveal, level)
                    let back = Set(reveal.v.filter { $0.pz < -0.17 }.map { V3($0.px, $0.py, $0.pz) })
                    if ids.count != 6 || corners.count != 4 || corners != back { throw issue("open sash at level \(level)") }
                }
            }
        }
    }
}

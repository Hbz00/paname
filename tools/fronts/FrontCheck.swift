import Foundation
import simd

// Linked only into the offline checks. No device, game, or texture baking.
enum FrontCheck {
    static func run(_ args: [String]) {
        do { try check(args) } catch {
            FileHandle.standardError.write(Data("FAIL \(error)\n".utf8))
            exit(1)
        }
    }
    static func check(_ args: [String]) throws {
        try FrontSurvey.trials()
        let every = args.last == "--all", args = every ? Array(args.dropLast()) : args
        if every { FrontSurvey.faults = [] }
        let path = FrontSurvey.desk
        let start = Date()
        let blocks = try FrontSurvey.read(path)
        print("Read \(blocks.count) fronts in \(-start.timeIntervalSinceNow*1000) ms")
        guard let name = args.first else {
            print("SKIP map matching (install plans/sixth-1.plan or set PANAME_PLAN)")
            return
        }
        guard let file = PlanFile.open(URL(fileURLWithPath: name)) else { throw FrontSurvey.Problem(line: 1, why: "cannot open \(name)") }
        let out = URL(fileURLWithPath: ".out/fronts")
        // Batch export for plates. An empty request still refreshes the survey index.
        let plates = args.count == 3 && args[1] == "--plates"
        var requested = Set<String>(), index = "", streets = ""
        if plates {
            requested = Set(try String(contentsOfFile: args[2], encoding: .utf8).components(separatedBy: .newlines))
        }
        let export = args.count > 1, bounds = args.dropFirst().compactMap { Float($0) }
        if export {
            guard plates || bounds.count == 4 else { throw FrontSurvey.Problem(line: 1, why: "expected minX minZ maxX maxZ") }
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        }
        let places = file.places.sorted(by: <), graph = TownGraph(file)
        let raw = Many.map(places.count, part: 1) { i -> (PlanTile, TownLay) in
            let t = file.tile(places[i].0, places[i].1)!
            return (t, TownLay(t, lanes: []))
        }
        let lays = Dictionary(uniqueKeysWithValues: raw.map { (PlanFile.key($0.0.x, $0.0.z), $0.1) })
        func lay(_ p: V2) -> (TownLay?, V2) {
            let o = floor(p / 256)
            return (lays[PlanFile.key(Int(o.x), Int(o.y))], p - o * 256)
        }
        let fixed = Many.map(raw.count, part: 1) { i -> PlanTile in
            var t = raw[i].0
            _ = TownMend.mend(
                &t,
                what: {
                    let (l, q) = lay($0)
                    return l?.what(q)
                },
                high: {
                    let (l, q) = lay($0)
                    return l?.at(q, 0)
                })
            return t
        }
        var hits = [Int](repeating: 0, count: blocks.count), runs = "", total = 0
        let kit = Town.HouseKit(World(), preview: true)
        for (i, var t) in fixed.enumerated() {
            if export {
                for l in t.lines where l.kind == .wall || l.kind == .fence {
                    runs += "\(l.kind) " + l.p.map { "\(Double($0.x)/1000),\(Double($0.y)/1000)" }.joined(separator: " ") + "\n"
                }
            }
            for j in try FrontSurvey.attach(&t) { hits[j] += 1 }
            let origin = V2(Float(t.x), Float(t.z)) * 256, lay = raw[i].1
            func local(_ p: MM) -> V2 { V2(Float(p.x - t.lo.x) / 1000, Float(p.y - t.lo.y) / 1000) }
            func foot(_ p: V2) -> Float { TownFront.ground(p, lay, t) }
            func near(_ p: V2) -> (Int, Float) {
                guard let n = graph.nearest(p, reach: 2) else { return (0, 2) }
                let e = graph.edges[n.0]
                return (Int(e.cls), max(n.2 - e.wide / 2, 0))
            }
            for house in t.houses where house.home && (export || !house.fronts.isEmpty) {
                // Check a monument as the game builds it, with the wall behind its porch. The export keeps the outline of the plan.
                var h = house
                if let great = Monument.of(house) {
                    if export { h.fronts = [:] } else { h = great.plain(house) }
                }
                if export {
                    for ring in h.rings {
                        runs += "ring \(h.id) " + ring.map { "\(Double($0.x)/1000),\(Double($0.y)/1000)" }.joined(separator: " ") + "\n"
                    }
                }
                if Monument.of(house)?.own == true { continue }
                var issue: Error?
                // A church or a courtyard block can have dozens of runs sharing
                // one expensive pitched roof. Validation alone needs no roof.
                var cached: PlotHouse?
                TownFront.layouts(h, local, origin, foot, near) { n, plan, v, walk, main in
                    let r = plan.run, c = r.at(r.W / 2) + origin
                    do {
                        if let b = plan.observed { try b.validate(plan, v) }
                        guard export || plan.observed != nil else { return }
                        let a = r.p[0] + origin, b = r.p.last! + origin
                        total += 1
                        if export {
                            runs += "\(h.id) \(n) \(c.x) \(c.y) \(a.x) \(a.y) \(b.x) \(b.y) \(r.W) \(v.eaves-v.foot) \(h.floors) \(h.age)\n"
                        }
                        let key = "\(h.id).\(n)"
                        if plates {
                            let points = r.p.reversed().map { "\($0.x + origin.x),\($0.y + origin.y)" }
                            index +=
                                "\(key) \(h.more?.year ?? 0) \(h.age) \(h.floors) \(plan.observed.map { "\($0.file):\($0.line)" } ?? "-") "
                            index += points.joined(separator: " ") + "\n"
                            // The street a side looks at, to file its entry under that name.
                            let q = r.at(r.W / 2, 4) + origin, name = graph.nearest(q, reach: 2).map { Int(graph.edges[$0.0].name) } ?? -1
                            streets += "\(key)\t\(graph.names.indices.contains(name) ? graph.names[name] : "")\n"
                        }
                        let wanted =
                            plates
                            ? requested.contains(key)
                            : export && c.x >= bounds[0] && c.x <= bounds[2] && c.y >= bounds[1] && c.y <= bounds[3]
                        guard wanted || plan.observed != nil else { return }
                        if wanted && cached == nil { cached = PlotHouse(h, floor: Double(h.base)) }
                        let plot = cached
                        let look = plan.dressed(HouseLook(h))
                        let f = TownFront(
                            run: r, v: v, plan: plan, look: look, H: kit, walk: walk, seed: look.seed &+ UInt64(n & 63),
                            low: plan.feet.min()!,
                            steep: plot.map { TownFront.slope(h, $0, v) } ?? 0, first: main,
                            roof: { q in
                                plot.map { TownFront.roofHeight(q, $0, local) } ?? v.eaves
                            },
                            entry: .init(tile: 0, house: h.id, run: n, index: 0), inUse: true, lay: lay)
                        if let b = plan.observed {
                            try checkWall(f, b)
                            for i in plan.items where i.kind == .window || i.entry != nil {
                                let opening = f.hole(i)
                                if opening.3 > v.y1 + 0.01 {
                                    throw b.problem("opening above ground storey at \(r.W-i.s) m")
                                }
                            }
                        }
                        guard wanted else { return }
                        if plates {
                            try triangles(f, plot!, local, out.appendingPathComponent(key + ".mesh"))
                            return
                        }
                        try preview(f, plot!, local, out.appendingPathComponent("\(h.id).\(n)-game.svg"))
                    } catch {
                        // One fault per side when all are wanted.
                        if every, let p = error as? FrontSurvey.Problem { FrontSurvey.faults!.append(p) } else { issue = error }
                    }
                }
                if let issue = issue as? FrontSurvey.Problem { try FrontSurvey.refuse(issue) } else if let issue { throw issue }
            }
        }
        for i in hits.indices where hits[i] != 1 {
            try FrontSurvey.refuse(blocks[i].problem("found \(hits[i]) fronts at \(blocks[i].point)"))
        }
        for p in FrontSurvey.faults ?? [] { print("FAULT \(p)") }
        if export {
            if plates {
                try index.write(to: out.appendingPathComponent("index.txt"), atomically: true, encoding: .utf8)
                try streets.write(to: out.appendingPathComponent("streets.txt"), atomically: true, encoding: .utf8)
            }
            try runs.write(to: out.appendingPathComponent("runs"), atomically: true, encoding: .utf8)
            print("\(total) street fronts")
        }
        print("PASS \(blocks.count) unique matches and fitted openings")
    }

    // Unroll the actual lattice by its coordinates along the street. The
    // openings and the remaining triangles must tile the whole rectangle.
    static func checkWall(_ f: TownFront, _ b: FrontSurvey) throws {
        func area(_ holes: [(Float, Float, Float, Float)], _ bottom: Float, _ top: Float) throws {
            if top <= bottom { return }
            let m = Mesh()
            f.lattice(m, holes, [bottom, top], .plain, dirt: { _, _ in 0 }) { _, _ in .zero }
            let ids = m.idx[M.plain.rawValue]
            func p(_ j: Int) -> V2 {
                let v = m.v[Int(ids[j])]
                return V2(v.u, v.v)
            }
            var sum: Double = 0
            for i in stride(from: 0, to: ids.count, by: 3) {
                let a = p(i + 1) - p(i), d = p(i + 2) - p(i)
                sum += Double(abs(a.x * d.y - a.y * d.x)) / 2
            }
            for (l, r, y, t) in holes {
                sum += Double(r - l) * Double(min(t, top) - max(y, bottom))
            }
            let expected = Double(f.W) * Double(top - bottom)
            if abs(sum - expected) > max(0.015, expected * 0.0001) {
                throw b.problem("gap or overlap of \(sum-expected) square metres above \(bottom)")
            }
        }
        try area(f.plan.items.map(f.hole), f.low - 0.6, f.v.y1)
        if !f.v.floors.isEmpty {
            let holes = f.panes().map { ($0.s - $0.w / 2, $0.s + $0.w / 2, $0.y, $0.y + $0.tall) }
            try area(holes, f.v.y1, f.v.eaves)
        }
        let m = Mesh()
        f.drawn(m)
        if m.faces == 0 || m.v.contains(where: { !$0.px.isFinite || !$0.py.isFinite || !$0.pz.isFinite }) {
            throw b.problem("invalid painted mesh")
        }
    }

    // Orthographic elevation of the actual painted mesh. Sort into back-to-front
    // order before dropping depth. Flat colours stand for procedural materials.
    static func painted(_ f: TownFront, _ plot: PlotHouse, _ local: (MM) -> V2) -> Mesh {
        let mesh = Mesh()
        f.drawn(mesh)
        for q in plot.roof {
            mesh.triangle(
                v3(local(q.a), Float(q.ya) / 100), v3(local(q.b), Float(q.yb) / 100),
                v3(local(q.c), Float(q.yc) / 100), .slate, V3(0.19, 0.22, 0.24))
        }
        return mesh
    }

    // Unfold vertices onto the same cumulative distance as the survey ruler.
    // Keep the material and depth so the compositor can trace visible boundaries
    // without drawing triangle diagonals or guessing the shape of an opening.
    static func triangles(_ f: TownFront, _ plot: PlotHouse, _ local: (MM) -> V2, _ url: URL) throws {
        let mesh = painted(f, plot, local), r = f.run
        var lines = ""
        for mat in M.allCases {
            let indices = mesh.idx[mat.rawValue]
            for j in stride(from: 0, to: indices.count, by: 3) {
                let v = mesh.v[Int(indices[j])]
                var c = V3(v.r, v.g, v.b)
                if [.facadeH, .facadeM, .facadeF, .shop].contains(mat) { c = V3(0.045, 0.075, 0.095) }
                if mat == .brick { c *= V3(0.39, 0.20, 0.13) }
                let layer = mat == .slate ? 0 : mat == .iron ? 2 : 1
                lines += "\(layer) \(c.x) \(c.y) \(c.z)"
                for i in indices[j..<j + 3] {
                    let t = mesh.v[Int(i)], q = V2(t.px, t.pz)
                    var best = Float.infinity, x: Float = 0, depth: Float = 0
                    for k in r.pieces.indices {
                        let p = closestOnSeg(r.p[k], r.p[k + 1], q).0
                        if dist(p, q) < best {
                            best = dist(p, q)
                            x = r.W - r.s[k] - dist(p, r.p[k])
                            depth = simd_dot(q - p, -perp(r.dir(k)))
                        }
                    }
                    lines += " \(x) \(t.py-f.v.foot) \(depth)"
                }
                lines += "\n"
            }
        }
        try lines.write(to: url, atomically: true, encoding: .utf8)
    }

    static func preview(_ f: TownFront, _ plot: PlotHouse, _ local: (MM) -> V2, _ url: URL) throws {
        let mesh = painted(f, plot, local)
        let d = norm(f.run.p.first! - f.run.p.last!), p = f.run.p.last!, o = perp(d), h = f.v.eaves - f.v.foot + 4
        var polygons = [(Float, String)]()
        func rgb(_ c: V3) -> String {
            let q = [c.x, c.y, c.z].map { Int(sqrt(clampf($0, 0, 1)) * 255) }
            return "rgb(\(q[0]),\(q[1]),\(q[2]))"
        }
        for mat in M.allCases {
            let indices = mesh.idx[mat.rawValue]
            for j in stride(from: 0, to: indices.count, by: 3) {
                var depth: Float = 0
                let pts = indices[j..<j + 3].map { index -> String in
                    let v = mesh.v[Int(index)], q = V2(v.px, v.pz) - p
                    // Sort relative to the local wall. A long elevation may
                    // recede by more than the depth of an entire balcony.
                    let pos = V2(v.px, v.pz)
                    var delta = simd_dot(q, o), best = Float.infinity
                    for k in f.run.pieces.indices {
                        let a = f.run.p[k], e = f.run.p[k + 1]
                        let offset = pos - closestOnSeg(a, e, pos).0
                        let d2 = simd_length_squared(offset)
                        if d2 < best {
                            best = d2
                            delta = simd_dot(offset, -perp(f.run.dir(k)))
                        }
                    }
                    depth += delta
                    return "\(simd_dot(q,d)),\(h+f.v.foot-v.py)"
                }
                let v = mesh.v[Int(indices[j])]
                var c = V3(v.r, v.g, v.b)
                if [.facadeH, .facadeM, .facadeF, .shop].contains(mat) { c = V3(0.06, 0.09, 0.11) }
                if [.plain, .plaster, .ashlar, .brick, .wood, .canvas].contains(mat) { c *= TownFront.albedo(mat) }
                if mat == .rail { c = V3(0.085, 0.087, 0.089) }
                c *= (0.80 + 0.17 * v.ny + 0.06 * v.nx)
                let col = rgb(c)
                let alpha = mat == .rail ? " opacity='0.57'" : ""
                polygons.append(
                    (depth, "<polygon points='\(pts.joined(separator:" "))' fill='\(col)' stroke='\(col)' stroke-width='.018'\(alpha)/>"))
            }
        }
        var svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 \(f.W) \(h+1)'>"
        svg += polygons.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "\n")
        for i in 0...Int(f.W) {
            svg += "<text x='\(i)' y='\(h+0.6)' font-size='.4'>\(i)</text>"
        }
        try (svg + "</svg>").write(to: url, atomically: true, encoding: .utf8)
    }
}

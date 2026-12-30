import Foundation
import simd

/// Observations belong to a street side, even for corner houses. Only the roof is shared.
struct FrontSurvey {
    enum Wall: String { case ashlar, plaster, brick, pale, concrete, curtain }
    enum Head: String { case straight, round, low }
    enum Balcony: String { case none, rail, single, running }
    enum Roof: String { case mansard, tile, zinc, flat }
    enum Dormer: String { case gable, square, round, none }
    enum Boundary: String { case blind, railing, hedge }
    enum Pattern: String, CaseIterable { case bars, scrolls, rings, geometric, modern, stone }
    enum Frame: String { case none, flat, moulded, stone }
    enum Hood: String, CaseIterable { case none, flat, triangle, arch, key }
    enum Window: String { case normal, ribbon, studio, blind, arcade }
    enum Order: String, CaseIterable { case doric, ionic, corinthian }
    enum Crown: String, CaseIterable { case dome, turret, gable, pediment }
    enum Relief: String, CaseIterable { case garland, mask, cartouche, console, frieze }
    enum Surround: String { case timber, stone }
    enum Side: String { case left, right }
    struct Shop {
        var at: Float, width: Float, colour: V3, awning: V3? = nil, surround: Surround = .timber, trade = 0, arch = false
        static let trades = [
            "boutique": 0, "vacant": 1, "atelier": 3, "bakery": 9, "pastry": 10, "grocery": 12, "butcher": 14,
            "wine": 16, "cheese": 17, "icecream": 18, "fashion": 21, "shoes": 28, "jeweller": 30, "pharmacy": 31, "perfume": 32,
            "optician": 33, "antiques": 37, "books": 38, "press": 40, "gallery": 42, "tobacco": 45, "flowers": 49,
            "restaurant": 50, "brasserie": 52, "cafe": 54, "hotel": 57, "hair": 59, "bank": 68
        ]
    }
    struct Bay {
        var x: Float, width: Float, depth: Float, rows: ClosedRange<Int>, surround: Metal
        enum Metal: String { case stone, iron }
    }
    struct Panel { var a: Float, b: Float, bottom: Float, top: Float, wall: Wall, colour: V3 }
    struct Band { var y: Float, height: Float, colour: V3? }
    struct Ornament { var kind: Relief, x: Float, y: Float, width: Float, end: Float? }
    struct Pier { var x: Float, width: Float, bottom: Float, top: Float, order: Order? = nil, fluted = false }
    struct Overhang { var reach: Float, colour: V3? }
    struct Cap { var kind: Crown, x: Float, width: Float }
    struct Stack { var side: Side, distance: Float }
    struct Door {
        var at: Float, width: Float, height: Float?, gate: Bool, head: Head?, colour: V3?, carved: Bool, canopy: Bool = false,
            arch: Bool = false, barred: Bool = false
    }
    enum Axes {
        case positions([Float]), regular(Int, Float?)
        func centres(_ width: Float) -> [Float] {
            switch self {
            case .positions(let xs): return xs.reversed().map { width - $0 }
            case .regular(let n, let pitch):
                let step = pitch ?? width / Float(n)
                return (0..<n).map { width / 2 + (Float($0) - Float(n - 1) / 2) * step }
            }
        }
    }
    struct Row {
        var axes: Axes?, width: Float?, height: Float?, sill: Float?, head: Head?, bars: Bool?, panes: Bool?
        var shutters: Bool?, paint: V3?, balcony: Balcony?
        var folding: Bool?, frame: Frame?, hood: Hood?, joinery: V3?, trim: V3?, window: Window?, pattern: Pattern?
        var spans: [ClosedRange<Float>] = [], only: [Int]?, blind: [Int]?, widths: [Int: Float] = [:]
        func width(_ index: Int, _ fallback: Float) -> Float { widths[index] ?? width ?? fallback }
        func runs(_ w: Float) -> [ClosedRange<Float>] { spans.isEmpty ? [0...w] : spans }
        func selected(_ index: Int) -> Bool { only?.contains(index) ?? true }
        var detailed: Bool {
            frame != nil || hood != nil || joinery != nil || window != nil || folding != nil || pattern != nil
                || balcony == .rail || only != nil || !spans.isEmpty || blind != nil || !widths.isEmpty
        }
    }
    var line: Int, point: V2, file = "fronts"
    var shops: [Shop] = [], bays: [Bay] = [], panels: [Panel] = [], bands: [Band] = [], piers: [Pier] = []
    var caps: [Cap] = [], ornaments: [Ornament] = [], stacks: [Stack] = [], pipes: [Float] = []
    var grooves: ClosedRange<Int>?, corners: Bool?, roofHeight: Float?, setback: Float?, dormerWidth: Float?, dormerAxes: Axes?
    var wall: Wall?, colour: V3?, base: Float?, stone: V3?, courses: Int?, crown: Bool?
    var lift: Float?  // the real cornice against the one of the plan
    var storeys = [Float](), floors: Int?, ground: Float?, roof: Roof?, dormer: Dormer?
    var rows: [Int: Row] = [:], doors: [Door] = [], clear = false, vents = false
    var boundary: Boundary?, height: Float?, rail: Float?, overhang: Overhang?, parapet: Pattern?
    // Inserting an opening can change item indices used for the address book.
    var replacesEntries: Bool { clear || !shops.isEmpty || !doors.isEmpty || rows[0]?.axes != nil }
    func row(_ n: Int) -> Row {
        var r = rows[n] ?? Row()
        guard n > 0, let all = rows[-1] else { return r }
        if r.axes == nil { r.widths = all.widths }
        if r.balcony == nil {
            r.spans = all.spans
            r.only = r.only ?? all.only
        }
        if r.shutters == nil {
            r.folding = all.folding
            r.paint = all.paint
        }
        r.pattern = r.pattern ?? all.pattern
        r.trim = r.trim ?? (r.frame == nil ? all.trim : nil)
        r.frame = r.frame ?? all.frame
        r.hood = r.hood ?? all.hood
        r.joinery = r.joinery ?? all.joinery
        r.window = r.window ?? all.window
        r.blind = r.blind ?? all.blind
        r.axes = r.axes ?? all.axes
        r.width = r.width ?? all.width
        r.height = r.height ?? all.height
        r.sill = r.sill ?? all.sill
        r.head = r.head ?? all.head
        r.bars = r.bars ?? all.bars
        r.panes = r.panes ?? all.panes
        r.shutters = r.shutters ?? all.shutters
        r.balcony = r.balcony ?? all.balcony
        return r
    }
    var hasDetails: Bool {
        !doors.isEmpty || !rows.isEmpty || !shops.isEmpty || !bays.isEmpty || !bands.isEmpty || !piers.isEmpty
            || !panels.isEmpty || !pipes.isEmpty || !caps.isEmpty || !ornaments.isEmpty || !stacks.isEmpty
    }
    struct Problem: Error, CustomStringConvertible {
        var line: Int, why: String, file = "fronts"
        var description: String { "\(file):\(line): \(why)" }
    }
    func problem(_ why: String) -> Problem { Problem(line: line, why: why, file: file) }
    /// Offline checks can list every fault instead of stopping at the first. nil: stop.
    nonisolated(unsafe) static var faults: [Problem]?
    static func refuse(_ p: Problem) throws {
        if faults == nil { throw p }
        faults!.append(p)
    }
    /// Reads block by block and leaves out the faulty ones.
    private static func sift(_ data: Data, _ file: String) -> [Self] {
        var out = [Self](), first = 0, block = [Substring]()
        func close(_ next: Int) {
            do {
                for var b in try parse(Data(block.joined(separator: "\n").utf8), file) {
                    b.line += first
                    out.append(b)
                }
            } catch let p as Problem { faults!.append(Problem(line: p.line + first, why: p.why, file: file)) } catch {}
            (first, block) = (next, [])
        }
        for (i, l) in String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if l.hasPrefix("front ") { close(i) }
            block.append(l)
        }
        close(0)
        return out
    }

    static func read(_ url: URL) throws -> [Self] {
        if url.pathExtension == "txt" {
            let data = try Data(contentsOf: url)
            return faults == nil ? try parse(data, url.lastPathComponent) : sift(data, url.lastPathComponent)
        }
        let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var out: [Self] = []
        for file in files { out += try read(file) }
        return out
    }

    // The grammar is ASCII. Skip comments in place, including UTF-8 street names.
    static func parse(_ data: Data, _ file: String) throws -> [Self] {
        var out = [Self](), used = Set<String>()
        var b = Self(line: 0, point: .zero)
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var offset = 0, line = 0, tokens = [String]()
            while offset < bytes.count {
                line += 1
                tokens.removeAll(keepingCapacity: true)
                while offset < bytes.count && bytes[offset] != 10 {
                    if bytes[offset] == 35 {
                        while offset < bytes.count && bytes[offset] != 10 { offset += 1 }
                        break
                    }
                    if bytes[offset] <= 32 {
                        offset += 1
                        continue
                    }
                    let first = offset
                    while offset < bytes.count && bytes[offset] > 32 && bytes[offset] != 35 { offset += 1 }
                    tokens.append(String(decoding: bytes[first..<offset], as: UTF8.self))
                }
                offset += 1
                var words = tokens[...]
                guard let key = words.popFirst() else { continue }
                func bad(_ s: String) -> Problem { Problem(line: line, why: s, file: file) }
                func take(_ s: String) -> Bool {
                    if words.first != s { return false }
                    words.removeFirst()
                    return true
                }
                func need(_ s: String) throws { if !take(s) { throw bad("expected \(s) in \(key)") } }
                func numeric() -> Bool { words.first?.utf8.first.map { (48...57).contains($0) || $0 == 46 } ?? false }
                func range() throws -> ClosedRange<Int> {
                    let a = try count(0...80), z = try count(a...80)
                    return a...z
                }
                func indices() throws -> [Int] {
                    var list = [Int]()
                    repeat {
                        let k = try count(1...160)
                        if k <= (list.last ?? 0) { throw bad("window numbers must increase") }
                        list.append(k)
                    } while numeric()
                    return list
                }
                func word() throws -> String {
                    guard let w = words.popFirst() else { throw bad("missing value for \(key)") }
                    return w
                }
                func number(_ range: ClosedRange<Float> = 0.01...500) throws -> Float {
                    let s = try word()
                    guard let x = Float(s), range.contains(x) else { throw bad("invalid metres \(s)") }
                    return x
                }
                func count(_ range: ClosedRange<Int>) throws -> Int {
                    let s = try word()
                    guard let n = Int(s), range.contains(n) else { throw bad("invalid count \(s)") }
                    return n
                }
                func choice<T: RawRepresentable>() throws -> T where T.RawValue == String {
                    let s = try word()
                    guard let q = T(rawValue: s) else { throw bad("unknown \(key) value \(s)") }
                    return q
                }
                func colour() throws -> V3 {
                    let s = try word()
                    guard s.utf8.count == 6, s.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0 | 32) }),
                        let c = Int(s, radix: 16)
                    else { throw bad("expected six RGB digits") }
                    func linear(_ n: Int) -> Float { pow(Float(n & 255) / 255, 2.2) }
                    return V3(linear(c >> 16), linear(c >> 8), linear(c))
                }
                /// The colour of painted wood or cloth.
                func paint() throws -> V3 { TownFront.calm(try colour()) }
                if key == "front" {
                    if b.line != 0 { out.append(b) }
                    b = Self(line: line, point: try V2(number(-10000...10000), number(-10000...10000)), file: file)
                    used.removeAll(keepingCapacity: true)
                } else {
                    guard b.line != 0 else { throw bad("start with front x z") }
                    switch key {
                    case "row", "door", "gate", "shop", "bay", "course", "panel", "pilaster", "column", "pipe", "crown", "relief",
                        "chimney":
                        break
                    default: if !used.insert(key).inserted { throw bad("duplicate \(key)") }
                    }
                    if key == "boundary" && (used.subtracting(["wall", "boundary"]).count > 0 || b.hasDetails)
                        || b.boundary != nil && key != "wall"
                    {
                        throw bad("only wall may accompany a boundary")
                    }
                    switch key {
                    case "wall":
                        b.wall = try choice()
                        if !words.isEmpty { b.colour = try colour() }
                    case "base":
                        b.base = try number(0...10)
                        if !words.isEmpty { b.stone = try colour() }
                    case "courses":
                        guard let n = ["none", "thin", "bands"].firstIndex(of: try word()) else { throw bad("unknown course") }
                        b.courses = n
                    case "cornice":
                        let s = try word()
                        guard ["yes", "no"].contains(s) else { throw bad("expected yes or no") }
                        b.crown = s == "yes"
                    case "floors":
                        b.floors = try count(0...80)
                        while !words.isEmpty { b.storeys.append(try number(1.9...10.2)) }
                        if b.storeys.count > 1 && b.storeys.count != b.floors { throw bad("one height, or one for every storey") }
                    case "ground": b.ground = try number(1...12)
                    case "eaves": b.lift = try number(-9...12)
                    case "roof":
                        b.roof = try choice()
                        if !words.isEmpty { b.roofHeight = try number(0.1...12) }
                    case "setback": b.setback = try number(0.4...4)
                    case "dormers":
                        b.dormer = try choice()
                        if b.dormer != Dormer.none {
                            if take("width") { b.dormerWidth = try number(0.55...4) }
                            if take("count") {
                                b.dormerAxes = .regular(try count(1...100), nil)
                            } else if take("at") {
                                var xs = [Float]()
                                repeat { xs.append(try number()) } while numeric()
                                b.dormerAxes = .positions(xs)
                            }
                        }
                    case "corners":
                        if take("yes") {
                            b.corners = true
                        } else {
                            try need("no")
                            b.corners = false
                        }
                    case "grooves": b.grooves = take("rows") ? try range() : 0...80
                    case "course":
                        b.bands.append(Band(y: try number(), height: try number(0.03...2), colour: words.isEmpty ? nil : try colour()))
                    case "panel":
                        b.panels.append(
                            try Panel(
                                a: number(0...500), b: number(), bottom: number(0...500), top: number(), wall: choice(), colour: colour()))
                    case "pilaster":
                        b.piers.append(try Pier(x: number(), width: number(0.15...2), bottom: number(0...500), top: number()))
                    case "column":
                        var p = try Pier(x: number(), width: number(0.15...3), bottom: number(0...500), top: number())
                        p.order = Order.allCases.first { take($0.rawValue) } ?? .doric
                        p.fluted = take("fluted")
                        b.piers.append(p)
                    case "parapet": b.parapet = try choice()
                    case "overhang": b.overhang = Overhang(reach: try number(0.3...4), colour: words.isEmpty ? nil : try colour())
                    case "pipe": b.pipes.append(try number())
                    case "bay":
                        let x = try number()
                        try need("width")
                        let w = try number(1...9)
                        try need("depth")
                        let depth = try number(0.18...2)
                        try need("rows")
                        let rows = try range()
                        if rows.lowerBound < 1 { throw bad("bay starts above ground") }
                        b.bays.append(Bay(x: x, width: w, depth: depth, rows: rows, surround: words.isEmpty ? .stone : try choice()))
                    case "crown":
                        let kind: Crown = try choice()
                        try need("at")
                        let x = try number()
                        try need("width")
                        b.caps.append(Cap(kind: kind, x: x, width: try number(1...16)))
                    case "relief":
                        let kind: Relief = try choice(), along = take("along")
                        if !along { try need("at") }
                        let x = try number(0...500), end = along ? try number() : nil, y = try number()
                        try need("width")
                        b.ornaments.append(Ornament(kind: kind, x: x, y: y, width: try number(0.12...5), end: end))
                    case "chimney": b.stacks.append(try Stack(side: choice(), distance: number(0.9...100)))
                    case "shop":
                        var shop = try Shop(at: number(), width: number(1.2...16), colour: paint())
                        var seen = Set<String>()
                        while !words.isEmpty {
                            let field = try word()
                            if !seen.insert(field).inserted { throw bad("duplicate shop \(field)") }
                            switch field {
                            case "awning": shop.awning = try paint()
                            case "surround": shop.surround = try choice()
                            case "arch": shop.arch = true
                            case "kind":
                                let trade = try word()
                                guard let id = Shop.trades[trade] else { throw bad("unknown trade \(trade)") }
                                shop.trade = id
                            default: throw bad("unknown shop field \(field)")
                            }
                        }
                        if shop.arch { shop.surround = .stone }
                        b.shops.append(shop)
                    case "clear": b.clear = true
                    case "vents": b.vents = true
                    case "boundary":
                        b.boundary = try choice()
                        b.height = try number(0.1...8)
                        if b.boundary != .blind { b.rail = try number(0.2...4) }
                    case "gate", "door":
                        let x = try number(), w = try number()
                        let h: Float? = words.first.flatMap({ Float($0) }) != nil ? try number(0.5...12) : nil
                        let arch = take("arch")
                        let head: Head? = arch ? .round : words.isEmpty || ["canopy", "barred"].contains(words.first!) ? nil : try choice()
                        let col = words.isEmpty || ["canopy", "carved", "barred"].contains(words.first!) ? nil : try colour()
                        let carved = take("carved"), canopy = take("canopy"), barred = take("barred")
                        if w < 0.5 || canopy && key == "gate" { throw bad("invalid width or canopy on gate") }
                        b.doors.append(
                            Door(
                                at: x, width: w, height: h, gate: key == "gate", head: head, colour: col, carved: carved, canopy: canopy,
                                arch: arch, barred: barred))
                    case "row":
                        let n: Int
                        if words.first == "*" {
                            words.removeFirst()
                            n = -1
                        } else {
                            n = try count(0...80)
                        }
                        guard b.rows[n] == nil, !words.isEmpty else { throw bad("duplicate or empty row") }
                        var r = Row(), seen = Set<String>()
                        while !words.isEmpty {
                            let s = try word()
                            guard seen.insert(s).inserted else { throw bad("duplicate \(s)") }
                            switch s {
                            case "grid", "at":
                                guard r.axes == nil else { throw bad("duplicate axes") }
                                if s == "grid" {
                                    let k = try count(1...160)
                                    let pitch: Float? = words.first.flatMap({ Float($0) }) != nil ? try number() : nil
                                    r.axes = .regular(k, pitch)
                                } else {
                                    var xs = [Float]()
                                    repeat {
                                        let value = try word()
                                        let pair = value.split(separator: "x", omittingEmptySubsequences: false)
                                        guard pair.count <= 2, let x = Float(pair[0]), x > (xs.last ?? 0), x <= 500 else {
                                            throw bad("expected increasing positions from the left")
                                        }
                                        xs.append(x)
                                        if pair.count == 2 {
                                            guard let w = Float(pair[1]), (0.1...150).contains(w) else {
                                                throw bad("invalid width in position")
                                            }
                                            r.widths[xs.count] = w
                                        }
                                    } while numeric()
                                    r.axes = .positions(xs)
                                }
                            case "empty":
                                guard r.axes == nil else { throw bad("duplicate axes") }
                                r.axes = .positions([])
                            case "width": r.width = try number(0.1...150)
                            case "height": r.height = try number(0.1...12)
                            case "sill": r.sill = try number(0...10)
                            case "head": r.head = try choice()
                            case "balcony":
                                r.balcony = try choice()
                                while r.balcony == .running && numeric() {
                                    let a = try number(0...500), z = try number()
                                    if z - a < 0.6 || a < (r.spans.last?.upperBound ?? 0) {
                                        throw bad("running balcony needs separate increasing pairs")
                                    }
                                    r.spans.append(a...z)
                                }
                            case "only": r.only = try indices()
                            case "pattern": r.pattern = try choice()
                            case "frame":
                                r.frame = try choice()
                                if let c = words.first, c.count == 6, UInt32(c, radix: 16) != nil { r.trim = try colour() }
                            case "above": r.hood = try choice()
                            case "joinery": r.joinery = try colour()
                            case "window": r.window = try choice()
                            case "blind": r.blind = try indices()
                            case "shutters":
                                r.shutters = words.first != "none"
                                if r.shutters == true {
                                    if take("folding") { r.folding = true } else if take("open") { r.folding = false }
                                    r.paint = try paint()
                                } else {
                                    words.removeFirst()
                                }
                            case "bars", "panes":
                                let q = try word()
                                guard ["yes", "no"].contains(q) else { throw bad("expected yes or no") }
                                if s == "bars" { r.bars = q == "yes" } else { r.panes = q == "yes" }
                            default: throw bad("unknown row field \(s)")
                            }
                        }
                        b.rows[n] = r
                    default: throw bad("unknown field \(key)")
                    }
                }
                if !words.isEmpty { throw bad("extra value for \(key)") }
            }
        }
        if b.line != 0 { out.append(b) }
        for b in out {
            if let r = b.rows[0], r.balcony != nil || r.only != nil || r.pattern != nil { throw b.problem("balconies start on row 1") }
            if b.roof == .flat, let d = b.dormer, d != .none { throw b.problem("dormers on flat roof") }
            if let n = b.floors, b.rows.keys.contains(where: { $0 > n }) { throw b.problem("unknown floor") }
        }
        return out
    }
}

extension FrontSurvey {
    /// Where the measured fronts lie outside the app. PANAME_FRONTS tries out another folder.
    static let desk = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PANAME_FRONTS"] ?? "content/fronts")
    static let book: [Self] = {
        let app = Bundle.main.bundleURL.pathExtension == "app"
        do { return try read(app ? Bundle.main.resourceURL!.appendingPathComponent("fronts") : desk) } catch {
            fatalError(String(describing: error))
        }
    }()
    /// one place on every front with a covered walk
    static let arcades = book.filter { $0.rows[0]?.window == .arcade }.map(\.point)
    // Limit the search to houses whose bounding box contains a pin. A front often
    // crosses a tile edge. Only its owner should count, wherever the pin falls.
    static let pins: [Int: [Int]] = {
        var result = [Int: [Int]]()
        for (i, b) in book.enumerated() {
            let p = floor(b.point / 32)
            for x in -1...1 { for z in -1...1 { result[PlanFile.key(Int(p.x) + x, Int(p.y) + z), default: []].append(i) } }
        }
        return result
    }()
    static func near(_ points: [MM]) -> [Int] {
        guard let a = points.first else { return [] }
        var lo = V2(Float(a.x), Float(a.y)), hi = lo
        for p in points.dropFirst() {
            let q = V2(Float(p.x), Float(p.y))
            lo = simd_min(lo, q)
            hi = simd_max(hi, q)
        }
        lo /= 1000
        hi /= 1000
        let start = floor(lo / 32), end = floor(hi / 32)
        var found = [Int]()
        for x in Int(start.x)...Int(end.x) {
            for z in Int(start.y)...Int(end.y) {
                guard let ids = pins[PlanFile.key(x, z)] else { continue }
                for i in ids {
                    let q = book[i].point
                    if q.x >= lo.x - 0.35, q.x <= hi.x + 0.35, q.y >= lo.y - 0.35, q.y <= hi.y + 0.35, !found.contains(i) {
                        found.append(i)
                    }
                }
            }
        }
        return found
    }
    static func attach(_ tile: inout PlanTile) throws -> [Int] {
        let origin = V2(Float(tile.x), Float(tile.z)) * 256
        func local(_ p: MM) -> V2 { V2(Float(p.x - tile.lo.x), Float(p.y - tile.lo.y)) / 1000 }
        var matched = [Int]()
        for i in tile.houses.indices where tile.houses[i].home {
            let h = tile.houses[i]
            let ids = near(h.rings[0])
            if ids.isEmpty || Monument.of(h)?.own == true { continue }
            let runs = FrontRun.of(h.rings.map { $0.map(local) }, h.sides.map { $0.map(\.kind) })
            // Behind the porch of a monument the wall stands further back and may have fewer corners. The front goes by its side of the outline.
            let set = Monument.of(h).map { $0.plain(h) }.map { q in
                FrontRun.of(q.rings.map { $0.map(local) }, q.sides.map { $0.map(\.kind) })
            }
            func place(_ n: Int) -> Int? {
                guard let set else { return n }
                let longest = runs[n].pieces.max { $0.long < $1.long }!
                return set.firstIndex { q in
                    abs(q.W - runs[n].W) < 0.3 && q.pieces.contains { $0.ring == longest.ring && $0.side == longest.side }
                }
            }
            var roof: Roof?, rise: Float?, lift: Float?
            for (n, r) in runs.enumerated() {
                for j in ids {
                    let b = book[j], p = b.point - origin
                    if b.boundary != nil { continue }
                    guard
                        r.pieces.indices.contains(where: { k in
                            let q = closestOnSeg(r.p[k], r.p[k + 1], p).0
                            return dist(q, p) < 0.35 && dist(q, r.p[0]) > 0.1 && dist(q, r.p.last!) > 0.1
                        })
                    else { continue }
                    guard let at = place(n) else {
                        matched.append(j)
                        continue
                    }
                    if tile.houses[i].fronts[at] != nil {
                        if set == nil { try refuse(b.problem("duplicate front")) }
                        matched.append(j)
                        continue
                    }
                    for stack in b.stacks where stack.place(r, h, local) == nil {
                        try refuse(b.problem("chimney needs a long enough party wall at the \(stack.side) end"))
                    }
                    if let d = b.lift {
                        if let lift, abs(lift - d) > 0.01 { try refuse(b.problem("conflicting eaves")) }
                        lift = d
                    }
                    if let style = b.roof {
                        if let roof, roof != style { try refuse(b.problem("conflicting roofs")) }
                        if let height = b.roofHeight {
                            if let rise, rise != height { try refuse(b.problem("conflicting roof heights")) }
                            rise = height
                        }
                        roof = style
                    }
                    tile.houses[i].fronts[at] = j
                    matched.append(j)
                }
            }
            if let lift {
                let d = max(Int((lift * 100).rounded()), 250 - h.tall)
                tile.houses[i].tall += d
                if (h.more?.top ?? 0) > 0 { tile.houses[i].more!.top += d }
            }
            if let roof {
                let code = roof == .tile || roof == .zinc ? 2 : roof == .mansard ? 1 : 3
                tile.houses[i].roof = code
                tile.houses[i].roofRise = rise.map { Double($0) * 100 }
            }
            for j in tile.houses[i].fronts.values where book[j].dormerAxes != nil {
                if tile.houses[i].roof == 3 || (rise ?? 3) < 1.2 { try refuse(book[j].problem("no room for dormers on this roof")) }
            }
        }
        for i in tile.lines.indices {
            let line = tile.lines[i]
            guard (line.kind == .wall || line.kind == .fence), line.p.count > 1 else { continue }
            for j in near(line.p) where book[j].boundary != nil {
                let pin = book[j].point - origin
                let count = line.closed ? line.p.count : line.p.count - 1
                if (0..<count).contains(where: { k in
                    let a = local(line.p[k]), b = local(line.p[(k + 1) % line.p.count])
                    return dist(closestOnSeg(a, b, pin).0, pin) < 0.35
                }) {
                    if tile.lines[i].boundary != nil { throw book[j].problem("duplicate boundary") }
                    tile.lines[i].boundary = j
                    // Lines crossing the tile edge are sent to both builders.
                    if pin.x >= 0 && pin.y >= 0 && pin.x < 256 && pin.y < 256 { matched.append(j) }
                }
            }
        }
        return matched
    }
    /// What another side of the same house shares with this one.
    var kin: Self? {
        guard wall != nil || colour != nil else { return nil }
        var k = Self(line: line, point: point, file: file)
        (k.wall, k.colour, k.base, k.stone) = (wall, colour, base, stone)
        (k.courses, k.crown, k.ground, k.floors, k.storeys) = (courses, crown, ground, floors, storeys)
        return k
    }
    func apply(_ plan: inout FrontPlan, _ v: inout HouseLevels, _ foot: (V2) -> Float) {
        plan.observed = self
        let w = plan.run.W, all = rows[-1]
        if let a = all?.axes { plan.axes = a.centres(w) }
        if let width = all?.width { plan.wide = width }
        if ground != nil || floors != nil {
            let n = floors ?? v.floors.count
            v.y1 = n == 0 ? v.top : ground.map { v.foot + $0 } ?? v.y1
            // Measured storeys keep their proportions between the ground floor and the eaves of the plan.
            let rises = storeys.count == n ? storeys : Array(repeating: 1, count: n), old = v.floors
            let unit = (v.top - v.y1) / max(1, rises.reduce(0, +))
            var y = v.y1
            v.floors = rises.enumerated().map { k, rise in
                let step = rise * unit, t = old.indices.contains(k) ? min(step - 0.3, old[k].tall) : step * 0.64
                defer { y += step }
                return HouseLevels.Floor(y: y, h: step, sill: (step - t) * 0.45, tall: t, bal: old.indices.contains(k) && old[k].bal)
            }
        }
        for i in v.floors.indices {
            let r = row(i + 1)
            var f = v.floors[i]
            if let a = r.balcony { f.bal = a == .running }
            if let h = r.height { f.tall = h }
            f.sill = r.sill ?? (f.bal && r.spans.isEmpty || r.balcony == .single && r.only == nil ? 0.12 : min(f.sill, f.h - f.tall - 0.1))
            v.floors[i] = f
        }
        if clear { plan.items = [] }
        for shop in shops {
            let s = w - shop.at
            plan.items.removeAll { $0.shop == nil && abs($0.s - s) < ($0.w + shop.width) / 2 }
            plan.items.append(.init(kind: .shop, s: s, w: shop.width, foot: foot(plan.run.at(s, 0.35)), trade: shop.trade, shop: shop))
        }
        if let a = rows[0]?.axes {
            plan.items.removeAll { $0.kind == .window }
            let xs = a.centres(w)
            for (k, s) in xs.enumerated() {
                plan.items.append(
                    .init(kind: .window, s: s, w: row(0).width(xs.count - k, min(plan.wide, 1.05)), foot: foot(plan.run.at(s, 0.35))))
            }
        } else if let width = rows[0]?.width {
            for k in plan.items.indices where plan.items[k].kind == .window { plan.items[k].w = width }
        }
        for d in doors {
            let s = w - d.at
            if !clear {
                plan.items.removeAll {
                    $0.entry == nil && ($0.kind == .gate || $0.kind == .door || ($0.kind == .window && rows[0]?.axes == nil))
                        && abs($0.s - s) < ($0.w + d.width) / 2
                }
            }
            plan.items.append(.init(kind: d.gate ? .gate : .door, s: s, w: d.width, foot: foot(plan.run.at(s, 0.35)), entry: d))
        }
        plan.items.sort { $0.s < $1.s }
    }
    func validate(_ plan: FrontPlan, _ v: HouseLevels) throws {
        func fail(_ s: String) -> Problem { problem(s) }
        let w = plan.run.W
        func check(_ items: [(Float, Float)], _ label: String) throws {
            var end: Float = 0
            for (s, width) in items {
                if width <= 0 || s - width / 2 < end - 0.001 || s + width / 2 > w + 0.001 {
                    throw fail("\(label) outside or overlapping at \(w-s) m of \(w)")
                }
                end = s + width / 2
            }
        }
        if let base, base > v.y1 - v.foot + 0.01 { throw fail("base extends above ground floor") }
        guard rows.keys.allSatisfy({ $0 <= v.floors.count }) else { throw fail("unknown floor") }
        if let first = storeys.first {
            let sum = storeys.count == 1 ? first * Float(v.floors.count) : storeys.reduce(0, +)
            if abs(v.y1 + sum - v.top) > first / 2 {
                throw fail("floor heights disagree with the plan by over half a floor, room \(v.top - v.y1)")
            }
        }
        if let ground, abs(v.foot + ground - v.y1) > 1.5 { throw fail("ground floor disagrees with eaves") }
        if floors == 0 && v.eaves - v.foot > 7 { throw fail("missing upper storeys") }
        for (k, f) in v.floors.enumerated() {
            let r = row(k + 1)
            guard f.h >= 1.9 && f.h <= 10.2 && f.sill >= 0 && f.tall > 0 && f.sill + f.tall <= f.h + 0.001 else {
                throw fail("row \(k+1) does not fit storey of \(f.h) m")
            }
            let xs = r.axes?.centres(w) ?? plan.axes
            try check(xs.enumerated().map { ($1, r.width(xs.count - $0, plan.wide)) }, "row \(k+1)")
            try validateRow(r, xs, plan, k + 1)
        }
        try validateRow(row(0), plan.items.filter { $0.kind == .window }.map(\.s), plan, 0)
        try validateParts(plan, v)
        try check(plan.items.map { ($0.s, $0.w) }, "ground floor")
        for i in plan.items {
            let r = row(0)
            let head = i.entry?.height ?? (i.kind == .window ? (r.sill ?? 0.9) + (r.height ?? 0.85) : 0)
            if vents && i.kind == .window && (r.sill ?? 0) < 1.3 { throw fail("insufficient sill above vents") }
            if head > 0 && i.foot + head > v.y1 + 0.01 { throw fail("opening too tall at \(w-i.s), room \(v.y1-i.foot)") }
        }
    }
}

extension FrontSurvey.Stack {
    // Follow the party edge from the chosen end of the elevation into the block.
    func place(_ r: FrontRun, _ h: PlanHouse, _ local: (MM) -> V2) -> (V2, V2)? {
        let piece = side == .left ? r.pieces.last! : r.pieces[0]
        let ring = h.rings[piece.ring], n = ring.count
        let j = (piece.side + (side == .left ? 1 : n - 1)) % n
        guard h.sides[piece.ring][j].kind == .party else { return nil }
        let a = local(ring[j]), b = local(ring[(j + 1) % n])
        guard distance + 0.9 <= dist(a, b) else { return nil }
        let d = norm(b - a), c = side == .left ? a + d * distance : b - d * distance
        return (c + perp(d) * 0.27, d)
    }
}

extension FrontSurvey {
    func bay(at x: Float, row n: Int) -> Bay? {
        bays.first { $0.rows.contains(n) && abs(x - $0.x) <= $0.width / 2 }
    }
    func validateRow(_ r: Row, _ axes: [Float], _ plan: FrontPlan, _ n: Int) throws {
        let w = plan.run.W
        if (r.only ?? []).contains(where: { $0 > axes.count }) || (r.blind ?? []).contains(where: { $0 > axes.count }) {
            throw problem("no such window on row \(n)")
        }
        if r.only != nil && r.balcony != .single && r.balcony != .rail { throw problem("only needs single or rail on row \(n)") }
        if let span = r.spans.last, span.upperBound > w { throw problem("balcony outside row \(n)") }
        if n == 0 { return }
        var end: Float = 0
        for (k, s) in axes.enumerated() {
            let j = axes.count - k, width = r.width(j, plan.wide), x = w - s
            let guardWidth = r.selected(j) && r.balcony == .single ? width + 0.46 : width
            let reach = guardWidth / 2
            if (r.detailed || r.balcony == .single) && (s - reach < end - 0.001 || s + reach > w + 0.001) {
                throw problem("window or balcony clashes on row \(n) window \(j)")
            }
            end = s + reach
            for b in bays where b.rows.contains(n) && abs(x - b.x) < (b.width + width) / 2 - 0.001 {
                if abs(x - b.x) + width / 2 > b.width / 2 + 0.001 { throw problem("bay cuts window \(j) on row \(n)") }
            }
            for span in r.spans where [span.lowerBound, span.upperBound].contains(where: { abs(x - $0) < width / 2 }) {
                throw problem("balcony ends inside window \(j) on row \(n)")
            }
            for p in pipes where abs(x - p) < width / 2 + 0.07 { throw problem("pipe \(p) crosses window on row \(n)") }
        }
    }

    func validateParts(_ plan: FrontPlan, _ v: HouseLevels) throws {
        let w = plan.run.W, h = v.eaves - v.foot, count = v.floors.count
        typealias Rect = TownFront.WallRect
        var occupied = [Rect]()
        func reserve(_ box: Rect, _ name: String) throws {
            if box.a < -0.001 || box.b > w + 0.001 || box.width < 0.02 || box.bottom < 0 || box.top <= box.bottom || box.top > h + 0.001 {
                throw problem("\(name) at \(box.mid) outside \(w) × \(h) m wall")
            }
            if occupied.contains(where: { $0.touches(box) }) { throw problem("overlapping \(name) at \(box.mid) m") }
            occupied.append(box)
        }
        if let grooves, grooves != 0...80 && grooves.upperBound > count { throw problem("unknown grooved storey") }
        if setback != nil {
            if count == 0 { throw problem("setback needs a top storey") }
            if bays.contains(where: { $0.rows.contains(count) }) { throw problem("bay crosses a setback") }
        }
        for p in panels { try reserve(Rect((p.a + p.b) / 2, p.b - p.a, p.bottom, p.top - p.bottom), "panel") }
        occupied.removeAll()
        for c in bands { try reserve(Rect(w / 2, w, c.y, c.height), "course at \(c.y)") }
        occupied.removeAll()
        for c in caps { try reserve(Rect(c.x, c.width, 0, 1), "crown") }
        if let dormerAxes {
            let width = dormerWidth ?? 1.64
            var end: Float = 0
            for s in dormerAxes.centres(w) {
                if s - width * 0.61 < end || s + width * 0.61 > w { throw problem("dormers outside roof or overlapping, \(w) m") }
                try reserve(Rect(w - s, width * 1.21, 0, 1), "dormer")
                end = s + width * 0.61
            }
        }
        for (k, a) in stacks.enumerated() {
            if stacks.prefix(k).contains(where: { $0.side == a.side && abs($0.distance - a.distance) < 1.7 }) {
                throw problem("overlapping chimneys")
            }
        }
        occupied.removeAll()
        for b in bays {
            guard b.rows.upperBound <= count else { throw problem("unknown bay storey") }
            let start = v.floors[b.rows.lowerBound - 1].y, last = v.floors[b.rows.upperBound - 1]
            try reserve(Rect(b.x, b.width, start - v.foot, last.y + last.h - start), "bay")
            if plan.broken(w - b.x, b.width) { throw problem("bay \(b.x) turns a corner") }
        }
        for p in piers { try reserve(Rect(p.x, p.width, p.bottom, p.top - p.bottom), "pilaster") }
        for x in pipes { try reserve(Rect(x, 0.13, 0, h), "pipe") }
        for i in plan.items {
            if i.shop != nil && v.y1 - i.foot < 2.35 { throw problem("shop too low") }
            if i.shop != nil && plan.broken(i.s, i.w) {
                let r = plan.straight(i.s)
                throw problem("shop at \(w - i.s) turns a corner, straight from \(w - r.upperBound) to \(w - r.lowerBound)")
            }
        }
        for p in piers {
            let box = Rect(p.x, p.width, p.bottom, p.top - p.bottom)
            for i in plan.items where box.touches(Rect(w - i.s, i.w, 0, v.y1 - v.foot)) {
                throw problem("pilaster \(p.x) across ground opening")
            }
            for (k, f) in v.floors.enumerated() {
                let r = row(k + 1), xs = r.axes?.centres(w) ?? plan.axes
                for (j, s) in xs.enumerated()
                where box.touches(Rect(w - s, r.width(xs.count - j, plan.wide), f.y + f.sill - v.foot, f.tall)) {
                    throw problem("pilaster \(p.x) across window")
                }
            }
        }
        occupied.removeAll()
        for part in ornaments {
            let a = part.end == nil ? part.x - part.width / 2 : part.x, z = part.end ?? (part.x + part.width / 2)
            if z - a < part.width - 0.001 { throw problem("relief at \(part.x) does not fit") }
            try reserve(Rect((a + z) / 2, z - a, part.y, part.width * part.kind.aspect), "relief")
        }
    }
}
extension FrontSurvey.Relief {
    var aspect: Float {
        switch self {
        case .frieze: return 0.25
        case .console: return 1.5
        case .mask: return 1.1
        case .garland: return 0.38
        case .cartouche: return 0.75
        }
    }
}

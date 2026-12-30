import Foundation

/// The real house numbers. content/addresses.txt lists them street by street, as the City of Paris surveyed them.
/// Each number goes to the nearest door of a house, first of all in its own street.
struct HouseNumbers {
    struct Point { let street: String, code: Int, at: V2 }

    /// 12 bis is not 12 and stands beside it: the code of a number carries its ending in the thousands.
    static let endings = ["", "bis", "ter", "quater", "A", "B", "C", "D"]
    static func code(_ s: Substring) -> Int? {
        let digits = s.prefix { $0.isNumber }
        guard let n = Int(digits), n > 0, n < 1000, let k = endings.firstIndex(of: String(s.dropFirst(digits.count))) else { return nil }
        return n + 1000 * k
    }
    static func ending(_ code: Int) -> String { endings[code / 1000] }
    static func text(_ code: Int) -> String { code < 1000 ? String(code) : "\(code % 1000) \(ending(code))" }

    /// Two files write the same street in two ways: capitals without accents here, a proper name there.
    static func plain(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr"))
            .replacingOccurrences(of: "œ", with: "oe").uppercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    static func read(_ text: String) -> [Point] {
        var out = [Point](), street = ""
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            if line.hasPrefix("street ") {
                street = plain(String(line.dropFirst(7)))
                continue
            }
            let q = line.split(separator: " ")
            guard q.count == 3, let n = code(q[0]), let x = Float(q[1]), let z = Float(q[2]) else { continue }
            out.append(Point(street: street, code: n, at: V2(x, z)))
        }
        return out
    }

    static let all: [Point] = {
        let url = Bundle.main.url(forResource: "addresses", withExtension: "txt") ?? URL(fileURLWithPath: "content/addresses.txt")
        return (try? String(contentsOf: url, encoding: .utf8)).map(read) ?? []
    }()

    /// A way into a house: where it is and which street it opens on.
    struct Way { let at: V2, street: Int }

    /// For every way in the number that belongs there, or nil. A number is used once, a door carries one number.
    /// The survey puts a number about a metre behind its door. Where a house has several doors the nearest wins.
    static func assign(_ ways: [Way], _ names: [String], _ points: [Point] = all) -> [(code: Int, street: Int)?] {
        var index = [String: Int](), grid = [Int: [Int]]()
        for (i, n) in names.enumerated() where i > 0 && !n.isEmpty { index[plain(n)] = i }
        for (i, w) in ways.enumerated() { grid[City.key(w.at, 16), default: []].append(i) }
        var pairs = [(cost: Float, point: Int, way: Int)]()
        for (i, p) in points.enumerated() {
            let own = index[p.street]
            for x in -1...1 {
                for z in -1...1 {
                    for k in grid[City.key(p.at + V2(Float(x), Float(z)) * 16, 16)] ?? [] {
                        let d = dist(ways[k].at, p.at), same = own != nil && ways[k].street == own
                        if d < (same ? 14 : 5) { pairs.append((d + (same ? 0 : 4), i, k)) }
                    }
                }
            }
        }
        var out = [(code: Int, street: Int)?](repeating: nil, count: ways.count), used = [Bool](repeating: false, count: points.count)
        for q in pairs.sorted(by: { ($0.cost, $0.point, $0.way) < ($1.cost, $1.point, $1.way) }) where !used[q.point] && out[q.way] == nil {
            used[q.point] = true
            out[q.way] = (points[q.point].code, index[points[q.point].street] ?? ways[q.way].street)
        }
        return out
    }
}

extension TownFront {
    /// The number and the bells beside the doors of a measured front, which has its own doors and frames.
    func signs(_ lamps: [WallRect]) -> [Fitting] {
        guard let b = plan.observed else { return [] }
        let parts = H.fittings, footing = plan.feet.max() ?? low
        var busy = obstacles(lamps), made = [Fitting]()
        // Lamps and string courses run across the cut stone of a door too.
        func crossed(_ r: WallRect) -> Bool {
            (lamps + b.bands.map { WallRect(W / 2, W, v.foot + $0.y, $0.height) }).contains { $0.touches(r) }
        }
        let ground = b.row(0)
        for i in plan.items {
            let h = hole(i), middle = (h.0 + h.1) / 2, width = h.1 - h.0
            if i.kind == .shop {
                busy.append(WallRect(middle, width + 0.36, h.3 - 1.0, 1.6))
            } else if i.kind == .window {
                // open shutters lie against the wall beside the window
                if ground.shutters == true && ground.folding != true {
                    busy.append(WallRect(middle, width * 2.2, h.2 - 0.1, h.3 - h.2 + 0.2))
                }
            } else if let e = i.entry {
                // Carved stone and a glass roof reach further than the plain jamb.
                busy.append(
                    WallRect(
                        middle, width + (e.carved ? 1.06 : 0.24), h.3 - 4,
                        4 + (e.carved ? (e.head == .round || e.head == .low ? 0.75 : 1.0) : 0.20)))
                if e.canopy { busy.append(WallRect(middle, width + 1.1, h.3 - 0.1, 1.1)) }
            }
        }
        for o in b.ornaments { busy.append(WallRect(W - o.x, max(o.width, 0.5) + 0.1, v.foot + o.y - 1, 2)) }
        func depth(_ r: WallRect) -> Float {
            var z: Float = b.grooves?.contains(0) == true ? 0.019 : 0.002
            if let base = b.base, r.bottom < v.foot + base { z = max(z, 0.009) }
            for p in b.panels where r.touches(WallRect(W - (p.a + p.b) / 2, p.b - p.a, v.foot + p.bottom, p.top - p.bottom)) {
                z = max(z, 0.011)
            }
            return z
        }
        func fits(_ r: WallRect) -> Bool {
            r.a >= 0.03 && r.b <= W - 0.03 && run.piece(r.a) == run.piece(r.b) && !busy.contains { $0.touches(r) } && r.top < v.top - 0.3
                && abovePavement(r, footing)
        }
        for (j, i) in plan.items.enumerated() where i.kind == .door || i.kind == .gate {
            var key = entry
            key.index = j
            guard let address = H.addresses[key], let model = parts.plates[address.number] else { continue }
            let h = hole(i), side: Float = seed >> UInt64(j & 31) & 1 == 0 ? 1 : -1
            let sizes = [(Float(0.25), Float(0.17)), (0.20, 0.13)]
            func put(_ r: WallRect, _ z: Float, _ mount: Mount) {
                let scale = V3(r.width / 0.25, (r.top - r.bottom) / 0.17, 1)
                busy.append(r)
                made.append(
                    Fitting(kind: .number, area: r, model: model, scale: scale, tint: Town.HouseKit.white, depth: z, item: j, mount: mount))
            }
            func beside() -> WallRect? {
                for (w, t) in sizes {
                    for y in [Float(2.42), 2.70, 2.12] {
                        for gap in [Float(0.13), 0.24, 0.36, 0.56, 0.80, 1.10] {
                            for dir in [side, -side] {
                                let x = i.s + dir * ((h.1 - h.0) / 2 + gap + w / 2)
                                guard x > w / 2, x < W - w / 2 else { continue }
                                let r = WallRect(x, w, pavement(x) + y, t)
                                if fits(r) { return r }
                            }
                        }
                    }
                }
                return nil
            }
            func over(_ limit: Float) -> WallRect? {
                for (w, t) in sizes {
                    for up in [Float(0.22), 0.42, 0.80, 1.10, 1.40] {
                        let r = WallRect(i.s, w, h.3 + up, t)
                        if r.top < min(i.foot + 5.2, limit) && fits(r) { return r }
                    }
                }
                return nil
            }
            func stone() -> (WallRect, Float)? {
                guard let d = i.entry else { return nil }
                for (w, t) in sizes {
                    for dir in [side, -side] {
                        if let q = stoneSpot(i, d, w, t, dir), q.0.a > 0.03, q.0.b < W - 0.03, run.piece(q.0.a) == run.piece(q.0.b),
                            !crossed(q.0)
                        {
                            return q
                        }
                    }
                }
                return nil
            }
            // Beside the door, over it, on its cut stone, and last just under the first floor.
            if let r = beside() ?? over(v.floors.isEmpty ? v.eaves : v.y1 - 0.25) {
                put(r, depth(r), .wall)
            } else if let (r, z) = stone() {
                put(r, z + 0.002, .surround)
            } else if let r = over(.infinity) {
                put(r, depth(r), .wall)
            }
            if !inUse { continue }
            let bells = seed >> UInt64((j + 7) & 31) & 3 == 0, tall: Float = bells ? 0.344 : 0.22
            phones: for gap in [Float(0.20), 0.32, 0.46, 0.60] {
                for dir in [side, -side] {
                    let x = i.s + dir * ((h.1 - h.0) / 2 + gap)
                    guard x > 0.06, x < W - 0.06 else { continue }
                    let r = WallRect(x, 0.10, pavement(x) + 1.24, tall)
                    if fits(r) {
                        busy.append(r)
                        made.append(
                            Fitting(
                                kind: bells ? .bells : .phone, area: r, model: bells ? parts.bells : parts.phone, scale: V3(1, 1, 1),
                                tint: Town.HouseKit.white, depth: depth(r), item: j))
                        break phones
                    }
                }
            }
        }
        return made
    }
}

import Foundation

/// Churches, palaces and halls that get a building of their own, by the number the house file gives them.
let monuments: Set<Int> = [
    66505, 125387, 124776, 93577, 23603, 121413, 23963, 78208, 16900, 66461, 81509, 63185, 73095, 4386, 53025, 5744, 104465, 65761, 66739,
    126830, 102365, 127298, 54115, 60899, 69883, 7627, 109718, 35059, 17188, 4224, 64209, 120978, 10210, 66470, 42918, 116427, 52561, 65362,
    127536, 125577, 38859, 105921
]

/// What a shop sells, in classes of our own. The number is the place in the list; codes are the first letters of the city's shop
/// code, the longest that fits wins.
let trades: [(String, [String])] = [
    ("not known", []), ("empty shop", ["AA101"]), ("being rebuilt", ["AA102"]), ("workshop", ["AB", "AC", "AF101", "SA303"]),
    ("surgery", ["AD"]), ("theatre", ["AE"]), ("office", ["AF102", "AF103", "SA516", "SB203"]), ("store room", ["AF104"]),
    ("delicatessen", ["CA101", "CA102", "CA114"]), ("bakery", ["CA103"]),
    ("pastry and sweets", ["CA104", "CA105"]), ("tea and coffee", ["CA106"]), ("grocery", ["CA107", "CA30"]),
    ("fruit and vegetables", ["CA108"]), ("butcher", ["CA109"]), ("fishmonger", ["CA110"]), ("wine", ["CA111"]), ("cheese", ["CA112"]),
    ("ice cream", ["CA113"]), ("department store", ["CA201"]),
    ("supermarket", ["CA202"]), ("women's clothes", ["CB104"]), ("men's clothes", ["CB105"]), ("children's clothes", ["CB106"]),
    ("clothes", ["CB107", "CB111"]), ("lingerie", ["CB108"]), ("tailor and couture", ["CB101", "CB102", "CB103", "SA102", "SA103"]),
    ("second-hand clothes", ["CB109"]), ("shoes", ["CB201", "CB202", "CB203", "CB204"]), ("leather goods", ["CB205"]),
    ("jeweller and watches", ["CB3", "SB205"]), ("pharmacy", ["CC1", "CC201"]), ("perfume", ["CC202"]), ("optician", ["CC301"]),
    ("furniture", ["CD1", "SA302"]), ("household and fabrics", ["CD20", "CD501"]), ("lights", ["CD204"]), ("antiques", ["CD4"]),
    ("bookshop", ["CE101"]), ("stationery", ["CE102", "CE105"]),
    ("news stand", ["CE104"]), ("sports and bicycles", ["CE2"]), ("gallery", ["CE302", "CE301"]), ("old books", ["CE304"]),
    ("telephones and electronics", ["CE4", "SA306", "SA512"]), ("tobacconist", ["CE501"]), ("toys", ["CE503"]),
    ("souvenirs", ["CE504", "CE505"]), ("ironmonger", ["CF1", "SA305"]), ("florist", ["CF2"]),
    ("restaurant", ["CH101", "CH104", "CH106", "CH107", "CH108", "CH109"]), ("Asian restaurant", ["CH103"]), ("brasserie", ["CH2"]),
    ("quick food", ["CH3"]), ("cafe and bar", ["CH402", "CH403"]), ("tea room", ["CH401"]), ("club and cabaret", ["CH501", "SA404"]),
    ("hotel", ["CI"]), ("laundry and repairs", ["SA101", "SA104", "SA105"]), ("hairdresser", ["SA201"]),
    ("beauty", ["SA202", "SA203", "SA205", "SA207"]), ("frames and prints", ["SA301", "SA502", "SA503"]), ("cinema", ["SA408"]),
    ("gym and games", ["SA406", "SA407"]), ("copy shop", ["SA501", "SA508"]), ("travel agency", ["SA505"]),
    ("school", ["SA509", "SA513", "SA514", "SA515"]), ("estate agent", ["SB101"]), ("bank and exchange", ["SB201", "SB204"]),
    ("post office", ["SB301"]), ("wall and floor finishes", ["CF103"]), ("animals", ["CE506", "SA511"]), ("other", [""])
]
func trade(_ code: String) -> Int {
    var best = 0, n = -1
    for (i, t) in trades.enumerated() {
        for c in t.1 where code.hasPrefix(c) && c.count > n {
            best = i
            n = c.count
        }
    }
    return best
}

/// A house as it goes into the plan. sides: what lies across, `party` holds the number of the neighbour in `built` (-1: none)
struct Built {
    var plot: Int, part: Int, id: Int, rings: [[MM]], kind: [[PlanSide.Kind]], party: [[Int]], base = 0.0, ground = Double.nan, tall = 0,
        floors = 0, age = 0, roof = 0, more = PlanMore(), why = "", runs: [Run] = [], door: PlanSpot? = nil
}
/// a stretch of street front without a real corner: sides in a row with their start along it
struct Run { var sides: [(ring: Int, side: Int, at: Double, len: Double)], len: Double }
extension Built {
    func ends(_ r: Int, _ s: Int) -> (P2, P2) { (D(rings[r][s]), D(rings[r][(s + 1) % rings[r].count])) }
    /// a place at the wall and the direction outwards
    func place(_ q: PlanSpot) -> (P2, P2) {
        let (a, b) = ends(q.ring, q.side), d = unit(b - a)
        return (a + d * Double(q.at * 10), P2(d.y, -d.x))
    }
    var spotKinds: [PlanSpot.Kind] { more.spots.map(\.kind) }
}

/// roof height in metres that goes with a number of upper floors
let floorTop: [Double] = [4.5, 8.5, 12, 16.2, 18.3, 20.5, 22.3, 25.5, 28.5, 31, 33]

extension Town {
    /// 7. houses: outlines from the flat map, what lies along every side, height, roof, floors
    func build() {
        let S = street!
        var mine: [Int: [Int]] = [:]
        for (i, p) in S.parts.enumerated() where p.label.kind == .house { mine[p.label.n, default: []].append(i) }
        let at = Dictionary(uniqueKeysWithValues: homes.enumerated().map { ($0.element.n, $0.offset) })
        var no: [Int: Int] = [:]  // piece -> built house
        for h in homes {
            guard let ps = mine[h.n] else {
                log.note(
                    "house",
                    "\(h.id) at \(Log.place(middle(h.raw[0]))), \(String(format: "%.1f", m2(h.raw))) m2: wholly inside another "
                        + "house's outline"
                )
                lost.append(h.id)
                continue
            }
            for (k, p) in ps.enumerated() {
                no[p] = built.count
                built.append(Built(plot: at[h.n]!, part: p, id: h.id + k * 1_000_000, rings: [], kind: [], party: []))
                if k > 0 {
                    log.add("separate buildings drawn as one house, made houses of their own")
                    log.note("house", "\(h.id) at \(Log.place(middle(h.raw[0]))): building \(k + 1) is house \(h.id + k * 1_000_000)")
                }
            }
        }
        for p in no.keys.sorted() {
            let i = no[p]!, q = S.parts[p]
            for (r, ring) in q.rings.enumerated() {
                let n = ring.count
                let c = q.beside[r].map { o -> (PlanSide.Kind, Int) in
                    if o < 0 { return (.yard, -1) }
                    let k = S.parts[Int(o)].label.kind
                    return k == .house ? (.party, no[Int(o)]!) : (k.inner || k == .none ? .yard : .street, -1)
                }
                // corners that only the ground outside needs are left out: the wall runs straight past them, to 2 mm
                var keep = [Bool](repeating: true, count: n), left = n
                for j in 0..<n where left > 3 {
                    let a = (j + n - 1) % n
                    if c[a] != c[j] { continue }
                    var u = a
                    while !keep[u] { u = (u + n - 1) % n }
                    var v = (j + 1) % n
                    while !keep[v] { v = (v + 1) % n }
                    if u == v { continue }
                    var k = (u + 1) % n, ok = true
                    while k != v {
                        if len(D(ring[k]) - onto(D(ring[u]), D(ring[v]), D(ring[k])).0) > 2 {
                            ok = false
                            break
                        }
                        k = (k + 1) % n
                    }
                    if ok {
                        keep[j] = false
                        left -= 1
                    }
                }
                let ix = (0..<n).filter { keep[$0] }
                built[i].rings.append(ix.map { ring[$0] })
                built[i].kind.append(ix.map { c[$0].0 })
                built[i].party.append(ix.map { c[$0].1 })
            }
        }
        // A clipped frontage can taper to zero at the boundary. Sample the outward
        // normal after straightening, before assigning doors to the remaining frontage.
        if area == .sixth {
            for i in built.indices {
                for (r, ring) in built[i].rings.enumerated() {
                    for j in ring.indices where built[i].kind[r][j] == .street {
                        let (a, b) = built[i].ends(r, j)
                        let p = R((a + b) / 2 - inward(unit(b - a)) * 6)
                        if ground(at: p)?.kind == Ground.none { built[i].kind[r][j] = .yard }
                    }
                }
            }
        }
        fronts()
        grounds()
        reconcileGrades()
        heightsOfHouses()
        // The Senate complex spans the old southern cut. Apur supplies its
        // stable identifiers. Check the matching footprint in the IGN survey.
        if let gardens {
            for i in built.indices {
                let b = built[i]
                guard let name = [105921: "Palais du Luxembourg", 77560: "Musée et Orangerie", 126519: "Petit Luxembourg"][b.id]
                else { continue }
                let candidates = gardens.buildings.map { s in
                    (s, b.rings[0].filter { within(s.rings, $0) || away(D($0), s.rings[0]) < 2000 }.count)
                }
                guard let (match, count) = candidates.max(by: { $0.1 < $1.1 }), count > 0 else { continue }
                built[i].more.flags |= PlanMore.monument
                let height = match.num("hauteur") ?? 0
                log.note("garden building", "\(name) Apur \(b.id), IGN height \(height) m")
            }
        }
        spotsOfHouses()
        restoreHouses()
        sills()
    }

    /// street fronts, joined where they bend by less than 20 degrees
    private func fronts() {
        for i in built.indices {
            let b = built[i]
            var runs: [Run] = []
            for (r, ring) in b.rings.enumerated() {
                let n = ring.count
                func dir(_ j: Int) -> P2 {
                    let (a, c) = b.ends(r, j)
                    return unit(c - a)
                }
                func joins(_ j: Int) -> Bool {
                    let a = (j + n - 1) % n
                    return b.kind[r][a] == .street && b.kind[r][j] == .street && dot(dir(a), dir(j)) > 0.94
                }
                let first = (0..<n).first { !joins($0) } ?? 0
                var cur: Run? = nil
                for k in 0..<n {
                    let j = (first + k) % n
                    if b.kind[r][j] != .street {
                        if let c = cur { runs.append(c) }
                        cur = nil
                        continue
                    }
                    if cur != nil && !(joins(j) && k > 0) {
                        runs.append(cur!)
                        cur = nil
                    }
                    let (u, v) = b.ends(r, j), l = len(v - u)
                    if cur == nil { cur = Run(sides: [], len: 0) }
                    cur!.sides.append((r, j, cur!.len, l))
                    cur!.len += l
                }
                if let c = cur { runs.append(c) }
            }
            built[i].runs = runs
        }
    }

    private func heightsOfHouses() {
        let ground = self.ground!, land = self.land!, vol = src[.built]
        // the volume drawings are off by up to a metre, each group of houses in its own way: fit walls to walls
        var up = Array(built.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while up[i] != i {
                up[i] = up[up[i]]
                i = up[i]
            }
            return i
        }
        for (i, b) in built.enumerated() {
            for p in b.party {
                for o in p where o >= 0 {
                    let x = root(i), y = root(o)
                    if x != y { up[max(x, y)] = min(x, y) }
                }
            }
        }
        let walls = Segs(3000)
        for (i, b) in built.enumerated() {
            for r in b.rings {
                for j in r.indices {
                    let u = D(r[j]), v = D(r[(j + 1) % r.count])
                    if len(v - u) > 1500 { walls.add(u, v, i) }
                }
            }
        }
        var match: [Int: [(P2, Double)]] = [:]
        for v in vol {
            for r in v.rings {
                for j in r.indices {
                    let a = D(r[j]), b = D(r[(j + 1) % r.count])
                    if len(b - a) < 3000 { continue }
                    let u = unit(b - a), n = P2(u.y, -u.x), m = (a + b) / 2
                    let g = walls.nearest(m, 1200) { dot(unit(walls.s[$0].b - walls.s[$0].a), u) > 0.9995 }
                    if g.i < 0 { continue }
                    let q = walls.s[g.i], t = onto(q.a, q.b, m).1
                    if t <= 0 || t >= 1 { continue }
                    match[root(q.id), default: []].append((n, dot(m - q.a, n)))
                }
            }
        }
        var shift: [Int: P2] = [:]
        for (k, s) in match where s.count >= 12 {
            var w = [Double](repeating: 1, count: s.count), o = P2(0, 0)
            for _ in 0..<15 {
                var a = 0.0, b = 0.0, c = 0.0, d = 0.0, e = 0.0
                for (q, w) in zip(s, w) {
                    a += w * q.0.x * q.0.x
                    b += w * q.0.x * q.0.y
                    c += w * q.0.y * q.0.y
                    d += w * q.0.x * q.1
                    e += w * q.0.y * q.1
                }
                let z = a * c - b * b
                if z < 1e-3 * (a + c) * (a + c) {
                    o = P2(0, 0)
                    break
                }
                o = P2((d * c - e * b) / z, (a * e - b * d) / z)
                w = s.map { 1 / max(20, abs($0.1 - dot($0.0, o))) }
            }
            shift[k] = o
        }
        log.add("groups of houses whose volume drawing was moved into place", shift.count)
        let cell = 10_000.0
        var grid: [SIMD2<Int>: [Int]] = [:]
        let boxes = vol.map { v -> (P2, P2) in
            let r = v.rings[0]
            return (P2(Double(r.map(\.x).min()!), Double(r.map(\.y).min()!)), P2(Double(r.map(\.x).max()!), Double(r.map(\.y).max()!)))
        }
        for (i, b) in boxes.enumerated() {
            for x in Int((b.0.x / cell).rounded(.down))...Int((b.1.x / cell).rounded(.down)) {
                for y in Int((b.0.y / cell).rounded(.down))...Int((b.1.y / cell).rounded(.down)) {
                    grid[SIMD2(x, y), default: []].append(i)
                }
            }
        }
        let floorsAt = vol.map { $0.int("h_et_max") }
        func floors(_ p: P2) -> Int {
            for i in grid[SIMD2(Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down)))] ?? []
            where p.x >= boxes[i].0.x && p.x <= boxes[i].1.x && p.y >= boxes[i].0.y && p.y <= boxes[i].1.y {
                if within(vol[i].rings, R(p)) { return floorsAt[i] }
            }
            return -1
        }
        func most(_ v: [Int]) -> Int? {
            var c: [Int: Int] = [:]
            for x in v { c[x, default: 0] += 1 }
            return c.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
        }
        struct Look { var g: Double?, n: Int?, depth: [Double], share: [Int: Int], total: Int }
        let looks = Many1.map(built.count) { [self] i -> Look in
            let b = built[i], o = shift[root(i)] ?? P2(0, 0)
            var g: [Double] = [], fl: [Int] = []
            for r in b.runs {
                for s in r.sides {
                    let (u, v) = b.ends(s.ring, s.side), d = unit(v - u)
                    var t = min(500, s.len / 2)
                    while t < s.len {
                        let p = u + d * t
                        if let y = land.at(R(p + P2(d.y, -d.x) * 30), driven) { g.append(y) }
                        let f = floors(p + inward(d) * 1500 + o)
                        if f >= 0 { fl.append(f) }
                        t += 2000
                    }
                }
            }
            if g.isEmpty {
                for (r, k) in b.kind.enumerated() {
                    for (j, x) in k.enumerated() where x == .yard {
                        let (u, v) = b.ends(r, j), d = unit(v - u), l = len(v - u)
                        var t = min(500, l / 2)
                        while t < l {
                            let p = R(u + d * t + P2(d.y, -d.x) * 30)
                            if let k = land.find.at(p), land.part[k] >= 0, street.parts[Int(land.part[k])].label.kind.known,
                                let y = land.at(p, driven)
                            {
                                g.append(y)
                            }
                            t += 2000
                        }
                    }
                }
            }
            var free: [(P2, P2)] = []
            for (r, ring) in b.rings.enumerated() { for j in ring.indices where b.kind[r][j] != .party { free.append(b.ends(r, j)) } }
            let area = m2(b.rings), st = area < 900 ? 500.0 : 1500.0
            var depth: [Double] = [], share: [Int: Int] = [:], tot = 0, lo = D(b.rings[0][0]), hi = lo
            for r in b.rings {
                for p in r {
                    lo = P2(min(lo.x, Double(p.x)), min(lo.y, Double(p.y)))
                    hi = P2(max(hi.x, Double(p.x)), max(hi.y, Double(p.y)))
                }
            }
            var x = lo.x + st / 2
            while x < hi.x {
                var y = lo.y + st / 2
                while y < hi.y {
                    let p = P2(x, y)
                    if within(b.rings, R(p)) {
                        depth.append(free.isEmpty ? 3 : free.reduce(1e9) { min($0, len(p - onto($1.0, $1.1, p).0)) } / 1000)
                        let f = floors(p + o)
                        if f >= 0 {
                            share[f, default: 0] += 1
                            tot += 1
                        }
                    }
                    y += st
                }
                x += st
            }
            depth.sort()
            if depth.isEmpty { depth = [0.5] }
            return Look(g: g.isEmpty ? nil : mid(g) / 100, n: most(fl), depth: depth, share: share, total: tot)
        }
        // metres from here on
        var g = looks.map(\.g)
        for i in built.indices where g[i] == nil { g[i] = fileGround[i].map { $0 / 100 } }
        for _ in 0..<4 {
            let had = g
            for i in built.indices where had[i] == nil {
                let near = built[i].party.flatMap { $0 }.filter { $0 >= 0 }.compactMap { had[$0] }
                if !near.isEmpty { g[i] = mid(near) }
            }
        }
        for i in built.indices where g[i] == nil { g[i] = ground.walk.at(R(middle(built[i].rings[0]))) / 100 }
        var ofPlot: [Int: [Int]] = [:]
        for i in built.indices {
            let s = homes[built[i].plot].s, a = s.int("c_perconst")
            if a != 99 { ofPlot[s.int("n_sq_pc"), default: []].append(a) }
        }
        let typ = floorTop
        for i in built.indices {
            let s = homes[built[i].plot].s, q = looks[i], base = g[i]!, med = s.num("h_med") ?? 0, said = (s.num("al_med_mnt") ?? 0) - 0.33,
                sure = fileGround[i] != nil || homes[built[i].plot].n >= firstShed || abs(said - base) < 2,
                alt = homes[built[i].plot].n >= firstShed ? base : (sure ? said : base)
            var H = alt + med - base
            if H < 2.2 { H = max(med, 2.6) }
            var from = alt
            let shed = homes[built[i].plot].n >= firstShed ? floorTop.firstIndex { abs($0 - med) < 0.01 } ?? 0 : nil
            var n =
                shed ?? q.n
                ?? (Double(q.total) > 0.5 * Double(q.depth.count)
                    ? q.share.filter { Double($0.value) > 0.25 * Double(q.total) }.keys.max() : nil)
            let high =
                shed != nil
                ? 1 : n == nil || q.total == 0 ? 0 : Double(q.share.filter { $0.key >= n! }.values.reduce(0, +)) / Double(q.total)
            if !sure, abs(said - base) < 5, let k = n, abs(said + med - base - typ[min(k, 10)]) < abs(H - typ[min(k, 10)]),
                said + med - base > 2.2
            {
                H = said + med - base
                from = said
            }
            let Hx = max(H, from + (s.num("h_max") ?? med) - base), dm = mid(q.depth), dx = q.depth.last!,
                sl: Double? = dx - dm > 1.2 ? (Hx - 1 - H) / (dx - dm) : nil
            var age = s.int("c_perconst")
            if age == 99 {
                age =
                    most(ofPlot[s.int("n_sq_pc")] ?? []) ?? most(
                        built[i].party.flatMap { $0 }.filter { $0 >= 0 }.map { homes[built[$0].plot].s.int("c_perconst") }.filter {
                            $0 != 99
                        }) ?? 1
                log.add("houses without a building age, taken from the same plot or the neighbours")
            }
            let form = s.int("c_forme_toit"), tile = s.text("c_toiture_mat") == "T"
            let roof: Int
            if form == 1 || age >= 6 || H < 6 {
                roof = 3
            } else if tile {
                roof = 2
            } else if age == 3 {
                roof = (sl ?? 0) < 0.75 ? 1 : 2
            } else if let v = sl, v > 0.5 {
                roof = 2
            } else if let k = n, k >= 4, (sl ?? 0) < 0.35 {
                roof = 1
            } else {
                roof = 2
            }
            func rise(_ d: Double) -> Double { roof == 1 ? (d < 1.15 ? 2.6 * d : 3 + 0.36 * (d - 1.15)) : (roof == 2 ? 0.75 * d : 0) }
            let lift = mid(q.depth.map(rise))
            var e = H - lift, flags = monuments.contains(built[i].id) ? PlanMore.monument : 0
            if n == nil {
                n = typ.indices.min { abs(typ[$0] - H) < abs(typ[$1] - H) }
                flags |= PlanMore.guessed
            }
            var k = min(n!, 10)
            if flags & 1 == 0 && k >= 2 && (high < 0.55 || abs(typ[k] - H) > 6) {
                if high < 0.55 || H < typ[k] - 6 {
                    e = typ[k] - lift
                    flags |= PlanMore.guessed
                    log.add("houses whose height was taken from the number of floors")
                } else {
                    k = typ.indices.min { abs(typ[$0] - H) < abs(typ[$1] - H) }!
                }
            }
            e = max(e, 2.4)
            // never above the highest point the file gives; where the file's ground is wrong, heights count from the ground that is
            // really there
            let top = max(2.4, from + (s.num("h_max") ?? med) - base)
            if e > top {
                log.add("houses whose eaves came out above their highest point, lowered to it")
                log.note(
                    "roof",
                    String(
                        format: "%d at %@: eaves %.1f m, lowered to its highest point %.1f m, %d upper floors", built[i].id,
                        Log.place(middle(built[i].rings[0])), e, top, n!))
                e = top
                k = min(k, typ.indices.min { abs(typ[$0] - e) < abs(typ[$1] - e) }!)
                flags |= PlanMore.guessed
            }
            if !sure {
                flags |= PlanMore.guessed
                let near = built[i].party.flatMap { $0 }.filter { $0 >= 0 }.map { (homes[built[$0].plot].s.num("h_med") ?? 0) }
                log.add("houses whose roof height counts from the ground round them, the file's ground being wrong")
                log.note(
                    "roof",
                    String(
                        format:
                            "%d at %@: the file puts its ground at %.1f m, round it it is %.1f m; eaves %.1f m, %d upper floors, "
                            + "neighbours %.1f m",
                        built[i].id, Log.place(middle(built[i].rings[0])), (s.num("al_med_mnt") ?? 0) - 0.33, base, e, n!, mid(near)))
            }
            let G0 = age == 3 ? 4.0 : 3.6
            var full = 0, best = 1e9
            for f in (roof == 1 || k >= 4 ? [k, k - 1] : [k]) where f >= 1 {
                let h = (e - G0) / Double(f)
                if abs(h - 3) < best {
                    best = abs(h - 3)
                    full = f
                }
            }
            built[i].ground = base * 100
            built[i].base = (base * 100).rounded()
            built[i].tall = Int((e * 100).rounded())
            built[i].floors = full + 1
            built[i].age = age
            built[i].roof = roof
            built[i].more = PlanMore(year: s.int("an_const"), top: Int((max(Hx, e) * 100).rounded()), flags: flags)
        }
    }
}

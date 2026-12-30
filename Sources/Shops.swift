import Foundation
import simd

/// The shops of the modelled street: which front, which trade behind it, what stands on the pavement.
enum Shops {
    struct Plan {
        var f: Front, deep: Float, seed: Float, seedNo: UInt64, inside: (Fit, Front) -> Void,
            outside: ((Fit, [Mesh], Float) -> Void)? = nil, finer = false
    }  // finer: what stands outside has a version of its own for eyes close by
    private struct Job { var name: String, w: Float, p: V3, ex: V3, out: V2, glow: Int }
    private static var jobs: [Job] = []
    static var places: [String: (p: V2, ex: V2, out: V2)] = [:]  // places: for test pictures
    static let warm: Float = 0.03, plainLight: Float = 0.082, cold: Float = 0.123, gilt = V3(0.80, 0.58, 0.26), cream = V3(0.86, 0.80, 0.66)
    static func top(_ n: String) -> Float { plans[n]!.f.H }
    static func paint(_ n: String) -> V3 { plans[n]!.f.paint * 1.2 }
    static func open(_ n: String, _ w: Float, _ c: City, _ p: V3, _ ex: V3, _ out: V2) {
        let key = City.key(V2(p.x, p.z), 40)
        jobs.append(Job(name: n, w: w, p: p, ex: ex, out: out, glow: c.shopGrid[key]?.count ?? 0))
        places[n] = (V2(p.x, p.z), V2(ex.x, ex.z), out)
        let P = plans[n]!
        if P.seedNo != 0 {
            c.shopGrid[key, default: []].append(
                ShopGlow(p: p + V3(out.x * 0.35, 1.7, out.y * 0.35), out: out, seed: P.seed, wide: w / 5.28))
        }
    }
    /// fits out all shops at once, on every core
    static func finish(_ c: City) {
        let J = jobs
        jobs = []
        var read = 0, baked = 0
        if J.isEmpty { return }
        var made = [(Model, Model?, [(geo: [Geo], at: V3, flip: Bool)], Float)?](repeating: nil, count: J.count)
        var fronts = [Geo?](repeating: nil, count: J.count)
        var grids = [ShopGrid?](repeating: nil, count: J.count)
        var people = [[Guest]](repeating: [], count: J.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: J.count) { i in
            let j = J[i], P = plans[j.name]!, F = P.f, ms: [Mesh],
                f = Fit(j.w - 0.30, P.deep, F.kind == .arch ? 3.48 : 3.15, 100 + P.seedNo)
            if let d = F.door {
                let e = F.kind == .arch ? 0.94 : F.doorW / 2 + 0.08
                if F.kind == .primeur || F.kind == .cafe { f.gap = d }
                if F.kind != .primeur { f.way = (d - e, d + e, -0.95) }
            }
            f.hangs = F.door != nil && P.seedNo != 0
            func facade(_ fit: Fit) -> [Mesh] {
                let ms = fit.front(F, j.w)
                // the wall behind the sign: without it one sees the sky between two houses
                for m in ms {
                    for (u, v, y) in F.kind == .arch
                        ? [(-j.w / 2, -j.w / 2 + 0.1, F.top - 0.04), (j.w / 2 - 0.1, j.w / 2, F.top - 0.04)]
                        : [(-j.w / 2, j.w / 2, F.top + 0.1)]
                    { m.bx(u, v, y, F.H + 0.04, -0.30, -0.004, .ashlar, V3(0.62, 0.60, 0.55)) }
                }
                return ms
            }
            ms = facade(f)
            let mid = Mesh()
            var deep: Float = 0
            if P.seedNo != 0 {
                f.pics = Gallery.of(j.name)
                P.inside(f, F)
                f.dress(j.name)
                f.crowd(j.name)
                if let x = F.door { deep = f.depth(x) - 0.32 }
                let n = f.bake(j.name)
                lock.lock()
                read += max(n, 0)
                baked += max(-n, 0)
                lock.unlock()
                if let x = F.door { for g in f.guests where abs(g.x - x) < 0.62 { deep = min(deep, -g.z - 0.55) } }
            }
            if deep < 0.75 { deep = 0 }
            if P.finer { (mid.v, mid.idx) = (ms[0].v, ms[0].idx) }
            P.outside?(f, ms, j.w)
            // the front throws shadows and shows in reflections; the inside has its lamplight baked in and needs neither
            if P.finer { P.outside?(f, [mid, Mesh(), Mesh(), Mesh()], j.w) }
            let
                front = Model(
                    lods: (P.finer ? [ms[0], mid, ms[1], ms[2]] : ms).map { $0.geo()! }, dist: (P.finer ? [4.5] : []) + [9, 32, 164],
                    shadow: 60, trace: ms[2].geo(), cast: P.finer ? 2 : 1),
                inside =
                    P.seedNo == 0
                    ? nil
                    : Model(
                        lods: f.lod.enumerated().map { l, m in
                            let g = m.geo()!
                            if l < 2 { g.stock = f.stock[l] }
                            if l == 0 { g.counters = f.counters }
                            return g
                        }, dist: [7, 24, 164], shadow: 0, trace: f.solid.geo())
            // From the back, most groups of lettering and moulding face away.
            if inside != nil { front.lods[0].group(from: 1800) }
            // Four fronts used to include a fixed leaf or an open stall in the mesh read by Bump.
            var street: Geo?
            if ["primeur", "fleuriste", "pharmacie", "tabac"].contains(j.name) {
                let old = Fit(f.w, f.d, f.h, 100 + P.seedNo)
                old.hangs = !F.open
                old.fixedFront = true
                let original = facade(old)
                if !F.open { old.nail(original) }
                P.outside?(old, P.finer ? [original[0], Mesh(), Mesh(), Mesh()] : original, j.w)
                street = original[P.finer ? 0 : 1].geo()
            }
            lock.lock()
            fronts[i] = street
            made[i] = (front, inside, f.hung.map { (geo: $0.m.map { $0.geo()! }, at: $0.at, flip: $0.flip) }, deep)
            grids[i] = f.walk
            people[i] = f.guests
            lock.unlock()
            if Fit.count {
                func n(_ m: [Mesh]) -> String { m.map { String($0.idx.reduce(0) { $0 + $1.count } / 3) }.joined(separator: " ") }
                func wares(_ l: Int, _ s: [UInt8]) -> String {
                    let q = f.stock[l].filter { s.contains($0.show) }
                    return "\(q.reduce(0) { $0 + $1.geo.tris * $1.n } / 1000)k ("
                        + q.sorted { $0.geo.tris * $0.n > $1.geo.tris * $1.n }.prefix(5).map { "\($0.n)x\($0.geo.tris)" }.joined(
                            separator: " ") + ")"
                }
                print(
                    "shop \(j.name): front \(n(ms))  inside \(n(f.lod))  proxy \(n([f.solid]))"
                        + (f.stock.count > 1
                            ? "  goods at 2 m \(wares(0, [0, 1])), at 5 m \(wares(0, [0, 2])), at 9 m \(wares(1, [0, 1, 2]))" : "")
                        + "\n\(f.map)")
            }
        }
        if Fit.count {
            for a in J {
                for b in J where a.name != b.name {
                    var lo = V2(9, 9), hi = V2(-9, -9)
                    for i in 0...30 {
                        for k in 0...30 {
                            let x = (Float(i) / 30 - 0.5) * (a.w - 0.3), z = -Float(k) / 30 * plans[a.name]!.deep,
                                q = a.p + a.ex * x + V3(a.out.x, 0, a.out.y) * z - b.p, u = simd_dot(q, b.ex),
                                v = -(q.x * b.out.x + q.z * b.out.y)  // rooms that run into each other round a corner
                            if abs(u) < b.w / 2 - 0.15 && v > 0 && v < plans[b.name]!.deep {
                                lo = simd_min(lo, V2(x, z))
                                hi = simd_max(hi, V2(x, z))
                            }
                        }
                    }
                    if lo.x < 9 { print("rooms cross: \(a.name) x \(lo.x) … \(hi.x) z \(lo.y) … \(hi.y) in \(b.name)") }
                }
            }
        }
        if Fit.count {
            let K = c.row.kit
            print(
                "windows \(K.win) shutters \(K.shutOpen) \(K.shutHalf) \(K.shutClosed) rails \(K.guardRail) balconies \(K.balcony) ends \(K.ends) boxes \(K.box)"
            )
            for (g, q) in Goods.named.map({ ($0.0, Fit.tally[ObjectIdentifier($0.1)] ?? [0, 0, 0]) }).sorted(by: { $0.1[0] > $1.1[0] })
                .prefix(30)
            { print("  \(g) \(q)") }
        }
        c.parts.append(("shop light read MB", Double(read) / 1e6))
        c.parts.append(("shop light baked MB", Double(baked) / 1e6))
        Fit.clear()
        Good.clear()
        Heap.tidy()
        var staff: [Spot] = []
        defer {
            // in front of the list: they are filled first and come on top of the others
            c.spots = staff + c.spots
            c.staffed = staff.count
            for i in c.cafes.indices {
                c.cafes[i].first += staff.count
                c.cafes[i].last += staff.count
            }
        }
        for (i, j) in J.enumerated() {
            let frontID = c.world.models.count
            for (m, dz) in [(made[i]!.0, Float(0)), (made[i]!.1, -0.03)] {
                guard let m = m else { continue }
                let id = c.world.add(m), p = j.p + V3(j.out.x, 0, j.out.y) * dz
                if dz == 0, let fixed = fronts[i] {
                    m.lods[1].group()
                    c.shopFronts.append((id, m.lods[1]))
                    c.world.models[id].lods[1] = fixed
                }
                c.placed.append(
                    Placed(
                        model: id,
                        inst: SInst.axes(j.ex, V3(0, 1, 0), V3(j.out.x, 0, j.out.y), p, tint: V3(1, 1, 1), seed: plans[j.name]!.seed), p: p,
                        r: c.world.models[id].radius))
            }
            // where people sit and what the player bumps into
            let ex2 = V2(j.ex.x, j.ex.z), P2 = V2(j.p.x, j.p.z)
            func at(_ x: Float, _ z: Float) -> V2 { P2 + ex2 * x + j.out * z }
            func terrace(_ xs: [Float], _ z: Float) {
                for (k, x) in xs.enumerated() {
                    let q = at(x, z)
                    c.prop(0, q, 0)
                    for s in [Float(-1), 1] {
                        if k % 3 != 1 || s < 0 {
                            c.spots.append(Spot(p: q + ex2 * s * 0.62, h: headingOf(-ex2 * s), scene: "sit", prop: c.props.count))
                        }
                        c.prop(1, q + ex2 * s * 0.62, headingOf(-ex2 * s))
                    }
                }
            }
            let P = plans[j.name]!
            if P.seedNo != 0 {
                c.rooms.append(
                    Parlour(
                        p: P2, t: ex2, out: j.out, half: j.w / 2 - 0.15, d: P.deep, y: j.p.y + 0.12, seed: P.seed, times: P.f.times,
                        trade: P.f.kind == .bakery ? 0 : (P.f.kind == .primeur ? 1 : (P.f.kind == .cafe ? 3 : 2))))
            }
            if !people[i].isEmpty {
                // the lamp hangs a good step in front of whoever stands furthest back
                let z = min(-P.deep * 0.32, (people[i].map(\.z).min() ?? 0) + 1.9), n = j.w > 7 ? 2 : 1
                for k in 0..<n { c.keepers.append((v3(at((Float(k) + 0.5) / Float(n) * j.w - j.w / 2, z), j.p.y + 2.9), j.out, -z)) }
            }
            for g in people[i] {
                staff.append(Spot(p: at(g.x, g.z), h: headingOf(ex2 * sin(g.turn) + j.out * cos(g.turn)), scene: g.scene, prop: -1))
                c.whose.append(c.rooms.count - 1)
            }
            // the door, for those who go in and out, and the floor behind it
            let F = plans[j.name]!.f, deep = made[i]!.3, yaw = headingOf(j.out), s0 = c.spots.count, D = c.doors.count
            if let x = F.door, let grid = grids[i], let room = c.rooms.last {
                var o = Door(p: at(x, -0.02), out: j.out, y: j.p.y, wide: 1, high: 1, paint: F.paint, cafe: F.kind == .cafe)
                o.real = true
                o.times = F.times
                o.deep = min(max(0.45, deep), F.kind == .cafe ? 2.4 : 1.6)
                o.leaves = made[i]!.2.map {
                    (geo: $0.geo, at: j.p + j.ex * $0.at.x + V3(0, $0.at.y, 0) + V3(j.out.x, 0, j.out.y) * $0.at.z, yaw: yaw, flip: $0.flip)
                }
                let floor = ShopFloor(j.name, room, D, grid, F, o)
                floor.frontModel = frontID
                floor.roomModel = frontID + 1
                if deep > 0 { o.browse = floor.browsing(o.deep, people[i]) }
                c.doors.append(o)
                c.interiors.append(floor)
                if o.browse != nil { c.doorGrid[City.key(o.p, 40), default: []].append(D) }
            }
            if F.awning != nil, F.reach >= 1.2 { c.awnings.append((P2, j.out)) }
            defer {
                if F.kind == .cafe && c.spots.count > s0 {
                    c.cafes.append(
                        Terrasse(
                            mid: P2, t: ex2, out: j.out, first: s0, last: c.spots.count, door: c.doors.count > D ? D : -1,
                            reach: F.awning == nil ? 0 : 0.14 + F.reach))
                }
            }
            switch j.name {
            case "cafe":
                terrace([-3.4, -1.7, 1.7, 3.4], 1.05)
                terrace([-2.6, 2.6], 2.35)
                for x in [Float(-4.1), 4.1] { c.prop(5, at(x, 1.6), headingOf(ex2)) }
            case "bistrot": terrace([-1.7, 1.9], 1.0)
            case "primeur":
                let d = plans[j.name]!.f.door ?? 0
                for (a, b) in [(-j.w / 2 + 0.2, d - 0.5), (d + 0.5, j.w / 2 - 0.2)] where b - a > 0.3 {
                    c.addSeg(at(a, 0.45), at(b, 0.45), 0.42)
                }
            case "librairie": c.addSeg(at(-2.4, 0.45), at(-0.9, 0.45), 0.3)
            case "fleuriste": c.addSeg(at(-2.0, 0.5), at(0.5, 0.5), 0.35)
            default: break
            }
        }
    }

    // MARK: on the pavement and on the wall
    private static func aBoard(_ f: Fit, _ m: [Mesh], _ x: Float, _ z: Float, _ yaw: Float, _ k: Int, _ kind: Print = .board) {
        for l in 0..<3 {
            let t = Mesh(), q = simd_quatf(angle: -0.17, axis: V3(1, 0, 0))
            for s in [Float(0), .pi] {
                let g = Mesh()
                g.bx(-0.30, 0.30, 0, 0.06, -0.012, 0.012, .wood, V3(0.30, 0.16, 0.07))
                g.bx(-0.30, 0.30, 0.90, 0.98, -0.012, 0.012, .wood, V3(0.30, 0.16, 0.07))
                for e in [Float(-0.30), 0.25] { g.bx(e, e + 0.05, 0.06, 0.90, -0.012, 0.012, .wood, V3(0.30, 0.16, 0.07)) }
                g.card(V3(-0.25, 0.06, 0.004), V3(0.50, 0, 0), V3(0, 0.84, 0), kind, k)
                g.quad(
                    V3(0.25, 0.06, -0.004), V3(-0.25, 0.06, -0.004), V3(-0.25, 0.90, -0.004), V3(0.25, 0.90, -0.004), .flat,
                    V3(0.06, 0.06, 0.06))
                t.append(
                    g,
                    simd_float4x4(translationQuat: V3(0, 0, 0), simd_quatf(angle: s, axis: V3(0, 1, 0)))
                        * simd_float4x4(translationQuat: V3(0, 0, 0.18), q))
            }
            m[l].append(t, simd_float4x4(translationQuat: V3(x, 0, z), simd_quatf(angle: yaw, axis: V3(0, 1, 0))))
        }
    }
    /// one of the goods in every version of the front; four meshes: the first is the one from four metres on
    private static func set(_ m: [Mesh], _ g: Good, _ p: V3, _ yaw: Float, _ k: Float, _ dye: V3 = V3(1, 1, 1), tip: simd_quatf? = nil) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0))
        for l in 0..<3 { m[l].stamp(l == 0 && m.count == 4 ? g.mid : g.lod[l], p, tip.map { q * $0 } ?? q, V3(k, k, k), dye) }
    }
    private static func menu(_ m: [Mesh], _ x: Float, _ y: Float, _ z: Float, _ k: Int, _ kind: Print = .board) {
        for l in 0..<3 {
            m[l].bx(x - 0.20, x + 0.20, y, y + 0.52, z, z + 0.035, .wood, V3(0.10, 0.045, 0.02))
            m[l].card(V3(x - 0.17, y + 0.04, z + 0.036), V3(0.34, 0, 0), V3(0, 0.44, 0), kind, k)
        }
    }
    /// flat words on the glass
    private static func onGlass(
        _ m: [Mesh], _ s: String, _ font: String, _ x: Float, _ y: Float, _ cap: Float, _ c: V3 = V3(0.86, 0.84, 0.78), maxW: Float = 1.6,
        shade: V3? = nil
    ) {
        if let q = shade {
            for (l, d) in [(0, V2(0.050, -0.060)), (0, V2(-0.045, 0.035)), (1, V2(0.050, -0.060))] {
                m[l].text(s, font, V3(x + cap * d.x, y + cap * d.y, 0.005), cap: cap, maxW: maxW, .flat, q, l: 1)
            }
        }
        for l in 0..<2 { m[l].text(s, font, V3(x, y, 0.006), cap: cap, maxW: maxW, .flat, c, l: max(l, 0)) }
    }

    static let plans: [String: Plan] = {
        var p: [String: Plan] = [:]
        func T(
            _ k: Front.Kind, _ paint: V3, _ H: Float, _ stall: Float, _ top: Float, _ over: Float, door: Float?, _ name: String,
            _ line2: String, font: String, cap: Float, gap: Float = 0.06, ink: V3 = Shops.gilt, _ m: M = .gold, bars: [Float] = []
        ) -> Front {
            var f = Front()
            f.kind = k
            f.paint = paint
            f.H = H
            f.stall = stall
            f.top = top
            f.over = over
            f.door = door
            f.name = name
            f.line2 = line2
            f.font = font
            f.cap = cap
            f.gap = gap
            f.ink = ink
            f.letter = m
            f.bars = bars
            return f
        }
        var f = T(
            .cafe, V3(0.115, 0.016, 0.018), 3.78, 0.46, 2.72, 0.40, door: 0, ShopWords.text("cafe"), "", font: "Copperplate-Bold",
            cap: 0.30,
            gap: 0.14, bars: [-2.2, 2.2])
        f.awning = V3(0.20, 0.018, 0.022)
        f.reach = 2.0
        f.valance = ShopWords.text("cafe-detail")
        f.doorW = 1.05
        f.sheet = (.hours, 1)
        f.times = (7.5, 24.5)
        p["cafe"] = Plan(
            f: f, deep: 5.2, seed: warm, seedNo: 1, inside: { $0.cafe($1.stall, bistro: false) },
            outside: { f, m, w in
                menu(m, -w / 2 + 0.52, 1.25, 0.14, 1)
                aBoard(f, m, -0.95, 2.9, 0.25, 0)
                onGlass(m, ShopWords.text("cafe-glass"), "SnellRoundhand-Bold", -2.69, 2.06, 0.17, V3(0.17, 0.02, 0.02))
                onGlass(m, ShopWords.text("cafe-extra"), "Futura-Medium", 2.69, 2.10, 0.055, V3(0.17, 0.02, 0.02), maxW: 0.78)
            })
        f = T(
            .steel, V3(0.075, 0.085, 0.09), 3.30, 0.32, 2.78, 0, door: 0.98, ShopWords.text("opticien"), "", font: "Futura-Medium",
            cap: 0.16,
            gap: 0.08, ink: V3(0.85, 0.85, 0.83), .lens)
        f.relief = 0.02
        f.doorW = 0.95
        p["opticien"] = Plan(
            f: f, deep: 4.4, seed: plainLight, seedNo: 2, inside: { $0.opticien($1.stall) },
            outside: { f, m, w in
                f.blade(m, x: -w / 2 + 0.16, y: 3.05, w: 0.5) { q, l in
                    let n = l == 0 ? 20 : 10
                    for s in [Float(-1), 1] {
                        q.bar(
                            (0...n).map {
                                let t = Float($0) / Float(n) * 6.283
                                return V3(s * 0.125 + cos(t) * 0.09, -0.20 + sin(t) * 0.075, 0)
                            }, .gold, gilt, e: 2, seg: 6
                        ) { _ in V2(0.012, 0.010) }
                    }
                    q.beam(V3(-0.035, -0.18, 0), V3(0.035, -0.18, 0), 0.016, .gold, gilt)
                    for s in [Float(-1), 1] { q.beam(V3(s * 0.10, -0.12, 0), V3(s * 0.10, 0.05, 0), 0.006, .iron, Fit.iron) }
                }
            })
        f = T(
            .timber, V3(0.17, 0.235, 0.155), 3.12, 0.42, 2.46, 0, door: 1.45, ShopWords.text("fleuriste"), "", font: "Didot-Bold",
            cap: 0.19, gap: 0.18,
            ink: cream, .felt)
        f.relief = 0
        f.doorW = 0.92
        f.open = true
        p["fleuriste"] = Plan(
            f: f, deep: 4.2, seed: plainLight, seedNo: 3, inside: { $0.fleuriste($1.stall) },
            outside: { f, m, w in
                var r = RNG(31)
                for (j, z) in [Float(0.32), 0.66].enumerated() {
                    let n = j == 0 ? 7 : 6
                    for i in 0..<n {
                        let x = -w / 2 + 0.32 + Float(i) * 0.40 + Float(j) * 0.18, y: Float = j == 0 ? 0.30 : 0
                        if j == 0 {
                            for l in 0..<3 {
                                m[l].bx(x - 0.2, x + 0.2, y - 0.03, y, z - 0.17, z + 0.17, .boards, V3(0.8, 0.62, 0.42))
                                m[l].bx(x - 0.19, x - 0.15, 0, y - 0.03, z - 0.14, z + 0.14, .boards, V3(0.7, 0.54, 0.36))
                            }
                        }
                        let k = r.r(0.86, 1.04)
                        if r.chance(0.78) {
                            set(m, Goods.bucket, V3(x, y, z), r.f() * 6, k, V3(0.58, 0.60, 0.61))
                            set(m, Goods.bunches[(i * 3 + j * 4 + 1) % 10], V3(x, y + 0.13 * k, z), r.f() * 6, k * 1.08)
                        } else {
                            set(m, Goods.planter, V3(x, y, z), 0, 1.1, V3(0.50, 0.25, 0.14))
                            set(m, Goods.plants[(i + j) % 2], V3(x, y + 0.17, z), r.f() * 6, 1.1)
                        }
                    }
                }
                set(m, Goods.planter, V3(w / 2 - 0.25, 0, 0.42), 0, 1.7, V3(0.45, 0.43, 0.38))
                set(m, Goods.plants[2], V3(w / 2 - 0.25, 0.29, 0.42), 1, 1.3)
                set(m, Goods.tags[0], V3(-1.4, 0.30, 0.52), 0, 1.8)
                set(m, Goods.tags[1], V3(-0.4, 0.30, 0.52), 0, 1.8)
            }, finer: true)
        f = T(
            .timber, V3(0.115, 0.050, 0.022), 3.08, 0.55, 2.42, 0, door: 0.62, ShopWords.text("cordonnier"),
            ShopWords.text("cordonnier-detail"),
            font: "Rockwell-Bold", cap: 0.15, gap: 0.05, ink: V3(0.80, 0.60, 0.20), .felt)
        f.relief = 0
        f.doorW = 0.82
        p["cordonnier"] = Plan(
            f: f, deep: 3.4, seed: warm, seedNo: 4, inside: { $0.cordonnier($1.stall) },
            outside: { f, m, w in
                f.blade(m, x: -w / 2 + 0.10, y: 3.40, w: 0.40) { q, l in
                    q.bar(
                        Craft.curve([V3(-0.02, -0.03, 0), V3(-0.03, -0.20, 0), V3(-0.02, -0.32, 0)], 6), .iron, V3(0.35, 0.05, 0.03), e: 3,
                        seg: 8
                    ) { V2(0.055 - 0.012 * $0, 0.014) }
                    q.bar(
                        Craft.curve([V3(-0.055, -0.34, 0), V3(0.05, -0.345, 0), V3(0.15, -0.365, 0)], 6), .iron, V3(0.35, 0.05, 0.03), e: 3,
                        seg: 8
                    ) { V2(0.042 - 0.020 * $0, 0.014) }
                }
            })
        f = T(
            .timber, V3(0.58, 0.50, 0.34), 3.74, 0.58, 2.84, 0.42, door: 1.55, ShopWords.text("fromagerie"), "", font: "HoeflerText-Black",
            cap: 0.21, gap: 0.05, ink: V3(0.05, 0.10, 0.06), .felt)
        f.relief = 0.006
        f.awning = V3(0.66, 0.44, 0.08)
        f.stripe = V3(0.82, 0.77, 0.64)
        f.reach = 1.25
        p["fromagerie"] = Plan(
            f: f, deep: 4.4, seed: warm, seedNo: 5, inside: { $0.fromagerie($1.stall) },
            outside: { f, m, w in aBoard(f, m, -1.7, 0.75, -0.2, 3, .menu) })
        f = T(
            .timber, V3(0.012, 0.050, 0.052), 3.74, 0.52, 2.86, 0.40, door: -0.35, ShopWords.text("librairie"), "",
            font: "Baskerville-SemiBold", cap: 0.22, gap: 0.08)
        f.lamps = 3
        f.recess = 0
        p["librairie"] = Plan(
            f: f, deep: 5.0, seed: warm, seedNo: 6, inside: { $0.librairie($1.stall) },
            outside: { f, m, w in
                var r = RNG(61)
                let c = V3(0.30, 0.17, 0.08)
                for k in 0..<2 {
                    let x0 = -2.45 + Float(k) * 0.80, z: Float = 0.45
                    for l in 0..<3 {
                        m[l].bx(x0, x0 + 0.74, 0.62, 0.66, z - 0.22, z + 0.22, .wood, c)
                        m[l].bx(x0, x0 + 0.74, 0.66, 0.80, z + 0.20, z + 0.22, .wood, c)
                        m[l].bx(x0, x0 + 0.74, 0.66, 0.84, z - 0.22, z - 0.20, .wood, c, back: true)
                        m[l].bx(x0, x0 + 0.02, 0.66, 0.82, z - 0.2, z + 0.2, .wood, c, back: true)
                        m[l].bx(x0 + 0.72, x0 + 0.74, 0.66, 0.82, z - 0.2, z + 0.2, .wood, c, back: true)
                        for (a, b) in [(x0 + 0.03, z - 0.18), (x0 + 0.67, z - 0.18), (x0 + 0.03, z + 0.14), (x0 + 0.67, z + 0.14)] {
                            m[l].bx(a, a + 0.04, 0, 0.62, b, b + 0.04, .wood, c)
                        }
                    }
                    for j in 0..<2 {
                        let zz = z + 0.13 - Float(j) * 0.19, depth: Float = 0.145 * 0.9, h: Float = 0.205 * 0.82,
                            front = zz - 0.07 + depth / 2
                        m[2].slab(x0 + 0.04, x0 + 0.69, 0.665, 0.665 + h, front - depth, front, 1, .felt, V3(0.86, 0.82, 0.70), 2)
                        var x = x0 + 0.04
                        while x < x0 + 0.69 {
                            let i = r.i(16)
                            m[2].card(V3(x, 0.665, front), V3(0.022, 0, 0), V3(0, h, 0), .spine, i * 3)
                            for l in 0..<2 {
                                m[l].stamp(
                                    Goods.books[i].lod[min(l + 1, 2)], V3(x + 0.011, 0.665, zz - 0.07),
                                    simd_quatf(angle: .pi / 2 + r.r(-0.03, 0.03), axis: V3(0, 1, 0))
                                        * simd_quatf(angle: r.r(-0.05, 0.05), axis: V3(0, 0, 1)), V3(0.9, 0.82, 1), V3(1, 1, 1))
                            }
                            x += r.r(0.022, 0.030)
                        }
                    }
                }
                for l in 0..<2 {
                    m[l].text(
                        ShopWords.text("librairie-detail"), "Noteworthy-Bold", V3(-1.7, 0.73, 0.671), cap: 0.07, .felt,
                        V3(0.80, 0.70, 0.45), l: 1)
                }
            })
        f = T(
            .bakery, V3(0.155, 0.030, 0.022), 3.62, 0.60, 2.72, 0.38, door: 1.75, ShopWords.text("boulangerie"),
            ShopWords.text("boulangerie-detail"),
            font: "Didot-Bold", cap: 0.22, gap: 0.12)
        f.relief = 0.006
        f.sheet = (.hours, 0)
        f.times = (7, 20)
        p["boulangerie"] = Plan(
            f: f, deep: 4.3, seed: warm, seedNo: 7, inside: { $0.boulangerie($1.stall) },
            outside: { f, m, w in
                onGlass(
                    m, ShopWords.text("boulangerie-glass"), "SnellRoundhand-Bold", 0.33, 2.22, 0.125, V3(0.98, 0.95, 0.84), maxW: 1.95,
                    shade: V3(0.085, 0.012, 0.008))
                aBoard(f, m, 0.75, 0.70, 0.2, 2, .menu)
            })
        f = T(
            .steel, V3(0.020, 0.020, 0.021), 3.62, 0.22, 3.00, 0, door: 0.0, ShopWords.text("mode"), "", font: "Didot", cap: 0.20,
            gap: 0.22,
            bars: [-1.75, 1.75])
        f.relief = 0.03
        f.doorW = 1.1
        p["mode"] = Plan(
            f: f, deep: 5.0, seed: plainLight, seedNo: 8, inside: { $0.mode($1.stall, men: false) },
            outside: { f, m, w in
                for s in [Float(-1), 1] {
                    let x = s * 1.05
                    set(m, Goods.planter, V3(x, 0, 0.36), 0, 1.75, V3(0.50, 0.48, 0.44))
                    set(m, Goods.plants[3], V3(x, 0.29, 0.36), s, 1.25)
                }
            })
        f = T(
            .arch, V3(0.105, 0.016, 0.022), 4.10, 0.55, 2.62, 0, door: 1.25, ShopWords.text("cave"), "", font: "Optima-Bold", cap: 0.21,
            gap: 0.16, ink: V3(0.055, 0.045, 0.04), .iron, bars: [-1.25, 1.25])
        f.relief = 0.02
        p["cave"] = Plan(
            f: f, deep: 4.4, seed: warm, seedNo: 9, inside: { $0.cave($1.stall) },
            outside: { f, m, w in
                for l in 0..<3 {
                    let c = V3(0.70, 0.46, 0.25)
                    m[l].lathe(
                        V3(-w / 2 + 0.30, 0, 0.40),
                        [V2(0.20, 0), V2(0.26, 0.20), V2(0.27, 0.36), V2(0.26, 0.52), V2(0.20, 0.72), V2(0.001, 0.70)], [22, 10, 6][l],
                        .boards, c)
                    if l < 2 {
                        for y in [Float(0.09), 0.24, 0.48, 0.63] {
                            let q: Float = y < 0.15 || y > 0.6 ? 0.232 : 0.268
                            m[l].lathe(
                                V3(-w / 2 + 0.30, 0, 0.40), [V2(q, y - 0.018), V2(q + 0.006, y), V2(q, y + 0.018)], l == 0 ? 22 : 10, .iron,
                                V3(0.12, 0.11, 0.10))
                        }
                    }
                }
                set(m, Goods.plants[0], V3(-w / 2 + 0.30, 0.70, 0.40), 0, 1.0)
            })
        f = T(
            .steel, V3(0.66, 0.69, 0.67), 3.70, 0.30, 2.95, 0, door: 0, ShopWords.text("pharmacie"), "", font: "AvenirNext-DemiBold",
            cap: 0.20, gap: 0.10, ink: V3(0.015, 0.22, 0.09), .lens, bars: [-2.0, 2.0])
        f.relief = 0.035
        f.doorW = 1.3
        f.sheet = (.hours, 2)
        f.times = (8.5, 20.5)
        p["pharmacie"] = Plan(
            f: f, deep: 2.36, seed: cold, seedNo: 10, inside: { $0.pharmacie($1.stall) },
            outside: { f, m, w in
                f.blade(m, x: -w / 2 + 0.25, y: 3.95, w: 0.80) { q, l in
                    let g = V3(0.02, 0.60, 0.16), d = V3(0.03, 0.10, 0.05)
                    for (a, b, c, e) in [(Float(-0.40), Float(0.40), Float(-0.60), Float(-0.32)), (-0.14, 0.14, -0.86, -0.06)] {
                        q.bx(a, b, c, e, 0.0, 0.05, .lens, d)
                    }
                    for k in 0..<3 {
                        let i = 0.030 + Float(k) * 0.040, t: Float = 0.013
                        for (x0, x1, y0, y1) in [
                            (-0.40 + i, -0.14 + i, -0.60 + i, -0.60 + i + t), (-0.40 + i, -0.14 + i, -0.32 - i - t, -0.32 - i),
                            (0.14 - i, 0.40 - i, -0.60 + i, -0.60 + i + t), (0.14 - i, 0.40 - i, -0.32 - i - t, -0.32 - i),
                            (-0.40 + i, -0.40 + i + t, -0.60 + i, -0.32 - i), (0.40 - i - t, 0.40 - i, -0.60 + i, -0.32 - i),
                            (-0.14 + i, 0.14 - i, -0.86 + i, -0.86 + i + t), (-0.14 + i, 0.14 - i, -0.06 - i - t, -0.06 - i),
                            (-0.14 + i, -0.14 + i + t, -0.86 + i, -0.60 + i), (-0.14 + i, -0.14 + i + t, -0.32 - i, -0.06 - i),
                            (0.14 - i - t, 0.14 - i, -0.86 + i, -0.60 + i), (0.14 - i - t, 0.14 - i, -0.32 - i, -0.06 - i)
                        ] { if l == 2 { q.face(x0, x1, y0, y1, 0.054, .signal, g) } else { q.bx(x0, x1, y0, y1, 0.05, 0.054, .signal, g) } }
                    }
                }
                for l in 0..<2 {
                    m[l].text(
                        ShopWords.text("pharmacie-detail"), "AvenirNext-DemiBold", V3(0, 3.08, 0.057), cap: 0.05, maxW: 5,
                        spacing: 0.1, .felt, V3(0.05, 0.25, 0.12), l: l)
                }
            })
        f = T(
            .shut, V3(0.16, 0.20, 0.24), 3.24, 0, 2.62, 0, door: nil, ShopWords.text("ferme"), "", font: "Futura-Bold", cap: 0.20,
            gap: 0.20,
            ink: V3(0.46, 0.46, 0.42), .felt)
        f.relief = 0
        p["ferme"] = Plan(f: f, deep: 1, seed: 0.5, seedNo: 0, inside: { _, _ in })
        f = T(
            .timber, V3(0.050, 0.021, 0.013), 3.42, 0.56, 2.60, 0.34, door: 1.42, ShopWords.text("chocolatier"),
            ShopWords.text("chocolatier-detail"),
            font: "BodoniSvtyTwoITCTT-Bold", cap: 0.21, gap: 0.10)
        f.lamps = 2
        p["chocolatier"] = Plan(f: f, deep: 4.0, seed: warm, seedNo: 11, inside: { $0.chocolatier($1.stall) })
        f = T(
            .cafe, V3(0.27, 0.022, 0.018), 3.46, 0.44, 2.58, 0.34, door: 0.2, ShopWords.text("bistrot"), "", font: "Cochin-Bold", cap: 0.20,
            gap: 0.10, ink: V3(0.84, 0.70, 0.40), .felt)
        f.relief = 0
        f.awning = V3(0.32, 0.024, 0.02)
        f.stripe = V3(0.80, 0.75, 0.62)
        f.reach = 1.5
        f.sheet = (.hours, 1)
        f.times = (7.5, 24.5)
        p["bistrot"] = Plan(
            f: f, deep: 4.6, seed: warm, seedNo: 12, inside: { $0.cafe($1.stall, bistro: true) },
            outside: { f, m, w in
                menu(m, w / 2 - 0.30, 1.2, 0.14, 0, .menu)
                for l in 0..<3 {
                    let n = [60, 24, 8][l]
                    for (a, b) in [(-w / 2 + 0.28, Float(-0.36)), (Float(0.76), w / 2 - 0.28)] {
                        m[l].lamp = 0.30
                        for i in 0..<n {
                            let x0 = mix(a, b, Float(i) / Float(n)), x1 = mix(a, b, Float(i + 1) / Float(n)), k: Float = 42
                            m[l].quad(
                                V3(x0, 0.50, -0.05 + sin(x0 * k) * 0.012), V3(x1, 0.50, -0.05 + sin(x1 * k) * 0.012),
                                V3(x1, 1.28, -0.05 + sin(x1 * k) * 0.006), V3(x0, 1.28, -0.05 + sin(x0 * k) * 0.006), .canvas,
                                V3(0.78, 0.71, 0.58) * (0.74 + 0.26 * sin((x0 + x1) / 2 * k + 0.9)))
                        }
                        m[l].lamp = 0
                        m[l].bx(a, b, 1.28, 1.295, -0.056, -0.044, .gold, Fit.brass)
                    }
                }
            })
        f = T(
            .timber, V3(0.25, 0.34, 0.37), 3.72, 0.50, 2.84, 0.38, door: -1.7, ShopWords.text("vaisselle"), "", font: "GillSans-SemiBold",
            cap: 0.19, gap: 0.14, ink: V3(0.88, 0.85, 0.76), .felt)
        f.relief = 0.004
        p["vaisselle"] = Plan(
            f: f, deep: 4.6, seed: warm, seedNo: 13, inside: { $0.vaisselle($1.stall) },
            outside: { f, m, w in
                f.blade(m, x: w / 2 - 0.16, y: 3.45, w: 0.44) { q, l in
                    q.stamp(
                        Goods.teapot.lod[l], V3(0, -0.24, 0), simd_quatf(angle: 0, axis: V3(0, 1, 0)), V3(1.3, 1.3, 0.5),
                        V3(0.66, 0.30, 0.14))
                }
            })
        f = T(
            .timber, V3(0.014, 0.020, 0.036), 3.72, 0.46, 2.88, 0.36, door: 1.9, ShopWords.text("tailleur"),
            ShopWords.text("tailleur-detail"),
            font: "Copperplate-Bold", cap: 0.25, gap: 0.30)
        f.lamps = 3
        p["tailleur"] = Plan(f: f, deep: 4.8, seed: warm, seedNo: 14, inside: { $0.mode($1.stall, men: true) })
        f = T(
            .primeur, V3(0.030, 0.105, 0.045), 3.58, 0.40, 2.74, 0, door: 0.95, ShopWords.text("primeur"), ShopWords.text("primeur-detail"),
            font: "AmericanTypewriter-Bold", cap: 0.19, gap: 0.04, ink: V3(0.88, 0.82, 0.62), .felt)
        f.relief = 0
        f.open = true
        f.doorW = 1.0
        f.awning = V3(0.035, 0.16, 0.065)
        f.stripe = V3(0.82, 0.80, 0.70)
        f.reach = 1.9
        p["primeur"] = Plan(f: f, deep: 4.2, seed: plainLight, seedNo: 15, inside: { f, _ in f.primeur() })
        f = T(
            .arch, V3(0.022, 0.050, 0.036), 4.02, 0.42, 2.62, 0, door: 2.15, ShopWords.text("antiquaire"), "", font: "Didot-Bold",
            cap: 0.21, gap: 0.42,
            ink: V3(0.030, 0.055, 0.042), .paint, bars: [-2.15, 0, 2.15])
        f.relief = 0.02
        p["antiquaire"] = Plan(
            f: f, deep: 4.8, seed: warm, seedNo: 16, inside: { $0.antiquaire($1.stall) },
            outside: { f, m, w in
                set(m, Goods.bentwood, V3(-1.08, 0, 0.42), 0.35, 1.0)
                set(m, Goods.mirror, V3(-1.08, 0.47, 0.36), 0.3, 0.62)
            })
        f = T(
            .steel, V3(0.44, 0.135, 0.022), 3.36, 0.40, 2.80, 0, door: -1.02, ShopWords.text("disquaire"), "", font: "Phosphate-Solid",
            cap: 0.24,
            gap: 0.08, ink: V3(0.90, 0.84, 0.68), .lens)
        f.relief = 0.012
        p["disquaire"] = Plan(
            f: f, deep: 4.2, seed: warm, seedNo: 17, inside: { $0.disquaire($1.stall) },
            outside: { f, m, w in
                onGlass(
                    m, ShopWords.text("disquaire-detail"), "Futura-Medium", (w / 2 - 0.62) / 2, 2.14, 0.085, V3(0.98, 0.93, 0.80),
                    maxW: min(w / 2 + 0.45 - 0.35, 2.2), shade: V3(0.05, 0.016, 0.008))
            })
        f = T(
            .timber, V3(0.155, 0.018, 0.020), 3.70, 0.50, 2.80, 0.36, door: 1.35, ShopWords.text("tabac"), ShopWords.text("tabac-detail"),
            font: "Futura-Bold", cap: 0.22, gap: 0.14, ink: V3(0.88, 0.82, 0.68), .felt)
        f.line2 = ShopWords.text("tabac-glass")
        f.relief = 0
        f.sheet = (.hours, 3)
        f.times = (7, 21)
        p["tabac"] = Plan(
            f: f, deep: 2.6, seed: warm, seedNo: 18, inside: { $0.tabac($1.stall) },
            outside: { f, m, w in
                f.blade(m, x: -w / 2 + 0.2, y: 3.98, w: 0.36) { q, l in
                    let k = l == 0 ? 14 : 8
                    for (y0, s) in [(Float(-0.46), Float(1)), (-0.46, -1)] {
                        let a = V3(0, y0 + s * 0.40, 0)
                        q.quad(
                            V3(-0.17, y0, 0.0), V3(0.17, y0, 0.0), a + V3(0.05, 0, 0), a - V3(0.05, 0, 0), .signal, V3(0.78, 0.035, 0.03),
                            n: V3(0, 0, 1))
                    }
                    q.text(
                        ShopWords.text("tabac-extra"), "AvenirNextCondensed-Heavy", V3(0, -0.46, 0.004), cap: 0.075, maxW: 0.27, .signal,
                        V3(0.95, 0.9, 0.85),
                        l: min(l, 1))
                    _ = k
                }
            })
        return p
    }()
}
extension Fit {
    func disquaire(_ st: Float) {
        room(wall: V3(0.20, 0.10, 0.075), floor: (.boards, V3(0.40, 0.30, 0.22)), cut: V2(0.72, -1.60))
        let a = -w / 2, b = w / 2, e: Float = 0.72, w2 = e - a
        each { m, l in
            m.quad(
                V3(0.94, 1.15, -1.588), V3(1.42, 1.15, -1.588), V3(1.42, 1.789, -1.588), V3(0.94, 1.789, -1.588), .gallery, V3(1, 1, 1),
                uv: Gallery.uv(self.pics[1]))
        }
        func sleeve(_ m: Mesh, _ l: Int, _ o: V3, _ x: V3, _ y: V3, _ i: Int, _ c: V3 = V3(1, 1, 1)) { m.card(o, x, y, .sleeve, i, c) }
        box(a + 0.04, b - 0.04, y0, st, -0.75, -0.04, .boards, V3(0.5, 0.36, 0.24), 3)
        for j in 0..<2 {
            let y = st + Float(j) * 0.36, z: Float = -0.16 - Float(j) * 0.26
            for (u, v) in beside(a + 0.05, b - 0.05, y, z - 0.1, z + 0.03) {
                board(u, v, y + 0.012, z - 0.1, z + 0.03, .wood, V3(0.14, 0.07, 0.04), t: 0.012)
                let n = max(1, Int((v - u) / 0.345)), step = (v - u) / Float(n)
                for i in 0..<n {
                    let X = u + step * (Float(i) + 0.5) - 0.155 + r.r(-0.008, 0.008), k = i * 5 + j * 3
                    each { m, l in
                        sleeve(m, l, V3(X, y + 0.012, z), V3(0.31, 0, 0), V3(0, 0.30, -0.08), k)
                        if l < 2 {
                            m.quad(
                                V3(X + 0.31, y + 0.012, z - 0.001), V3(X, y + 0.012, z - 0.001), V3(X, y + 0.312, z - 0.081),
                                V3(X + 0.31, y + 0.312, z - 0.081), .felt, V3(0.55, 0.53, 0.48))
                        }
                    }
                }
            }
        }
        refit { close in
            for (x0, x1) in [(a + 0.05, a + 0.75), (e - 0.75, e - 0.05)] {
                var z: Float = -1.35
                while z > -d + 0.6 {
                    let Z = z
                    // Leave a turning space at the end of the window. Still draw every sleeve seed.
                    let keep = !close || x0 > -1 || z < -1.4
                    if keep { box(x0, x1, y0, 0.72, Z - 0.42, Z, .boards, V3(0.55, 0.40, 0.27), 7, s: true) }
                    for q in 0..<2 {
                        let xx = x0 + 0.02 + Float(q) * 0.345
                        // Draw the old nine extra picks as well, to keep the next bin's seed.
                        for k in 0..<(20 + 9) {
                            let zz = Z - 0.03 - Float(k) * 0.018, y = 0.70 + r.r(0, 0.012), lean = -0.045 - r.f() * 0.02, i = r.i(16),
                                c = r.r(0.7, 1)
                            if keep && k < 20 {
                                each(k == 0 ? 2 : (k % 2 == 0 && k < 18 ? 1 : 0)) { m, _ in
                                    m.card(V3(xx, y, zz), V3(0.31, 0, 0), V3(0, 0.17, lean), .sleeve, i, V3(1, 1, 1) * c)
                                }
                            }
                        }
                        if keep { lod[2].slab(xx, xx + 0.31, 0.72, 0.86, Z - 0.38, Z - 0.10, 9, .felt, V3(0.4, 0.3, 0.25)) }
                    }
                    z -= 0.46
                }
            }
        }
        for j in 0..<4 {
            for i in 0..<Int((w2 - 0.3) / 0.36) {
                let k = i * 3 + j * 5 + 2
                each { m, l in
                    sleeve(m, l, V3(a + 0.2 + Float(i) * 0.36, 1.05 + Float(j) * 0.36, -self.d + 0.012), V3(0.31, 0, 0), V3(0, 0.31, 0), k)
                }
            }
        }
        counter(-0.55, 0.75, -d + 0.95, deep: 0.45, .wood, V3(0.30, 0.13, 0.05), top: (.lens, V3(0.05, 0.05, 0.05)))
        each(1) { m, l in
            for x in [Float(-0.25), 0.35] {
                m.bx(x - 0.21, x + 0.21, self.y0 + 1.02, self.y0 + 1.10, -self.d + 0.52, -self.d + 0.88, .leather, V3(0.05, 0.05, 0.05))
                m.lathe(
                    V3(x - 0.03, self.y0 + 1.10, -self.d + 0.70), [V2(0.15, 0), V2(0.15, 0.010), V2(0.05, 0.011), V2(0.001, 0.012)],
                    l == 0 ? 26 : 12, .lens, V3(0.012, 0.012, 0.013))
                m.lathe(V3(x - 0.03, self.y0 + 1.112, -self.d + 0.70), [V2(0.045, 0), V2(0.001, 0.001)], 12, .felt, V3(0.55, 0.12, 0.05))
            }
        }
        for i in 0..<3 {
            pendant(
                a + w2 * (Float(i) + 0.5) / 3, 2.35, -2.0, [V2(0.14, 0), V2(0.13, 0.04), V2(0.05, 0.11), V2(0.03, 0.14)], .paint,
                V3(0.42, 0.13, 0.02), glow: V3(1, 0.76, 0.42), 1.3)
        }
        spots(3, z: -0.6, 0.9)
    }
}

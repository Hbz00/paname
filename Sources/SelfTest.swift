import SpriteKit
import Metal
import AppKit
import simd
import AVFoundation

/// `Paname --test <outdir> <scenario>`: plays scripted scenes without a window, writes screenshots and prints measurements.
enum SelfTest {
    static var g: Game!, r: Renderer!, out = "", clock: Double = 0, tickMax: Double = 0, tickSum: Double = 0, ticks = 0
    static func log(_ s: String) {
        print(s)
        fflush(stdout)
    }
    struct Result {
        var passed = 0, failed = 0, unknown = false
        var code: Int32 { unknown ? 2 : failed > 0 || passed == 0 ? 1 : 0 }
        var summary: String { "\(passed) passed, \(failed) failed" }
        mutating func record(_ ok: Bool) {
            if ok { passed += 1 } else { failed += 1 }
        }
    }
    private static let resultLock = NSLock()
    private static var result = Result()
    static var checks: Int {
        resultLock.lock()
        defer { resultLock.unlock() }
        return result.passed + result.failed
    }

    // Setup checks must never hide an empty selection, even in a batch.
    static func tested(_ name: String, _ body: () -> Void) {
        let before = checks
        body()
        requireChecks(after: before, name: name)
    }

    static func requireChecks(after before: Int, name: String) {
        if checks == before { check(false, "\(name) ran no checks") }
    }

    static func requireNames(_ names: [String], _ known: [String]) {
        if let name = names.first(where: { !known.contains($0) }) {
            stop("unknown name '\(name)'", unknown: true)
        }
    }

    static func check(_ ok: Bool, _ s: String) {
        resultLock.lock()
        defer { resultLock.unlock() }
        result.record(ok)
        log((ok ? "PASS  " : "FAIL  ") + s)
    }
    static func stop(_ reason: String, unknown: Bool = false) -> Never {
        check(false, reason)
        finish(unknown: unknown)
    }
    static func finish(unknown: Bool = false) -> Never {
        resultLock.lock()
        if result.passed == 0 && result.failed == 0 {
            result.record(false)
            log("FAIL  scenario ran no checks")
        }
        result.unknown = unknown
        log(result.summary)
        _exit(result.code)
    }
    static func sim(_ secs: Float, _ keys: [UInt16] = [], until: () -> Bool = { false }, each: () -> Void = {}) {
        for k in keys { g.input.key(k, true) }
        var t: Float = 0
        while t < secs {
            each()
            g.slowest = ""
            let a = CACurrentMediaTime()
            g.tick(1 / 60)
            let d = CACurrentMediaTime() - a
            tickMax = max(tickMax, d)
            if d > 0.012 { spikes.append(String(format: "%.0fms@%.0f step %d [%@]", d * 1000, g.time, g.missions.step, g.slowest)) }
            tickSum += d
            ticks += 1
            probe?()
            t += 1 / 60
            clock += 1.0 / 60
            if until() { break }
        }
        for k in keys { g.input.key(k, false) }
    }
    static let big = ProcessInfo.processInfo.environment["SHOT"].flatMap { Int($0) } ?? 1280,
        tall = ProcessInfo.processInfo.environment["TALL"].flatMap { Int($0) } ?? big * 5 / 8,
        sharp = ProcessInfo.processInfo.environment["SHARP"].flatMap { Float($0) } ?? 0.667
    /// looks on after every tick of a test; `blind`: no pictures, for tests that only count
    static var probe: (() -> Void)?, blind = false, chosen: Set<Int>? = nil
    static func writeJPEG(_ image: CGImage, _ quality: Double, _ path: String) {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            return check(false, "encode JPEG")
        }
        let url = URL(fileURLWithPath: path)
        check(!data.isEmpty && (try? data.write(to: url)) != nil, "write \(url.lastPathComponent)")
    }

    static func shot(_ name: String, _ frames: Int = 26) {
        if blind { return }
        let w = big, h = tall
        g.hud.size = CGSize(width: 1280, height: 800)
        g.sky.weather(wet: g.wet, rain: g.rain)
        g.atmosphere(0)
        g.models.settle(g.vehicles, g.scene.cam.pos)
        g.hud.update(Float(0.0001))
        r.resize(w, h, sharp)
        r.save(g.scene, time: g.time, hud: noHud ? nil : g.hud, to: out + "/" + name + ".jpg", frames: frames)
    }
    static var noHud = false
    static func put(_ p: V2, _ h: Float) {
        City.town?.arrive(p)
        g.player.pos = p
        g.player.y = City.ground(p) + g.curbHeight(p)
        g.player.heading = h
        g.yaw = h
        g.pitch = 0.12
        g.sinceMouse = 9
        g.popT = 0
        for _ in 0..<16 { g.populate() }
    }
    /// a vehicle of this kind in the road near p, and her at its wheel; no if she did not get into this very one
    @discardableResult static func drop(_ k: Kind, _ p: V2, _ c: Int = 4) -> Bool {
        let s = g.roadSpot(p)
        g.vehicles.removeAll { v in
            if dist(v.pos, s.0) < 9 {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        let v = g.spawnCar(k, c, s.0, s.1)
        v.mission = true
        g.player.pos = k == .bus ? s.0 + perp(v.fwd) * (v.hw + 0.8) + v.fwd * BusCar.driver.z : s.0 - perp(v.fwd) * (v.hw + 0.8)
        g.yaw = s.1
        let asked = Date()
        while CarDoor.has(k) && CarDoor.of(k, g.models) == nil && -asked.timeIntervalSinceNow < 5 { usleep(4000) }
        if -asked.timeIntervalSinceNow > 0.02 { log(String(format: "door of the %@ cut in %.2f s", "\(k)", -asked.timeIntervalSinceNow)) }
        // twice: she hurries. The door is opened first, so wait until she is in
        g.input.hit("use")
        sim(0.05)
        if g.player.vehicle == nil { g.input.hit("use") }
        sim(7, until: { g.player.vehicle === v && g.player.mount == nil })
        if g.player.vehicle !== v {
            let P = g.player
            log(
                "not in the \(k): down \(P.downT) mount \(P.mount != nil) climbing \(P.fig.scan?.climbing ?? false) going \(P.going.map { "\($0.t) s side \($0.side)" } ?? "no") \(dist(P.pos, v.pos)) m from it, locked \(v.locked) dead \(v.dead) speed \(len(v.vel)) room \(g.room(v, 1)) \(g.room(v, -1)) aiming \(P.aiming) gone \(P.gone)"
            )
        }
        sim(0.05)
        return g.player.vehicle === v
    }

    static func loading() {
        let cast = Set(Cast.company.map(\.name)), staff = Set((Crowd.waiters + Crowd.keepers).map(\.name))
        check(
            cast.intersection(staff) == (Life.active ? staff : Town.wanted ? Set(Crowd.waiters.map(\.name)) : [])
                && Crowd.bus.allSatisfy { cast.contains($0.name) },
            "street life sews all staff on the small map and only waiters in town, both keep the bus drivers")
        let z = Crowd.zelie, h = Body.helmeted(z)
        check(
            z.name != h.name && Closet.key(z) != Closet.key(h) && Hair.seed(z.name) == Hair.seed(h.name) && cast.contains(h.name),
            "the helmet changes the mesh and keeps the clothing seed")
        let jobs = Cast.sewingOrder(Cast.company).map(\.name), first = jobs.prefix { $0 != Crowd.bus[0].name }
        check(
            jobs.sorted() == Cast.company.map(\.name).sorted() && first.contains(z.name) && first.contains(h.name),
            "both jackets are sewn ahead of the bus shirts without changing the cast")
        let fit = Wardrobe.Fit(
            [], Cast.Base(),
            Cast.Skel(pos: [.zero, V3(0, 0.9, 0), V3(0, 1.5, 0.125)], parent: [], child: [], name: ["", "", "Bip01 Neck"]))
        check(fit.zc(0.9) == 0 && fit.zc(1.5) == 0.1, "the clothing axis follows the neck above the hips")
        let loom = Loom([.zero, V3(2, 0, 0), .zero, V3(2, 0, 0)])
        loom.w[2] = 0
        for i in [0, 2] { loom.tie(i, i + 1, 0.5, 1) }
        loom.fall(1, 1, damp: 0, rub: 0) { _, _ in (0, .zero) }
        check(
            loom.p[0].x == 0.5 && loom.p[1].x == 1.5 && loom.p[2] == .zero && abs(loom.p[3].x - 1) < 1e-6,
            "a thread shares the pull unless one end is pinned")
        var box = Vox(.zero, V3(3, 4, 5), 1)
        let wall = Mesh(), ray = V3(0, 0, 1)
        wall.quad(V3(1, 2, 3), V3(1.5, 2, 3), V3(1.5, 2.5, 3), V3(1, 2.5, 3), .wood, .zero)
        box.fill(wall)
        check(
            box.free(V3(1, 2, 0), ray, 2) == 1 && box.free(V3(1, 2, 0), ray, 3) == 0 && box.free(V3(2, 1, 0), ray, 6) == 1,
            "shop rays stop in the occupied cell only")
        func lot(_ i: Int) -> [UInt64]? {
            var r = RNG(UInt64(i))
            return i % 5 == 0 ? nil : [r.next(), r.next()]
        }
        let a = (0..<67).map(lot)
        check([1, 4, 32].allSatisfy { Many.map(a.count, part: $0, lot) == a }, "parallel squares and signs keep their order and dice")
        let bytes = Array(UInt8(0)...68)
        var whole = BakeKey(), chunks = whole
        bytes.withUnsafeBytes { whole.update($0) }
        Array(bytes.prefix(16)).withUnsafeBytes { chunks.update($0) }
        Array(bytes.dropFirst(16)).withUnsafeBytes { chunks.update($0) }
        check(whole.h == chunks.h, "closet records and trailing index have the same stamp when mapped")
        let u = URL(fileURLWithPath: out).appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: u) }
        var k = BakeKey()
        k.add([Float(3), 4])
        var c = ShopLight(u, k, 10)
        c.put([Float(1), 2])
        c.put([UInt16(7)])
        c.save()
        var r = ShopLight(u, k, 10), ok = r.hit
        if ok {
            r.take(8) { ok = $0.loadUnaligned(as: V2.self) == V2(1, 2) }
            r.take(2) { ok = ok && $0.loadUnaligned(as: UInt16.self) == 7 }
        }
        var other = k
        other.add([UInt8(1)])
        check(ok && !ShopLight(u, other, 10).hit, "shop light round trip and changed input")
        guard var d = try? Data(contentsOf: u) else { return check(false, "shop light written") }
        d[8] ^= 1
        try? d.write(to: u, options: .atomic)
        let bad = !ShopLight(u, k, 10).hit
        try? d.dropLast().write(to: u, options: .atomic)
        check(bad && !ShopLight(u, k, 10).hit, "shop light rejects damage and short files")
    }
    static func layouts() {
        loading()
        typealias Person = MemoryLayout<GPerson>
        check(
            MemoryLayout<FrameU>.stride == 960 && MemoryLayout<FrameU>.offset(of: \.org) == 928
                && MemoryLayout<FrameU>.offset(of: \.deep) == 944 && MemoryLayout<FrameU>.offset(of: \.idx) == 768
                && MemoryLayout<PV>.stride == 32 && MemoryLayout<PV>.offset(of: \.aux) == 28, "frame and packed corner")
        check(
            MemoryLayout<FrameU>.offset(of: \.air) == 912 && MemoryLayout<SIMD4<UInt32>>.stride == 16,
            "reference flag and three ray counts with dispatch sizes")
        do {
            let ring = [[MM(0, 0), MM(256000, 0), MM(256000, 256000), MM(0, 256000)]]
            var t = PlanTile(x: 0, z: 0, heights: Array(repeating: 800, count: 289))
            t.areas = [
                PlanArea(id: 1, kind: .road, rings: ring, y: [[800, 800, 800, 800]]),
                PlanArea(id: 2, kind: .road, level: -1, rings: ring, y: [[200, 200, 200, 200]])
            ]
            let l = TownLay(t, lanes: []), p = V2(3, 4.95), g = TileGround(l)
            check(l.stand(p, 8)?.0 == 8 && l.stand(p, 2)?.0 == 2, "bridge and quay at the same point")
            g.riser(V2(1, 5), V2(6, 5), 0.16, 0.16, 8.16, 8.16, V2(0, 1))
            var u = Under(h: 8), b = Under(h: 2)
            g.wheel(p, 8, &u)
            g.wheel(p, 2, &b)
            check(u.up == 0.16 && b.up == 0, "only the upper tyre meets the kerb")
            g.post(p, 0.15, low: true)
            g.line(V2(1, 7), V2(6, 7), 9)
            let w = World()
            w.origin.x = -256
            let a = Solids.rise(w, ground: g)()
            check(
                a.span.count == 2 && a.span[0].x > 7 && a.span[1].y < 4 && a.depth(p - V2(256, 0)).0 < 0,
                "square offset, parapet and post below")
            let s = Solids()
            s.add([V2(1, 1), V2(2, 1), V2(2, 2), V2(1, 2)], 2, 3)
            var hit: Float = 1
            s.ray(0, V2(0, 1.5), V2(4, 0), 1, 0, &hit)
            check(hit == 1, "under an awning")
            s.ray(0, V2(0, 1.5), V2(4, 0), 2.5, 0, &hit)
            check(hit == 0.25, "into an awning")
        }
        do {
            let thin = Limbs.folded(0.28, 0.24, 0.06), thick = Limbs.folded(0.28, 0.24, 0.105)
            check(abs(thin - 0.182) < 0.002 && thick > 0.26 && thick < 0.27, "the elbow stops at 140 degrees, sooner in thick sleeves")
        }
        for back in [false, true] {
            let rest = Pose.fall(1, left: 99, back: back)
            var a = rest, b = rest, c = rest
            let v = V2(3, back ? -5 : 5)
            a.trail(0.75, v, back: back)
            b.trail(1.4, v, back: back)
            c.trail(2, .zero, back: back)
            check(
                a.aL.z < rest.aL.z && a.lR.z < rest.lR.z && abs(a.kL - b.kL) > 0.05 && a.eR != b.eR && c.aL == rest.aL && c.kL == rest.kL,
                "arms and legs trail a slide and settle")
        }
        do {
            let trunk = V3(0, 3, 0.26), left = V3(-0.19, 3, 0.24), side = Game.around([trunk], 4, 0),
                pair = Game.around([trunk, V3(0.45, 3, 0.24)], 4, 0)
            check(
                abs(side.x) * 0.75 > trunk.z && Game.around([left], 4, 0).x > 0 && pair.x < 0,
                "round a trunk, one to the left and two together")
            check(
                Game.around([trunk], 2, 0) == .zero && Game.around([V3(-0.5, 3, 0.26)], 4, 0) == .zero
                    && Game.around([trunk], 4, 0, sides: false).y > 0.25, "a wall before the trunk, and no room beside it")
        }
        let fine = "-60,125,-20,132,11,0,1.7,0.8"
        check(
            Measure.views(fine)?.first?.count == 8 && Measure.views(fine + ";" + fine + ",-1,0,62")?.count == 2
                && [
                    "", ";", "-60,125,-20", "-60,125,-20,132,11,0,1.7", "-60,125,,132,11,0,1.7,0.8", "-60,125,x,132,11,0,1.7,0.8",
                    "nan,125,-20,132,11,0,1.7,0.8", "-60,125,-60,125,11,0,1.7,0.8", "-60,125,-20,132,25,0,1.7,0.8",
                    "-60,125,-20,132,11,2,1.7,0.8", fine + ";1,2"
                ].allSatisfy { Measure.views($0) == nil }, "reference views that cannot be drawn are turned away")
        check(
            Measure.parts("", 1392, 800) == [] && Measure.parts("0,0,1392,800;1382,790,10,10", 1392, 800)?.count == 2
                && [
                    "10,10,0,100", "10,10,100,0", "10,10,-5,5", "-1,0,10,10", "0,-1,10,10", "1390,799,10,10", "0,0,1393,10", "0,0,10,801",
                    "9223372036854775807,0,10,10", "1,2,3", "1,2,3,4,5", "1,2,3,x"
                ].allSatisfy { Measure.parts($0, 1392, 800) == nil }, "parts that do not lie in the picture are turned away")
        do {
            let f = Fit(6, 4.2, 3.15, 117)
            f.pics = Gallery.of("disquaire")
            f.disquaire(0.40)
            func sleeves(_ m: Mesh) -> [V4] {
                m.idx[M.prints.rawValue].compactMap { i in
                    let v = m.v[Int(i)]
                    return v.py >= 0.70 && v.py < 0.90 && v.pz < -1 ? V4(v.px, v.pz, v.u, v.v) : nil
                }
            }
            let near = Set(sleeves(f.lod[0]))
            for (i, m) in f.lod.enumerated().dropFirst() {
                // the version seen from the street keeps the front bins, which make room for whoever walks in
                let a = sleeves(m).filter { i == 2 || $0.y < -1.8 }
                check(!a.isEmpty && a.allSatisfy(near.contains), "same record sleeves in the bins")
            }
        }
        do {
            let f = Fit(4.4, 2.6, 3.15, 118)
            f.tabac(0.5)
            func press(_ m: Mesh) -> [V4] {
                m.idx[M.wares.rawValue].compactMap { i in
                    let v = m.v[Int(i)]
                    return v.v > 960.0 / 2048 && v.v < 1216.0 / 2048 ? V4(v.px, v.py, v.u, v.v) : nil
                }
            }
            let a = press(f.lod[0])
            check(!a.isEmpty && press(f.lod[2]) == a, "same papers at the same width in the tabac")
        }
        let parked = Node(), shape = SIMD4<Int>(1, 2, 3, 4)
        for _ in 0...30 { parked.park(parked.rest, shape) }
        check(parked.rest == 30, "thirty unchanged pictures")
        parked.park(parked.rest, SIMD4(1, 2, 3, 5))
        check(parked.rest == 0, "another shadow mesh")
        parked.world.columns.3.x += 0.001
        parked.park(30, parked.form)
        check(parked.rest == 0, "a small push drops the stored shadow")
        let car = Node()
        car.addChildNode(parked)
        parked.rest = 30
        car.unpark()
        check(parked.rest < 30, "a hit wakes the parts before the next physics step")
        check(
            MemoryLayout<SInst>.stride == 64 && MemoryLayout<DInst>.stride == 128 && MemoryLayout<DInst>.offset(of: \.ids) == 112
                && MemoryLayout<GLight>.stride == 64 && MemoryLayout<GMaterial>.stride == 48, "instances, lights and materials")
        do {
            let r = [Parlour(p: .zero, t: V2(1, 0), out: V2(0, 1), half: 2, d: 4, y: 0, seed: 0.5, times: (8, 20))], n = Node()
            func room(_ z: Float, _ d: Float) -> UInt32 {
                (n.glow, n.shop, n.shelter) = Life.room(V2(0, z), r, V3(0, 1, d))
                return n.room
            }
            check(
                room(-1, 8) == 0xff5b7f && room(-1, 14) == 0xffff7f && room(-0.35, 8) >> 16 == 127 && room(1, 8) == 0,
                "the camera changes the lamp, only the doorway changes shelter")
        }
        check(
            Person.stride == 352 && Person.offset(of: \.tex) == 160 && Person.offset(of: \.maps) == 176 && Person.offset(of: \.tune) == 192
                && Person.offset(of: \.more) == 208 && Person.offset(of: \.wear) == 224, "people and their maps")
        check(
            MemoryLayout<HairGeo.Row>.stride == 12 && MemoryLayout<HairGeo.Card>.stride == 8 && MemoryLayout<HairGeo.Draw>.stride == 128
                && MemoryLayout<Mane.Dot>.stride == 16 && MemoryLayout<GStand>.stride == 64 && MemoryLayout<GStand>.offset(of: \.dye) == 48
                && MemoryLayout<GStand>.offset(of: \.light) == 60, "hair and goods")
        let m = Mesh()
        m.wind = 0.5
        m.tint = 1
        m.dirt = 1
        m.lamp = 1
        _ = m.add(.zero, V3(0, 1, 0), .zero, V3(1, 1, 1))
        let p = Geo.pack(m.v[0], M.paint.rawValue)
        check(p.c == 0xffffff && p.aux == (0x80ff7f00 | UInt32(M.paint.rawValue)), "paint, tint, grime, occlusion and lamp")
        var q = p
        q.aux ^= 512
        let a = CarOrder.tidy(([p, p, q], (0..<600).map { UInt32($0 % 3) }, [2], [1]))
        check(a.0.count == 2 && a.2[0] != a.3[0] && a.0[Int(a.2[0])].aux == q.aux, "weld keeps different pane and paint data")
        let body = NearStore.pack(([p, q], [0, 1, 0], [], []), "one")
        var bad = body
        bad[32] ^= 1
        check(
            NearStore.open(body, "one")?.0.last?.aux == q.aux && NearStore.open(body, "two") == nil
                && NearStore.open(body.dropLast(), "one") == nil && NearStore.open(bad, "one") == nil
                && NearStore.open(NearStore.pack(([p], [0, 1, 0], [], []), "one"), "one") == nil,
            "near bodies reject another build, missing or damaged data and bad corner numbers")
        check(
            MemoryLayout<GLight>.offset(of: \.ext) == 48 && GLight.indoors(.zero, .zero, .zero, 2).ext.z < 0
                && GLight.pair(.zero, 6, .zero, .zero, apart: 1, back: false).ext.z > 0, "shop and vehicle lights")
        for k in Kind.allCases where k != .scooter {
            guard let s = CarDriver.seats[k], let w = Perch.of(k)?.rim else {
                check(false, "missing seat \(k)")
                continue
            }
            let r = CarDriver.wheel(CarDriver.place(k))
            check(simd_distance(w.hub, s + r.0) < 0.001 && w.r == r.2 && Perch.of(k, -1)?.rim == nil, "wheel and passenger \(k)")
        }
        let axles: [Kind: (Float, Float, Float)] = [
            .hatch: (HatchCar.wr, HatchCar.wf, HatchCar.wb), .sedan: (SaloonCar.wr, SaloonCar.wf, SaloonCar.wb),
            .taxi: (SaloonCar.wr, SaloonCar.wf, SaloonCar.wb), .police: (SaloonCar.wr, PoliceCar.wheels.0, PoliceCar.wheels.1),
            .sport: (SportCar.wr, SportCar.wf, SportCar.wb), .van: (VanCar.wr, VanCar.wf, VanCar.wb),
            .bus: (BusCar.wr, BusCar.wf, BusCar.wb), .scooter: (Scooter.R, Scooter.zf, Scooter.zr)
        ]
        for k in Kind.allCases {
            let f = Chassis.Frame.all[k]!, at = CarModels.wheelPos(k), (r, a, b) = axles[k]!
            check(
                f.n == at.count && f.spec.wheelR == r && abs(f.spec.base - (a - b)) < 0.0001
                    && f.wheels.indices.allSatisfy { i in
                        let w = f.wheels[i]
                        return at[i] == V3(-w.x, r, w.y) && abs(w.y - (i < f.n / 2 ? a : b)) < 0.0001
                    }, "drawn and driven hubs \(k)")
        }
        for grip in [Float(1), City.wetGrip] {
            var c = Chassis(Chassis.Frame.all[.police]!)
            c.vel = c.fwd * 29
            for _ in 0..<720 {
                if simd_dot(c.vel, c.fwd) <= 0.6 { break }
                c.step(-1, 0, false) { _ in Under(grip: grip) }
            }
            check(
                len(c.vel) <= 0.61 && (grip == 1 ? 40...43 : 52...55).contains(len(c.pos)),
                String(format: "patrol braking at 29 m/s, grip %.2f: %.1f m", grip, len(c.pos)))
        }
        let slabs: [[V2]] = [[[0, 0], [8, 0], [8, 12], [0, 12]], [[8, 0], [16, 0], [16, 12], [8, 12]]]
        let kerbs = Kerbs(slabs.map { .init(p: $0, low: 0, high: City.kerbH) }, setts: [], raised: [])
        check(kerbs.look(V2(8, 1))?.0 == -1 && kerbs.look(V2(8, -1))?.0 == 1, "no kerb between adjoining pavements")
        for k in Kind.allCases {
            check(CarDoor.has(k) == (Perch.of(k) != nil), "cabin \(k)")
            guard let hip = Perch.of(k)?.hip else { continue }
            let d = CarDoor.shape(k), h = d.hinge(k == .bus ? -1 : 1)
            check(
                abs(h.x) > hip.x && h.z > hip.z && d.sill < hip.y && d.line(V2(hip.z + 0.17, hip.y)) < 0
                    && (k == .bus ? d.grip.0 > h.z : d.line(V2(d.grip.0, d.grip.1)) < 0), "door, seat and handle \(k)")
        }
        var cuts = Set<Int>()
        for k in Kind.allCases where CarDoor.has(k) {
            for side in [Float(1), -1] where k != .bus || side < 0 {
                for l in 0...1 { check(cuts.insert(CarDoor.Cache.key(k, side, l)).inserted, "distinct door cut \(k) \(side) \(l)") }
            }
        }
        for (k, line, grip, z) in [
            (Kind.police, SaloonCar.doorF, SaloonCar.handles[0], PoliceCar.squash), (.sport, SportCar.door, SportCar.handles[0], 1)
        ] {
            let d = CarDoor.shape(k), h = d.hinge(1), front = line.p.map(\.x).max()! * z
            check(
                d.line.p == line.p.map { V2($0.x * z, $0.y) } && d.grip == ((grip.0 + 0.004) * z, grip.1) && abs(h.z - front + 0.02) < 0.001
                    && front < axles[k]!.1 - axles[k]!.0, "door in front of the seat, clear of the tyre \(k)")
        }
        let door = CarDoor.shape(.bus), bus = Perch.of(.bus)!, front = BusCar.doors[0]
        check(
            door.line.p == BusCar.doorO[0].p && door.grip == front.button && abs(door.hinge(-1).z - front.b + 0.02) < 0.001
                && front.a > BusCar.wf + BusCar.arch && door.grip.0 < BusCar.ends.0, "bus entrance ahead of the wheel")
        check(
            abs(door.sill - BusCar.doorY.0) < 0.001 && door.sill <= BusCar.floor && BusCar.floor < bus.floor
                && abs(bus.floor - (0.445 + 0.15 / 2)) < 0.001 && bus.hip == BusCar.driver + V3(0, 0.085, 0.075),
            "bus threshold, aisle, cab platform and driver")
        let r = BusCar.rim, up = V3(0, cos(r.1), sin(r.1))
        check(simd_distance(BusCab.turn(.pi / 2).act(V3(1, 0, 0)), up) < 0.001, "bus wheel turns with the hands")
        var drive = Drive()
        for _ in 0..<30 { drive.step(V2(0, 1), top: 3.9, face: nil, ground: true, 1 / 60) }
        let speed = drive.v.y
        drive.step(V2(0, -1), top: 3.9, face: nil, ground: true, 1 / 60)
        check(drive.v.y > 0 && drive.v.y < speed, "brake before reversing")
        for _ in 0..<30 { drive.step(.zero, top: 3.9, face: nil, ground: true, 1 / 60) }
        check(drive.v == .zero && drive.wants == nil, "at rest")
        do {
            let n = V2(0, 1), a = Game.past(norm(V2(1, -1)), 1, n, false), b = Game.past(norm(V2(0.1, -1)), 1, n, false),
                c = Game.past(V2(1, 0), 1, n, false), e = Game.past(norm(V2(0.25, -1)), 1, n, true)
            check(
                a.2 && a.0.x > 0.98 && a.1 > 0.7 && a.1 < 1 && !b.2 && b.0.x < 0.2 && !c.2 && c.1 == 1 && e.2,
                "at a slant one turns along a wall, straight at it one does not")
        }
        for short in [true, false] {
            var a = [UInt32](repeating: .max, count: 3)
            a.withUnsafeMutableBytes { b in
                let p = Geo.Indices(p: b.baseAddress!, short: short)
                p[0] = 7
                p[1] = short ? 65533 : 70000
                check(
                    p[0] == 7 && p[1] == (short ? 65533 : 70000) && b.load(fromByteOffset: short ? 4 : 8, as: UInt32.self) == .max,
                    "corner numbers in \(short ? 2 : 4) bytes")
            }
        }
    }
    /// Two things that a test has to be given so that its slow pictures are the game's own.
    /// The game draws on a thread that goes before all others (`gameThread`); the main thread of a test comes even after the makers of the town.
    /// SpriteKit asks for the main screen at every picture, and with two screens or more macOS asks the window server. The game draws in step with the screen and is answered at once;
    /// a test draws at any moment and often waits a whole picture, so here it is asked only once
    private static func drawLikeTheGame() {
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        guard let main = NSScreen.main, let method = class_getClassMethod(NSScreen.self, #selector(getter: NSScreen.main)) else { return }
        let answer: @convention(block) (AnyObject) -> NSScreen = { _ in main }
        method_setImplementation(method, imp_implementationWithBlock(answer))
    }
    static func run(_ a: [String]) {
        guard a.count >= 2 else { stop("expected --test <folder> <scenario>", unknown: true) }
        drawLikeTheGame()
        let simple = [
            "settings", "layouts", "leaving", "steps", "groups", "lamps", "meters", "arrest", "chase", "looks",
            "heal", "perf", "tour", "fx", "sound", "moods", "heads", "ringroad", "worlds", "export", "precision", "sharp",
            "plan", "corners", "ways", "roads"
        ]
        if simple.contains(a[1]) { requireNames(Array(a.dropFirst(2)), ["--town"]) }
        out = a[0]
        do { try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true) } catch {
            stop("cannot create test folder")
        }
        switch a[1] {
        case "settings": return settingsTest()
        case "lab": return Lab.run(a)
        case "layouts": return layouts()
        case "fit": return Sketch.run(out, a.count > 2 ? a[2] : "stances")
        case "differ":
            guard a.count > 3 else { stop("differ needs two folders") }
            return Measure.differ(a[2], a[3])
        case "scaler": return ScalerTest.run(a.count > 2 ? a[2] : "")
        case "between" where a.count < 3: stop("between needs a view")
        default: break
        }
        // Select before loading a single texture, even for a misspelled name.
        let scenario = select(a)
        let t0 = CACurrentMediaTime()
        if a.count > 1 && a[1] == "holes" { listen() }
        TilePiece.count = a.contains { $0 == "hmend" || $0.hasSuffix(",count") }
        g = Game(silent: true) { _ in }
        g.testing = true
        let m0 = Memory.foot()
        Memory.watch()
        log(String(format: "memory: ready %.0f MB (most %.0f)", m0.now, m0.peak))
        let loadSeconds = CACurrentMediaTime() - t0
        log(String(format: "game ready in %.2f s", loadSeconds))
        if a.count > 2 && a[1] == "walk" && a[2] == "shops" {
            let env = ProcessInfo.processInfo.environment
            if let seconds = env["SHOP_BASE_SECONDS"].flatMap(Double.init) {
                let ms = (loadSeconds - seconds) * 1000
                check(ms <= 50, "startup \(loadSeconds) s, change \(ms) ms")
            }
            if let mb = env["SHOP_BASE_MB"].flatMap(Double.init) {
                check(m0.now - mb <= 10, "ready \(m0.now) MB, change \(m0.now - mb) MB")
            }
        }
        g.models.settle(g.vehicles, g.scene.cam.pos)
        g.city.settle()
        if let s = Scans.shared { guard s.mending.wait(timeout: .now() + 60) == .success else { GPU.stop("picture repair timed out") } }
        log(String(format: "near versions of vehicles in %.2f s", CACurrentMediaTime() - t0))
        Memory.mem("cars settled")
        log("loading: " + (Game.laps + Game.stages).map { String(format: "%@ %.2f", $0.0, $0.1) }.joined(separator: ", "))
        r = g.renderer
        let m = r.mats
        check(
            m.tex.count <= 512 && GPerson.last < 512 && m.table.count <= 256,
            "last indices: texture \(m.tex.count - 1), person \(GPerson.last), material \(m.table.count - 1)")
        g.hud.size = CGSize(width: 1280, height: 800)
        tested(a[1], scenario)
        if Memory.on {
            Memory.mem("picture")
            usleep(2_500_000)
        }
        // Check that the street table still holds every side after the test.
        if City.town == nil {
            let lost = g.city.lostSides()
            if !lost.isEmpty {
                check(
                    false,
                    "the table of streets is as it was built: \(lost.count) sides lost, \(g.city.roads.edgeOf.count) entries: \(lost.prefix(6))"
                )
            }
        }
        let m2 = Memory.foot()
        log(
            String(
                format: "memory: end %.0f MB (most %.0f), of it vehicles %.0f MB for the street and %.0f MB of near versions", m2.0, m2.1,
                Double(g.models.streetSize) / 1e6, Double(g.models.nearSize) / 1e6))
        if ticks > 0 {
            log(String(format: "tick avg %.2f ms, max %.1f ms over %d ticks", tickSum / Double(ticks) * 1000, tickMax * 1000, ticks))
            log("spikes \(spikes.count): " + spikes.prefix(12).joined(separator: ", "))
        }
    }
    private static func select(_ a: [String]) -> () -> Void {
        switch a[1] {
        case "motion": return { motion(a.count > 2 ? a[2] : "") }
        case "paces": return { paces(a.count > 2 ? a[2] : "") }
        case "step": return { step(a.count > 2 ? a[2] : "") }
        case "study": return { Measure.study(a.count > 2 ? a[2] : "") }
        case "pace": return { Pace.study(a.count > 2 ? a[2] : "") }
        case "compare": return { Measure.compare(a.count > 2 ? a[2] : "") }
        case "truth": return { Measure.truth(a.count > 2 ? a[2] : "") }
        case "leaving": return { Measure.leaving() }
        case "steps": return { Measure.steps() }
        case "mem": return { Measure.mem(a.count > 2 ? a[2] : "") }
        case "groups": return { Measure.groups() }
        case "lamps": return { Measure.lamps() }
        case "meters": return { Measure.meters() }
        case "ray": return { Measure.ray(a.count > 2 ? a[2] : "") }
        case "speedfilm": return { Measure.film(a.count > 2 ? a[2] : "") }
        case "cast": return { actors(a.count > 2 ? a[2] : "") }
        case "recover":
            requireNames(Array(a.dropFirst(2)), ["old", "night", "first", "hold", "late", "dead", "blind", "long"])
            return { recover(a.count > 2 ? a[2] : "") }
        case "sweep" where a.count < 3: return { Pace.sweep() }
        case "sun": return { SunCheck.run(a.count > 2 ? a[2] : "") }
        case "frozen": return { SunCheck.frozen(a.count > 2 ? a[2] : "") }
        case "between": return { SunCheck.between(a[2]) }
        case "arrest": return { arrest() }
        case "chase": return { chase() }
        case "looks": return { settingsLooks() }
        case "walk" where a.count > 2 && a[2] == "shops": return { walkShops(false) }
        case "town" where a.count > 2 && a[2] == "shops": return { walkShops(true) }
        case "walk" where a.count > 2: stop("unknown walk scenario \(a[2])", unknown: true)
        case "walk":
            return {
                walk()
                mend()
                heal()
            }
        case "heal": return { heal() }
        case "traffic":
            return {
                if a.count > 2 {
                    for x in a[2].split(separator: "|") {
                        log("### " + x)
                        tested(String(x)) { roadway(String(x)) }
                    }
                } else {
                    traffic()
                }
            }
        case "drive":
            return {
                switch a.count > 2 ? a[2] : "" {
                case "missions": trips(a.count > 3 ? a[3] : "", a.count > 4 ? Int(a[4]) ?? 1 : 1)
                case "bench": bench(a.count > 3 ? a[3] : "")
                case "bike": bikeBlur(a.count > 3 ? a[3] : "")
                case "dents": dents()
                case "contacts": contacts(a.count > 3 ? a[3] : "")
                case "people": people()
                case "rider": rider()
                case "falls": fallPictures()
                case "backing": backing()
                case "":
                    drive()
                    bench("")
                    contacts("some")
                    people()
                    rider()
                    falls()
                default: stop("unknown drive scenario \(a[2])", unknown: true)
                }
            }
        case "board": return { boarding(a.count > 2 ? a[2] : "") }
        case "police": return { if a.count > 2 { boarding(a[2]) } else { police() } }
        case "missions":
            if a.count > 2 && Int(a[2]) == nil { stop("expected a mission number", unknown: true) }
            return { missions() }
        case "perf": return { perf() }
        case "tour": return { tour() }
        case "fx": return { fx() }
        case "sound": return { sound() }
        case "look": return { look(a.count > 2 ? a[2] : "") }
        case "own": return { own(a.count > 2 ? a[2] : "") }
        case "scans": return { scans(a.count > 2 ? a[2] : "") }
        case "moods": return { moods() }
        case "portraits": return { portraits(a.count > 2 ? a[2] : "") }
        case "faces": return { faces(a.count > 2 ? a[2] : "") }
        case "lineup": return { lineup(a.count > 2 ? a[2] : "") }
        case "pair": return { pair(a.count > 2 ? a[2] : "") }
        case "car": return { cars(a.count > 2 ? a[2] : "hatch") }
        case "cars": return { meet(a.count > 2 ? a[2] : "cam+take+bump+near") }
        case "stance": return { stance(a.count > 2 ? a[2] : "") }
        case "bike": return { bikeBlur(a.count > 2 ? a[2] : "") }
        case "bench": return { bench(a.count > 2 ? a[2] : "") }
        case "street": return { street(a.count > 2 ? a[2] : "") }
        case "heads":
            return {
                heads()
                begin()
                greys()
            }
        case "ringroad": return { ringRoad() }
        case "town": return { town(a.count > 2 ? a[2] : "all") }
        case "worlds": return { worlds() }
        case "export": return { export() }
        case "precision": return { precision() }
        case "holes": return { if a.count > 2 { twinHunt(a[2]) } else { holes() } }
        case "sweep": return { sweep(a.count > 2 ? a[2] : "") }
        case "film": return { film(a.count > 2 ? a[2] : "") }
        case "sharp": return { sharpness() }
        case "turn": return { turn(a.count > 2 ? a[2] : "") }
        case "glitch": return { glitch(a.count > 2 ? a[2] : "") }
        case "plan": return { plan() }
        case "corners":
            return {
                begin()
                corners()
            }
        case "pieces": return { pieces(a.count > 2 ? a[2] : "") }
        case "strip": return { strip(a.count > 2 ? a[2] : "") }
        case "people": return { people(a.count > 2 ? a[2] : "") }
        case "ways": return { ways() }
        case "mended": return { mended(a.count > 2 ? a[2] : "") }
        case "roads":
            return {
                begin()
                let R = g.city.roads
                for (i, e) in R.edges.enumerated() {
                    let a = R.nodes[e.a], b = R.nodes[e.b]
                    if min(dist(a.p, Street.at(75, 0)), dist(b.p, Street.at(75, 0))) < 190 {
                        log(
                            String(
                                format:
                                    "edge %d class %d: node %d (s %.0f n %.0f%@, %d ways, back %.1f) to node %d (s %.0f n %.0f%@, %d ways, back %.1f), %.0f m%@",
                                i, e.cls, e.a, Street.s(a.p), Street.n(a.p), a.lights ? " LIGHTS" : "", a.edges.count, g.city.setback[i].0,
                                e.b,
                                Street.s(b.p), Street.n(b.p), b.lights ? " LIGHTS" : "", b.edges.count, g.city.setback[i].1, R.edgeLen(i),
                                e.oneway ? " one way" : ""))
                    }
                }
                var short = 0
                for i in R.edges.indices where R.edgeLen(i) - g.city.setback[i].0 - g.city.setback[i].1 < 14 { short += 1 }
                check(!R.edges.isEmpty, "road network has edges")
                log("short edges \(short) of \(R.edges.count)")
            }
        case "fright": return { fright(a.count > 2 ? a[2] : "") }
        case "moments": return { moments(a.count > 2 ? a[2] : "") }
        case "terrace": return { terrace(a.count > 2 ? a[2] : "") }
        case "streetpics", "roadpics": return { roadway(a.count > 2 ? a[2] : "") }
        case "life": return { life(a.count > 2 ? a[2] : "") }
        case "joined": return { joined(a.count > 2 ? a[2] : "") }
        case "memory": return { memory(a.count > 2 ? a[2] : "") }
        default: stop("unknown scenario \(a[1])", unknown: true)
        }
    }
    static func begin() {
        g.input.hit("return")
        sim(0.1)
        g.missions.cooldown = 9999
    }

    /// heads: closed at the crown, no bit of the mouth at the nape, and no two passers-by with the same face
    static func heads() {
        guard let c = Cast.shared else { return check(false, "heads needs a cast") }
        let f = c.flaws(), holed = f.filter { $0.holes > 0 }, bits = f.filter { $0.scraps > 0 }
        check(holed.isEmpty, "every head is closed at the crown " + holed.map { "\($0.name): \($0.holes)" }.joined(separator: ", "))
        check(bits.isEmpty, "no piece of the mouth behind the ears " + bits.map { "\($0.name): \($0.scraps)" }.joined(separator: ", "))
        faceCheck()
        manes(c)
    }
    static func walk() {
        layouts()
        heads()
        sim(1)
        shot("w0_title")
        begin()
        sim(1.5)
        shot("w1_start")
        let p0 = g.player.pos
        sim(3, [13])
        log("walked \(dist(p0, g.player.pos)) m")
        check(dist(p0, g.player.pos) > 3, "player walks")
        shot("w2_walk")
        g.input.shift = true
        let p1 = g.player.pos
        g.yaw += 1.2
        sim(3, [13])
        log("ran \(dist(p1, g.player.pos)) m")
        g.input.shift = false
        let y0 = g.player.y
        var top: Float = 0
        sim(0.1, [49])
        sim(1.3, each: { top = max(top, g.player.y - y0) })
        check(top > 0.6 && g.player.onGround, "jump height \(top)" + (g.lastHurt.isEmpty ? "" : ", run over: " + g.lastHurt))
        check(!g.city.insideBuilding(g.player.pos), "player outside buildings")
        // save and load
        Game.saveOverride = URL(fileURLWithPath: out + "/save-test/save.json")
        g.testing = false
        let m0 = g.player.money
        g.player.money = 1234
        g.snails = [3, 7]
        g.save()
        g.testing = true
        if let d = try? Data(contentsOf: Game.saveURL), let s = try? JSONDecoder().decode(Game.Save.self, from: d) {
            check(s.money == 1234 && Set(s.snails) == [3, 7], "game saves and reads back")
        } else {
            check(false, "game saves")
        }
        let i0 = g.missions.index, here = g.player.pos
        g.missions.index = 3
        g.testing = false
        g.save()
        g.testing = true
        g.missions.index = i0
        g.player.money = 0
        g.snails = []
        g.load()
        check(
            g.player.money == 1234 && g.missions.index == 3 && g.snails == [3, 7] && dist(g.player.pos, g.walkSpot(here)) < 1,
            "a saved game loads: money \(g.player.money), story \(g.missions.index), snails \(g.snails.sorted()), \(dist(g.player.pos, here)) m away, on the nearest pavement"
        )
        g.missions.index = i0
        g.player.pos = here
        g.player.money = m0
        g.snails = []
        Game.saveOverride = nil
        if Game.trial {
            Game.saveOverride = URL(fileURLWithPath: out + "/save-test/save.json")
            let p0 = g.player.pos, h0 = g.sky.hour
            g.testing = false
            g.player.money = 1234
            g.player.pos = V2(300, 90)
            g.save()
            Game.trialSeen = "older"
            g.load()
            check(
                dist(g.player.pos, Game.trialStart) < 15 && g.player.money == 1234,
                "a new test edition opens on the boulevard and keeps the saved game")
            g.player.pos = V2(300, 90)
            g.save()
            g.load()
            check(dist(g.player.pos, V2(300, 90)) < 40, "the same test edition goes on where it was left")
            g.testing = true
            g.player.pos = p0
            g.sky.hour = h0
            g.player.money = m0
            Game.saveOverride = nil
        }
        // punch the nearest walker
        if let q = g.peds.filter({ $0.role == .civ && $0.spot < 0 && g.city.raycast(g.player.pos, $0.pos) > 0.99 }).min(by: {
            dist($0.pos, g.player.pos) < dist($1.pos, g.player.pos)
        }) {
            let hp = q.hp
            q.state = .stand
            for _ in 0..<8 {
                g.player.pos = q.pos - V2(0, 1.1)
                g.player.heading = 0
                g.input.hit("attack")
                sim(0.45)
            }
            check(q.hp < hp, "punch hurts (\(hp) -> \(q.hp))")
            check(g.heat > 0, "assault raises heat \(g.heat)")
            shot("w3_punch")
        }
        g.heat = 0
        g.player.hasPistol = true
        g.player.ammo = 30
        g.setWeapon(.pistol)
        g.input.mouseR = true
        sim(0.8)
        shot("w4_aim")
        g.input.mouseL = true
        sim(1)
        g.input.mouseL = false
        check(g.player.ammo < 30, "shots fired, ammo \(g.player.ammo)")
        g.input.mouseR = false
        g.heat = 0
        g.mode = .map
        g.missions.waypoint = V2(-995, -118)
        g.missions.route = g.city.roads.route(g.player.pos, V2(-995, -118))
        g.hud.update(Float(0.01))
        shot("w5_map")
        g.mode = .paused
        g.hud.update(Float(0.01))
        shot("w6_pause")
        g.mode = .play
        g.missions.waypoint = nil
        g.missions.routeT = 0
        g.sky.hour = 22
        put(g.walkSpot(V2(-300, -470)), .pi)
        sim(2)
        shot("w7_night")
        greys()
    }
    /// a blow heals by itself after seven quiet seconds, all the way, and nothing to pick up floats in a peaceful street
    static func heal() {
        begin()
        let P = g.player
        // money of somebody knocked down in an earlier test may still lie there
        let before = g.pickups.filter { $0.kind != 2 }.count
        g.heat = 0
        P.hp = 100
        g.hurt(20)
        g.hurt(20)
        g.hurt(20)
        g.hurt(20)
        sim(6)
        check(P.hp == 20, "six seconds after a blow health is still \(P.hp)")
        sim(5)
        check(P.hp > 30 && P.hp < 50, "after eleven seconds it climbs: \(P.hp)")
        sim(15)
        check(P.hp == 100, "after 26 seconds it is full again: \(P.hp)")
        sim(30)
        check(P.hp == 100, "and stays there: \(P.hp)")
        let left = g.pickups.filter { $0.kind != 2 }.count
        check(left <= before, "nothing new lies about to be picked up: \(max(0, left - before))")
    }
    /// long looks at the traffic of the game's own map: who stands for a minute, longer than any red light, what is in front and what the driver waits for
    static func jams(_ secs: Float) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        var ever = Set<Int>(), jam = 0, headOn = 0, longest: Float = 0, sum: Float = 0, n = 0
        for (i, p) in [V2(-800, -505), V2(255, -430), V2(-60, 100), V2(362, -60), V2(-1005, -640), V2(-40, 190), V2(-57, 125)].enumerated()
        {
            put(g.walkSpot(p), Float(i))
            var still: [Int: Float] = [:]
            sim(
                secs,
                each: {
                    if g.time.truncatingRemainder(dividingBy: 0.5) >= 0.0167 { return }
                    for v in g.vehicles where v.driver?.mode == .cruise {
                        ever.insert(v.id)
                        n += 1
                        sum += len(v.vel)
                        if len(v.vel) > 0.4 {
                            still[v.id] = 0
                            continue
                        }
                        if v.away || (v.driver?.cruise?.stopped ?? 0) > 0
                            || v.driver!.path.prefix(3).contains(where: { $0.signal >= 0 && g.lightState($0.node, $0.signal) != 0 })
                        {
                            continue
                        }
                        still[v.id, default: 0] += 0.5
                        longest = max(longest, still[v.id]!)
                        if still[v.id]! == 60 {
                            jam += 1
                            let
                                o = g.vehicles.filter {
                                    $0 !== v && simd_dot($0.pos - v.pos, v.fwd) > 0 && dist($0.pos, v.pos) < 12
                                        && abs(simd_dot($0.pos - v.pos, perp(v.fwd))) < 2.2
                                }.min { dist($0.pos, v.pos) < dist($1.pos, v.pos) }, t = o.map { simd_dot($0.fwd, v.fwd) } ?? 9
                            if t < -0.5 { headOn += 1 }
                            log(
                                String(format: "   stands for a minute at %.0f, %.0f: ", v.pos.x, v.pos.y) + "\(v.kind) before "
                                    + (o.map {
                                        "\($0.kind)" + ($0.slot != nil ? " parked" : "")
                                            + (t < -0.5 ? ", head-on" : t > 0.5 ? ", same way" : ", across")
                                    } ?? "nothing") + "; " + g.traffic.tell(v))
                        }
                    }
                })
        }
        log(
            String(
                format:
                    "jams: %d cars seen in 7 places for %.0f s each, mean speed %.1f m/s, %d stood a minute or more, %d of them head-on, longest %.0f s",
                ever.count, secs, sum / Float(max(1, n)), jam, headOn, longest))
        check(
            headOn == 0 && jam * 200 <= max(ever.count, 1),
            "nobody blocks the streets: \(jam) of \(ever.count) stand for a minute, \(headOn) head-on")
    }
    static func traffic() {
        begin()
        g.player.hp = 1e6
        var w = Traffic.Waits()
        w.add(282, 293, true, 8)
        w.add(293, 1, nil, 8)
        w.add(1, 282, false, 8)
        check(w.first(282, 293, true, 8) && !w.first(1, 282, false, 8), "the car already inside clears the circle first, through a queue")
        check(!w.first(0, 282, true, 8) && !w.first(282, 293, true, 9), "neither a bystander nor an old wait gives priority")
        if let l = ProcessInfo.processInfo.environment["LONG"].flatMap({ Float($0) }) { return jams(l) }
        let leg = Cruise.Leg(edge: 0, from: 0, to: 0, lane: 0, x0: 0, x1: 1), k = Cruise(leg: leg, next: leg, x: 0, v0: 1, seed: 1)
        k.s = 100
        let empty = k.tangent
        k.tan = [.zero, V2(0, 1), V2(1, 0)]
        let end = k.tangent
        k.s = 1.5
        check(empty == nil && end == V2(1, 0) && k.tangent == V2(0, 1), "a shorter route has its own heading")
        weak var gone: Vehicle?
        do {
            let v = g.spawnCar(.hatch, 0, g.player.pos, 0)
            gone = v
            k.lead = v
            k.give = Cruise.Give(at: .zero, who: v, t: 1)
            g.removeCar(v)
        }
        check(gone == nil && k.lead == nil && k.give?.who == nil, "a driver does not keep another car alive")
        var ids = [Int](repeating: 0, count: 256)
        ids.withUnsafeMutableBufferPointer { b in
            let p = UncheckedBox(b)
            DispatchQueue.concurrentPerform(iterations: b.count) { p.v[$0] = Geo.nextID() }
        }
        check(Set(ids).count == ids.count, "parallel meshes get different numbers")
        var cars = 0, sum: Float = 0, off = 0, samples = 0, crashes = 0, stuck: [Int: Float] = [:], worst: Float = 0, down = 0
        for (i, p) in [V2(-800, -505), V2(255, -430), V2(-60, 100), V2(362, -60), V2(-1005, -640)].enumerated() {
            put(g.walkSpot(p), Float(i))
            sim(
                16,
                each: {
                    if g.time.truncatingRemainder(dividingBy: 0.5) < 0.0167 {
                        for v in g.vehicles where v.driver?.mode == .cruise {
                            cars += 1
                            sum += len(v.vel)
                            samples += 1
                            if !g.city.roads.onRoad(v.pos) { off += 1 }
                            if v.health < 97 { crashes += 1 }
                            if len(v.vel) < 0.4 {
                                stuck[v.id, default: 0] += 0.5
                                worst = max(worst, stuck[v.id]!)
                            } else {
                                stuck[v.id] = 0
                            }
                        }
                    }
                })
            down += g.peds.filter { $0.out }.count
            log(
                "place \(i): \(g.vehicles.filter { $0.driver != nil }.count) moving, \(g.vehicles.filter { $0.slot != nil }.count) parked, \(g.peds.count) people"
            )
            if i < 3 { shot("t\(i)_traffic") }
        }
        log(
            String(
                format: "mean speed %.1f m/s, off road %.2f%%, damaged samples %.2f%%, longest standstill %.1f s, people down %d",
                sum / Float(max(1, samples)), Float(off) / Float(samples) * 100, Float(crashes) / Float(samples) * 100, worst, down))
        check(sum / Float(max(1, samples)) > 3, "traffic flows")
        check(Float(off) / Float(max(1, samples)) < 0.03, "traffic stays on the road")
        check(down < 4, "pedestrians survive ordinary traffic")
    }
    static func drive() {
        begin()
        let P = g.player
        for k in Kind.allCases {
            put(g.walkSpot(V2(-700, -455)), 0)
            drop(k, V2(-700, -455))
            guard let v = P.vehicle else {
                check(false, "enter \(k)")
                continue
            }
            g.vehicles.removeAll { o in
                if o !== v {
                    o.node.removeFromParentNode()
                    return true
                }
                return false
            }
            g.popT = 99
            var t100: Float = -1, t: Float = 0, top: Float = 0
            let a = v.pos
            sim(
                8, [13],
                each: {
                    t += 1 / 60
                    g.popT = 99
                    let s = v.speed * 3.6
                    top = max(top, s)
                    if s > 80 && t100 < 0 { t100 = t }
                })
            log(
                "\(v.spec.name): 0-80 in \(String(format: "%.1f", t100)) s, top \(Int(top)) km/h in \(Int(dist(a, v.pos))) m, health \(Int(v.health))"
            )
            if k == .sport { shot("d1_sport") }
            if k == .scooter { shot("d2_scooter") }
            if k == .bus { shot("d3_bus") }
            if P.vehicle != nil { g.exitCar(force: true) }
            v.mission = false
            sim(0.1)
            P.hp = 100
            P.downT = 0
        }
        // cornering and a wall
        drop(.sport, V2(-700, -455))
        if let v = P.vehicle {
            g.popT = 99
            sim(2.5, [13], each: { g.popT = 99 })
            let h0 = v.heading
            sim(1, [13, 2], each: { g.popT = 99 })
            log("turn right 1 s: \(wrapPi(v.heading - h0)) rad")
            check(wrapPi(v.heading - h0) < -0.2, "D turns right")
            sim(1, [2, 49], each: { g.popT = 99 })
            shot("d4_drift")
            sim(6, [13], each: { g.popT = 99 })
            check(!g.city.insideBuilding(v.pos), "car stays out of buildings")
            log("health after free run \(v.health)")
            shot("d5_after")
            v.health = 0
            sim(5)
            check(v.dead, "burning car explodes")
            shot("d6_boom")
        }
        g.mode = .play
        P.gone = false
    }
    /// the level 1 arrest alone, from several places
    static func arrest() {
        begin()
        let P = g.player
        var ok = 0
        let places = [V2(-60, 100), V2(-300, -470), V2(255, -430), V2(-700, -455), V2(362, -60), V2(-860, -150)]
        for p in places {
            put(g.walkSpot(p), 0)
            g.crime(10, P.pos)
            var note = ""
            let t0 = g.time
            sim(
                60,
                until: {
                    if Int((g.time - t0) * 60) % 600 == 0 {
                        let
                            v = g.vehicles.filter { $0.kind == .police }.map {
                                "\(Int(dist($0.pos, P.pos)))m \($0.driver.map { "\($0.mode)" } ?? "parked") \(Int(len($0.vel)))"
                            }, c = g.peds.filter { $0.role == .cop }.map { "\(Int(dist($0.pos, P.pos)))m" }
                        note += " | \(Int(g.time - t0))s lvl \(g.level) cars \(v) officers \(c)"
                    }
                    return P.gone || g.level == 0
                })
            let got = P.gone && g.overKind == 0
            if got { ok += 1 }
            log("\(p) arrested \(got) after \(Int(g.time - t0)) s\(got ? "" : note)")
            g.heat = 0
            sim(6, until: { !P.gone })
        }
        check(ok >= 4, "arrests \(ok) of \(places.count)")
    }
    /// the car chase alone, many times over with fixed seeds
    static func chase() {
        begin()
        let P = g.player
        var all: [Int] = []
        for n in 0..<12 {
            g.rng = RNG(UInt64(n * 77 + 5))
            g.vehicles.filter { $0.kind == .police }.forEach { g.removeCar($0) }
            g.peds.filter { $0.role == .cop }.forEach { $0.out = true }
            g.heat = 0
            g.copTimer = 0
            P.hp = 100
            if P.vehicle != nil {
                g.exitCar(force: true)
                sim(1)
            }
            sim(1)
            put(g.walkSpot(V2(-600, -430)), 1.57)
            drop(.sport, V2(-560, -380))
            g.heat = 60
            guard let v = P.vehicle else {
                check(false, "enter the car for the chase")
                continue
            }
            let bot = Driver(.flee, seed: 5)
            if let e = g.city.roads.nearestEdge(v.pos) { bot.start(g.city, e.0, to: g.city.roads.edges[e.0].b, lane: 0) }
            bot.limit = 23
            var hit = 0, tot = 0, cs: Float = 0, cn: Float = 0, cz: Float = 0, vs: Float = 0
            sim(
                40, until: { P.gone },
                each: {
                    if P.vehicle === v {
                        bot.drive(v, g, 1 / 60)
                        botKeys(v)
                    }
                    var near: Float = 1e9
                    for c in g.vehicles where c.kind == .police && c.siren {
                        near = min(near, dist(c.pos, v.pos))
                        cs += len(c.vel)
                        cn += 1
                        if len(c.vel) < 0.5 { cz += 1 }
                    }
                    vs += len(v.vel)
                    tot += 1
                    if near < 60 { hit += 1 }
                })
            for k in [UInt16(13), 1, 0, 2, 49] { g.input.key(k, false) }
            g.input.lx = 0
            g.input.rt = 0
            g.input.lt = 0
            log(
                String(
                    format: "chase %d: near %d%%, fleeing %.1f m/s for %.0f s, police %.1f m/s, %.1f cars, standing %.0f%%", n,
                    hit * 100 / max(tot, 1), vs / Float(max(tot, 1)), Float(tot) / 60, cs / max(cn, 1), cn / Float(max(tot, 1)),
                    cz / max(cn, 1) * 100))
            all.append(hit * 100 / max(tot, 1))
            sim(6, until: { !P.gone })
        }
        let m = all.reduce(0, +) / max(all.count, 1)
        log("police close: \(all) mean \(m)%")
        log("traffic: " + g.traffic.log.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        check(m > 30, "police keep up on average")
    }
    static func police() {
        check(
            Pursuit.leaveCar(33.8, 0, true) && Pursuit.leaveCar(58, 2, true) && !Pursuit.leaveCar(33.8, 12, true)
                && !Pursuit.leaveCar(33.8, 0, false), "a slow patrol can finish a standing arrest on foot from behind a queue")
        let jam = Pursuit(), van = Pursuit.Block(x0: 22, x1: 31, y0: -2, y1: 2, along: 0, across: 0, why: "parked")
        check(
            !jam.stalled(.zero, 1, visible: false) && !jam.stalled(V2(-5, 0), 4, visible: false) && jam.stalled(.zero, 5, visible: false)
                && !jam.stalled(.zero, 6, visible: true) && !jam.stalled(V2(12, 0), 11, visible: false),
            "rocking back and forth counts as stuck")
        var other = van
        other.y0 -= 4
        other.y1 -= 4
        other.x0 += 30
        other.x1 += 30
        other.along = -16
        check(van.hits(0, 20, 1.6) && !van.hits(-4, 20, 1.6) && other.hits(-4, 20, 1.6), "past a van only when the other lane is clear")
        other.x0 = 17
        other.x1 = 23
        other.along = 0
        other.across = 5
        check(other.hits(0, 20, 1.6) && !other.hits(-4, 20, 1.6), "somebody running across the lane")
        begin()
        let P = g.player
        var frames = 0
        func watch() {
            frames += 1
            if frames % 120 != 0 { return }
            let cars = g.vehicles.filter { $0.kind == .police && $0.siren }.map { c in
                let why = c.driver.map { $0.reverse > 0 ? "reversing" : $0.why } ?? "on foot"
                return String(format: "#%d %.1fm %.1fm/s %@", c.id, dist(c.pos, P.pos), len(c.vel), why)
            }
            log(
                "police \(frames / 60)s level \(g.level) player \(Int(len(P.velocity)))m/s "
                    + (cars.isEmpty ? "none" : cars.joined(separator: " | ")))
        }
        put(g.walkSpot(V2(-60, 100)), 0)
        g.crime(10, P.pos)
        let l1 = g.level
        var seen = 0
        sim(
            25,
            until: {
                seen = max(seen, g.vehicles.filter { $0.kind == .police }.count)
                return P.gone
            }, each: watch)
        check(l1 == 1 && seen > 0, "level 1 brings police (\(seen))")
        check(
            P.gone && g.overKind == 0,
            "standing still at level 1 gets you arrested within 25 s, gone=\(P.gone) kind=\(g.overKind) hp=\(P.hp)")
        shot("p1_busted")
        // released this time in front of the furthest shop, by day: whoever works or shops there is there at once
        let home = g.respawnPolice, spots = g.city.spots.prefix(g.city.staffed)
        g.sky.hour = 8
        if let s = spots.max(by: { dist($0.p, P.pos) < dist($1.p, P.pos) }) { g.respawnPolice = g.walkSpot(s.p) }
        sim(5, until: { !P.gone }, each: watch)
        check(!P.gone && g.level == 0, "respawn after arrest")
        g.respawnPolice = home
        sim(1, each: watch)
        let there = spots.indices.filter { dist(spots[$0].p, P.pos) < 60 && g.inShop($0) },
            gone = there.filter { !g.usedSpots.contains($0) }
        check(
            !there.isEmpty && gone.isEmpty,
            "the shops around are staffed one second later (\(there.count - gone.count) of \(there.count) people, \(Int(spots.map { dist($0.p, P.pos) }.min() ?? 0)) m to the nearest)"
        )
        put(g.walkSpot(V2(255, -430)), 0)
        g.heat = 60
        sim(50, until: { P.gone || (P.hp < 60) }, each: watch)
        log(
            "level \(g.level) hp \(P.hp) cops on foot \(g.peds.filter { $0.role == .cop }.count) cars \(g.vehicles.filter { $0.kind == .police }.count)"
        )
        shot("p2_shootout")
        sim(60, until: { P.gone }, each: watch)
        check(P.gone && g.overKind == 1, "level 3 shoots you down")
        sim(5, until: { !P.gone }, each: watch)
        // chase with a bot at the wheel
        put(g.walkSpot(V2(-600, -430)), 1.57)
        drop(.sport, V2(-560, -380))
        g.heat = 60
        frames = 0
        if let v = P.vehicle {
            let bot = Driver(.flee, seed: 5)
            if let e = g.city.roads.nearestEdge(v.pos) { bot.start(g.city, e.0, to: g.city.roads.edges[e.0].b, lane: 0) }
            bot.limit = 23
            var near: Float = 1e9, minD: [Float] = []
            sim(
                40, until: { P.gone },
                each: {
                    watch()
                    if P.vehicle === v {
                        bot.drive(v, g, 1 / 60)
                        botKeys(v)
                    }
                    near = 1e9
                    for c in g.vehicles where c.kind == .police && c.siren { near = min(near, dist(c.pos, v.pos)) }
                    minD.append(near)
                })
            let f = minD.filter { $0 < 60 }.count
            log("chase: police within 60 m for \(Int(Float(f) / Float(minD.count) * 100))% of the time, health \(v.health) hp \(P.hp)")
            shot("p3_chase")
            check(Float(f) / Float(minD.count) > 0.3, "police keep up")
        }
        for k in [UInt16(13), 1, 0, 2, 49] { g.input.key(k, false) }
        g.input.lx = 0
        g.input.rt = 0
        g.input.lt = 0
        bribed = true
        g.vehicles.filter { $0.kind == .police }.forEach { g.removeCar($0) }
        g.peds.filter { $0.role == .cop }.forEach { $0.out = true }
        g.heat = 30
        g.copTimer = 1e6
        sim(40, until: { g.heat == 0 }, each: watch)
        check(g.heat == 0, "heat cools when unseen")
    }
    static var bribed = false, spikes: [String] = []
    static func botKeys(_ v: Vehicle) {
        let i = g.input
        i.rt = max(0, v.throttle)
        i.lt = max(0, -v.throttle)
        i.lx = Hands.thumb(v.turn)
    }

    static func missions() {
        g.input.hit("return")
        sim(0.2)
        let M = g.missions!, P = g.player
        // every place the story needs must be reachable on foot from the bistro
        var open = Set<Int>(), q = [M.bistro]
        func ky(_ p: V2) -> Int { City.key(p, 2) }
        open.insert(ky(q[0]))
        var qi = 0
        while qi < q.count {
            let p = q[qi]
            qi += 1
            for d in [V2(2, 0), V2(-2, 0), V2(0, 2), V2(0, -2)] {
                let n = p + d
                if n.x < -1440 || n.x > 1010 || n.y < -1140 || n.y > 800 { continue }
                let k = ky(n)
                if open.contains(k) { continue }
                if g.city.raycast(p, n) < 0.999 || g.city.insideBuilding(n) { continue }
                if let z = g.city.resolve(n, 0.34), dist(z.0, n) > 0.9 { continue }
                open.insert(k)
                q.append(n)
            }
        }
        func reach(_ p: V2) -> Bool {
            for dx in -2...2 { for dy in -2...2 { if open.contains(ky(p + V2(Float(dx), Float(dy)) * 1.0)) { return true } } }
            return false
        }
        log("walkable cells \(open.count)")
        for m in M.list { check(reach(m.at), "\(m.title) start reachable") }
        check(reach(g.city.resolve(V2(-222, -266), 1.2)?.0 ?? V2(-222, -266)), "painting reachable")
        check(reach(V2(-958, -88)), "Eiffel esplanade reachable")
        let sn = g.snailPos.filter { reach($0) }.count
        check(sn == 20, "snails reachable \(sn)/20")
        for x in g.garages { check(reach(x), "garage reachable") }
        // vary the traffic between runs
        g.testing = true
        if let w = ProcessInfo.processInfo.environment["WARM"].flatMap({ Float($0) }) { sim(w) }
        let only = blind ? chosen : CommandLine.arguments.last.flatMap { Int($0) }.map { [$0] }
        if let only, !only.allSatisfy(M.list.indices.contains) { stop("unknown mission number", unknown: true) }
        for (n, m) in M.list.enumerated() {
            if let o = only {
                if !o.contains(n) { continue }
                M.clean()
                M.index = n
            }
            P.hp = 100
            g.heat = 0
            M.cooldown = 0
            if P.vehicle != nil { g.exitCar(force: true) }
            g.vehicles.filter { $0.kind == .police }.forEach { g.removeCar($0) }
            put(m.at + V2(6, 0), 0)
            P.pos = m.at
            sim(1.0)
            check(
                M.active && M.index == n,
                "\(m.title) starts"
                    + (M.active && M.index == n
                        ? ""
                        : " mode \(g.mode) heat \(g.heat) cool \(M.cooldown) d \(dist(P.pos, m.at)) v \(len(P.velocity)) car \(P.vehicle != nil) gone \(P.gone) down \(P.downT) index \(M.index) active \(M.active) step \(M.step)")
            )
            if !M.active { continue }
            sim(1.2)
            shot("m\(n + 1)a")
            var lastPlace = "", guardT: Float = 0, lastStep = -1, bot: Driver? = nil, stepT: Float = 0, repath: Float = 0
            sim(
                420, until: { !M.active || guardT > 400 },
                each: {
                    guardT += 1 / 60
                    stepT += 1 / 60
                    if M.step != lastStep {
                        log("   step \(M.step): \(M.objective)  t=\(Int(guardT))")
                        if stepT > 3 && lastStep >= 0 && lastStep < 3 { shot("m\(n + 1)_s\(M.step)") }
                        lastStep = M.step
                        stepT = 0
                        bot = nil
                        repath = 0
                    }
                    if !M.place.isEmpty { lastPlace = M.place }
                    if n == 5 && M.step == 2 && Int(stepT * 60) % 900 == 0, let c = M.cars.first(where: { $0.kind == .sedan }) {
                        log(
                            "      chase t=\(Int(stepT)) baron \(c.pos) v \(len(c.vel)) hp \(c.health) path \(c.driver?.path.count ?? -1) | me \(P.pos) car \(P.vehicle?.spec.name ?? "-") v \(len(P.velocity)) d \(dist(P.pos, c.pos))"
                        )
                    }
                    if n == 5 && M.step == 4 && Int(stepT * 60) % 600 == 0, let v = P.vehicle {
                        log(
                            String(
                                format:
                                    "      home t=%d pos %.0f,%.0f v %.1f heading %.1f throttle %.1f turn %.1f hp %.0f stuck %.1f path %d next %.0f,%.0f left %.0f near %@",
                                Int(stepT), v.pos.x, v.pos.y, v.speed, v.heading, v.throttle, v.turn, v.health, bot?.stuck ?? -1,
                                bot?.path.count ?? 0, bot?.path.first?.p.x ?? 0, bot?.path.first?.p.y ?? 0, dist(v.pos, M.target ?? v.pos),
                                g.vehicles.filter { $0 !== v && dist($0.pos, v.pos) < 9 }.map { "\($0.spec.name)" }.joined(separator: ",")))
                    }
                    if n == 5 && M.step == 4 && P.vehicle == nil && Int(stepT * 60) % 600 == 0 {
                        let t = M.target ?? P.pos
                        var free: [Int] = []
                        for k in 0..<8 {
                            let q = P.pos + headingVec(Float(k) * .pi / 4) * 2
                            if g.city.raycast(P.pos, q) > 0.999 && !g.city.insideBuilding(q) { free.append(k * 45) }
                        }
                        log(
                            String(
                                format: "      foot t=%d pos %.1f,%.1f target %.1f,%.1f left %.1f down %.1f free %@ cars %@", Int(stepT),
                                P.pos.x, P.pos.y, t.x, t.y, dist(P.pos, t), P.downT, "\(free)",
                                g.vehicles.filter { dist($0.pos, P.pos) < 5 }.map { "\($0.spec.name) mission \($0.mission)" }.joined(
                                    separator: ",")))
                    }
                    P.hp = max(P.hp, 60)
                    if P.gone { return }
                    if M.objective.contains("olice") {
                        if let v = P.vehicle, v.burning > 0 || v.health <= 0 {
                            g.exitCar(force: true)
                            P.pos = g.walkSpot(v.pos - v.fwd * 14)
                        } /* nobody stays in a burning car */
                        if stepT > 6 { g.heat = 0 }
                        g.input.rt = 0
                        g.input.lx = 0
                        return
                    }
                    guard let t = M.target else { return }
                    if let v = P.vehicle, n != 1 { v.health = max(v.health, 40) }
                    if n == 0 || (n == 4 && M.step == 0) { g.heat = 0 }
                    if n == 4 && M.step == 0 && stepT > 45 && dist(P.pos, t) > 8 {
                        if P.vehicle != nil { g.exitCar(force: true) }
                        P.pos = t + V2(5, 0)
                    }
                    if let v = P.vehicle {
                        if bot == nil {
                            bot = Driver((n == 5 && M.step == 2) || (n == 3 && M.step == 1) ? .chase : .race, seed: 3)
                            bot!.limit = n == 2 ? 33 : (bot!.mode == .chase ? 30 : 22)
                        }
                        repath -= 1 / 60
                        if bot!.mode == .chase {
                            bot!.goal = t
                        } else if repath <= 0,
                            bot!.path.last.map({
                                dist($0.p, t) > 1 || dist(bot!.path[0].p, v.pos) > 45 || bot!.path.count == 1 && dist(v.pos, t) > 30
                            }) ?? true
                        {
                            repath = 3
                            bot!.follow(g.city.roads.route(v.pos, t) + [t])
                        }
                        if !M.freeze {
                            bot!.drive(v, g, 1 / 60)
                            if dist(v.pos, t) < 25 && n != 2 && n != 3 && !(n == 5 && M.step == 2) {
                                v.throttle = min(v.throttle, len(v.vel) > 6 ? -0.6 : 0.4)
                            }
                            botKeys(v)
                        }
                        if (n == 3 || (n == 5 && M.step == 2)), dist(v.pos, t) < 20,
                            let c = M.cars.first(where: { dist($0.pos, t) < 1 && !$0.dead }),
                            g.time.truncatingRemainder(dividingBy: 0.5) < 0.017
                        {
                            c.health -= 6
                        }
                        if dist(v.pos, t) < 34 && len(v.vel) < 7
                            && ((n == 5 && M.step != 2 && (M.step != 4 || dist(v.pos, t) < 13)) || n == 4)
                        {
                            g.exitCar(force: true)
                        }
                    } else if P.going != nil {
                        return
                    } else if n == 5 && M.step == 2, let sc = M.cars.first(where: { $0.kind == .sport && !$0.dead }) {
                        g.input.rt = 0
                        g.input.lx = 0
                        if P.downT <= 0 {
                            P.pos = sc.pos - perp(sc.fwd) * 1.8
                            if g.time.truncatingRemainder(dividingBy: 0.5) < 0.017 { g.input.hit("use") }
                        }
                    } else if n == 0, let sc = M.cars.first, !sc.dead {
                        g.input.rt = 0
                        g.input.lx = 0
                        if P.downT <= 0 {
                            P.pos = sc.pos + V2(1.2, 0)
                            if g.time.truncatingRemainder(dividingBy: 0.5) < 0.017 { g.input.hit("use") }
                        }
                    } else {
                        g.input.rt = 0
                        g.input.lx = 0
                        let foes = M.actors.filter { $0.hp > 0 }
                        if let f = foes.min(by: { dist($0.pos, P.pos) < dist($1.pos, P.pos) }), dist(f.pos, P.pos) < 40, n != 4 {
                            P.pos = f.pos - headingVec(P.heading) * 1.2
                            P.heading = headingOf(f.pos - P.pos)
                            g.setWeaponQuiet(.fists)
                            g.input.hit("attack")
                        } else if dist(P.pos, t) > 60 && n != 0 && stepT > 1, !(M.cars.contains { dist($0.pos, t) < 2 }) {
                            drop(.sport, P.pos)
                        } else if M.cars.contains(where: { dist($0.pos, t) < 2 && $0.driver == nil }) {
                            if stepT > 1 {
                                P.pos = t + V2(1.7, 0)
                                g.input.hit("use")
                            }
                        } else if stepT > 1 {
                            let d = t - P.pos, weave: Float = n == 5 && M.step == 4 ? sin(g.time * 0.6) * 1.4 : 0  // step round parked cars
                            P.pos += headingVec(headingOf(d) + weave) * min(len(d), 0.12)
                            if n == 3 && dist(P.pos, t) > 40 && P.vehicle == nil { drop(.sport, P.pos) }
                        }
                    }
                })
            check(
                !M.active && M.index == n + 1,
                "\(m.title) completed in \(Int(guardT)) s \(M.index == n + 1 ? "" : "[" + M.lastFail + "] gone \(P.gone) kind \(g.overKind) hurt \(g.lastHurt) step \(lastStep) place \(lastPlace)")"
            )
            sim(6, until: { !P.gone })
            g.input.rt = 0
            g.input.lt = 0
            g.input.lx = 0
            sim(1.2)
            shot("m\(n + 1)z")
            if M.index == n {
                if M.active { M.clean() }
                M.index = n + 1
            }
        }
        if P.vehicle != nil { g.exitCar(force: true) }
        g.heat = 0
        let keep = M.index
        M.index = 0
        M.cooldown = 0
        put(M.list[0].at, 0)
        sim(0.5)
        M.fail("test")
        check(!M.active && M.cars.isEmpty, "a failed mission cleans up")
        sim(4.5)
        check(M.active, "and can be started again")
        M.clean()
        M.index = keep
        M.lines = []
        M.quickJob()
        check(M.active && M.side, "courier job starts")
        let c0 = P.money
        P.pos = M.target ?? P.pos
        sim(0.5)
        check(P.money > c0, "courier job pays")
    }
    static func tour() {
        begin()
        g.missions.lines = []
        for (i, s) in [
            (V2(-860, -150), V2(-995, -118), Float(18.4)), (V2(-245, -225), V2(-245, -320), 11), (V2(-900, -555), V2(-1005, -578), 20.2),
            (V2(-125, -890), V2(-125, -960), 8.4), (V2(-60, 20), V2(-26, -21), 15), (V2(330, -60), V2(362, -8), 21.5)
        ].enumerated() {
            g.sky.hour = s.2
            put(g.walkSpot(s.0), headingOf(s.1 - g.walkSpot(s.0)))
            g.pitch = -0.06
            sim(2.5)
            g.hud.bannerDur = 0
            shot("v\(i)")
        }
    }
    /// cannot listen, so measure: every sound must be finite, audible and not clipped, and the engine must run
    /// effects need real frame pacing, so every tick is rendered
    static func live(_ secs: Float, _ f: () -> Void = {}) {
        var t: Float = 0
        r.resize(big, big * 5 / 8, sharp)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: big, height: big * 5 / 8, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let x = r.dev.makeTexture(descriptor: d)!
        while t < secs {
            autoreleasepool {
                f()
                g.tick(1 / 60)
                clock += 1.0 / 60
                t += 1 / 60
                r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x)
            }
        }
    }
    static func fx() {
        begin()
        g.missions.lines = []
        let P = g.player
        put(g.walkSpot(V2(-300, -470)), .pi)
        P.hasPistol = true
        P.ammo = 40
        g.setWeapon(.pistol)
        g.input.mouseR = true
        live(0.6)
        g.input.mouseL = true
        live(0.32)
        shot("f0_shot", 1)
        g.input.mouseL = false
        g.input.mouseR = false
        g.heat = 0
        g.setWeapon(.fists)
        drop(.sport, V2(-700, -455))
        if let v = P.vehicle {
            live(1.4, { g.input.rt = 1 })
            live(
                0.8,
                {
                    g.input.rt = 0.6
                    g.input.lx = 1
                    g.input.padA = true
                })
            shot("f1_drift", 1)
            g.input.rt = 0
            g.input.lx = 0
            g.input.padA = false
            v.health = 20
            live(1)
            v.health = 0
            live(1.2)
            shot("f2_fire", 1)
            g.exitCar(force: true)
            P.pos = v.pos - v.fwd * 11
            P.heading = v.heading
            g.yaw = v.heading
            g.sinceMouse = 0
            P.hp = 1e5
            g.explode(v)
            live(0.22)
            shot("f3_boom", 1)
        }
        P.hp = 100
        g.heat = 0
        g.mode = .map
        g.missions.waypoint = V2(-995, -118)
        g.missions.route = g.city.roads.route(P.pos, V2(-995, -118))
        shot("w5_map")
        g.mode = .paused
        shot("w6_pause")
        g.mode = .play
        g.missions.waypoint = nil
        g.missions.clean()
        g.missions.cooldown = 99
        put(g.walkSpot(V2(420, 60)), headingOf(g.garages[0] - g.walkSpot(V2(420, 60))))
        live(0.6)
        shot("f4_marker")
        g.addPickup(2, P.pos + headingVec(P.heading) * 2.2 + V2(0.9, 0), id: 1)
        g.addPickup(0, P.pos + headingVec(P.heading) * 2.2 - V2(0.9, 0), id: 1)
        g.setWeapon(.pistol)
        live(0.3)
        shot("f5_pickups")
    }
    static func perf() {
        begin()
        for (vn, W, H, sc) in [("2784x1604 at \(sharp)", 2784, 1604, sharp)] {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            let tx = r.dev.makeTexture(descriptor: d)!
            r.resize(W, H, sc)
            for (n, p, h, hr, w) in [
                ("champs day", V2(-800, -505), Float(-1.9), Float(12), Float(0)), ("bastille night rain", V2(330, -60), 0.6, 22, 1),
                ("latin quarter", V2(-40, 190), 2, 16, 0), ("street day", V2(-57, 125), 1.4, 11, 0),
                ("street night rain", V2(-57, 125), 1.4, 22.5, 1), ("near day", stand, 0, 11, 0), ("near night rain", stand, 0, 22.5, 1),
                ("street dusk", V2(-57, 125), 1.4, 20.4, 0)
            ] where ProcessInfo.processInfo.environment["PLACE"].map({ n.hasPrefix($0) }) ?? true {
                g.fixedRain = w
                g.sky.hour = hr
                put(g.walkSpot(p), h)
                sim(0.5)
                let more = n.hasPrefix("near") ? company() : {}
                g.models.settle(g.vehicles, g.scene.cam.pos)
                var gpu: [Double] = [], cpu: [Double] = [], tick: [Double] = []
                for f in 0..<150 {
                    autoreleasepool {
                        let a = CACurrentMediaTime()
                        g.yaw += 0.01
                        g.tick(1 / 60)
                        more()
                        let b = CACurrentMediaTime()
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        let c = CACurrentMediaTime()
                        usleep(500)
                        if f > 30 {
                            tick.append((b - a) * 1000)
                            cpu.append((c - b) * 1000 - r.gpuMS)
                            gpu.append(r.gpuMS)
                        }
                    }
                }
                do {
                    r.prof = true
                    r.passMS = [:]
                    for _ in 0..<40 {
                        autoreleasepool {
                            g.tick(1 / 60)
                            more()
                            r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        }
                    }
                    r.prof = false
                    for (k, v) in r.tris.sorted(by: { $0.key < $1.key }) { log("   " + k + " " + v) }
                    log(
                        "   "
                            + r.passMS.map { ($0.key, $0.value.sorted()[$0.value.count / 2]) }.sorted { $0.1 > $1.1 }.map {
                                "\($0.0) \(String(format: "%.2f", $0.1))"
                            }.joined(separator: ", "))
                }
                let t0 = CACurrentMediaTime()
                for k in 0..<120 {
                    autoreleasepool {
                        g.tick(1 / 60)
                        more()
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: k == 119)
                    }
                }
                log(String(format: "   flat out: %.1f frames a second", 120 / (CACurrentMediaTime() - t0)))
                cpu.sort()
                gpu.sort()
                tick.sort()
                log(
                    vn + " "
                        + String(
                            format: "%@: game %.1f, prepare %.1f p95 %.1f ms, gpu quarter %.1f median %.1f p95 %.1f ms", n, tick[60],
                            cpu[60], cpu[113], gpu[30], gpu[60], gpu[113]) + " " + r.stats)
                if n.hasPrefix("street") { Pace.perf(vn + " " + n, tx) }
                if n.hasPrefix("near") { r.save(g.scene, time: g.time, hud: nil, to: out + "/\(n).jpg", frames: 1) }
            }
        }
    }
    /// one still from a given place: "name,x,z,look x,look z,hour,rain,height,pitch[,car]"
    /// shows every packed object and person, in place and moving
    /// a line-up of packed objects and people; `what` is groups of names, "a,b;c", each group its own pictures
    static func scans(_ what: String) {
        let sets = what.isEmpty ? [""] : what.split(separator: ";").map(String.init)
        begin()
        g.missions.lines = []
        noHud = true
        g.sky.hour = 16.5
        g.fixedRain = 0
        g.sky.stale = true
        guard let k = Scans.shared else { return check(false, "a scan pack is loaded") }
        log(
            "pack: \(k.h.textures.count) textures, \(k.h.materials.count) materials, \(k.h.models.count) models, \(k.h.clips.count) movements"
        )
        let c = g.walkSpot(V2(-95, 135))
        put(c, 2)
        sim(0.5)
        let d = V2(1, 0)
        g.renderer.traceable(k.traced)
        for (si, set) in sets.enumerated() {
            var people: [Node] = [], added: [Node] = [], x: Float = 0, tall: Float = 1
            let want = set.split(separator: ",").map(String.init)
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
            requireNames(want, k.h.models.map(\.name))
            guard !k.h.models.isEmpty else { return check(false, "no models in the scan pack") }
            for m in want.isEmpty ? k.h.models : want.compactMap({ n in k.h.models.first { $0.name == n } }) {
                tall = max(tall, m.hi[1])
                let w = max(m.hi[0] - m.lo[0], 0.8), q = c + d * (x + w / 2)
                x += w + 0.7
                let y = City.ground(q) + g.curbHeight(q)
                if m.bones.isEmpty {
                    guard let o = k.model(m.name) else {
                        check(false, "model \(m.name)")
                        continue
                    }
                    let n = Node(geometry: o.lods[0])
                    n.lods = zip(o.dist, o.lods.dropFirst()).map { ($0, $1) }
                    n.simdPosition = v3(q, y)
                    n.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0))
                    g.scene.rootNode.addChildNode(n)
                    added.append(n)
                    check(o.lods.allSatisfy { !$0.opaque.isEmpty || !$0.cut.isEmpty }, "\(m.name): \(o.lods.count) distance versions")
                } else {
                    guard let n = k.figure(m.name) else {
                        check(false, "person \(m.name)")
                        continue
                    }
                    n.simdPosition = v3(q, y)
                    n.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0))
                    g.scene.rootNode.addChildNode(n)
                    added.append(n)
                    people.append(n)
                    if let cl = k.clip(m.name.hasPrefix("f") ? "f_walk_neutral" : "m_walk_neutral")
                        ?? k.h.clips.first.flatMap({ k.clip($0.name) })
                    {
                        n.rig!.play(cl)
                    }
                    check(
                        n.rig!.palette.allSatisfy { abs($0.columns.3.w - 1) < 0.01 && simd_length($0.columns.3) < 20 },
                        "\(m.name): \(m.bones.count) bones, \(n.rtParts.count) traced pieces")
                }
            }
            let mid = c + d * (x / 2), wide = max(x * 0.5, tall * 0.8) + 0.6
            for i in 0..<2 {
                for n in people { n.rig!.advance(0.3) }
                let e = mid - V2(0.4 + Float(i) * wide * 0.7, wide * (i == 0 ? 0.95 : 0.6))
                g.scene.cam.pos = v3(e, City.ground(e) + max(tall * 0.6, 1.1) + Float(i) * 0.4)
                g.scene.cam.look = v3(mid, City.ground(mid) + tall * 0.48)
                g.scene.cam.fieldOfView = 58
                g.camPos = g.scene.cam.pos
                g.atmosphere(0)
                g.scene.cut = true
                shot("scan\(si)\(i)", 30)
            }
            for n in added { n.removeFromParentNode() }
        }
    }
    /// pictures of what people do: sitting, chatting, and every pose of the game's own
    static func actors(_ which: String) {
        begin()
        g.missions.lines = []
        noHud = true
        g.sky.hour = 15
        g.fixedRain = 0
        g.sky.stale = true
        let home = Missions.bistro, on = Set(which.split(separator: ",").map(String.init))
        func want(_ n: String) -> Bool { on.isEmpty || on.contains(n) }
        requireNames(Array(on), ["sit", "talk", "phone", "idle", "aim", "punch", "hands", "down", "run", "cop", "ride"])
        func snap(_ n: String, _ at: V2, _ h: Float, _ side: Float, _ d: Float, _ up: Float = 1.35, _ aim: Float = 1.0, _ fov: Float = 42) {
            let q = at + headingVec(h + side) * d, y = City.ground(at) + 0.16
            g.scene.cam.pos = v3(q, y + up)
            g.scene.cam.look = v3(at, y + aim)
            g.scene.cam.fieldOfView = fov
            g.camPos = g.scene.cam.pos
            g.atmosphere(0)
            g.scene.cut = true
            shot("p_" + n, 40)
        }
        for sc in ["sit", "talk", "phone"] where want(sc) {
            guard let s = g.city.spots.dropFirst(g.city.staffed).filter({ $0.scene == sc }).min(by: { dist($0.p, home) < dist($1.p, home) })
            else {
                check(false, "a place for \(sc)")
                continue
            }
            g.fresh = true
            put(s.p + headingVec(s.h + 1.9) * 7, s.h)
            g.fresh = false
            if !g.peds.contains(where: { $0.spot >= 0 && dist($0.pos, s.p) < 0.1 }), let i = g.city.spots.firstIndex(where: { $0.p == s.p })
            {
                g.usedSpots.insert(i)
                let q = g.spawnPed(.civ, s.p, s.h)
                q.settle(i, s, phone: Node(geometry: g.pickGeo[5]))
            }
            sim(1.5)
            for z in g.peds where z.spot < 0 && dist(z.pos, s.p) < 7 { g.removePed(z) }
            g.peds.removeAll { $0.removed }
            let q = g.peds.first { $0.spot >= 0 && dist($0.pos, s.p) < 0.1 }
            check(q != nil, "someone is there to \(sc)")
            snap(sc, s.p, s.h, sc == "sit" ? 1.1 : 0.9, 3.4)
            if sc == "sit", let q = q {
                g.panic(q.pos + V2(1, 1), 20)
                sim(q.state == .hands ? 8 : 2.5)  // one in nine puts their hands up first and runs later
                check(q.spot < 0 && dist(q.pos, s.p) > 4, "a frightened guest leaves the table (\(dist(q.pos, s.p)) m)")
            }
        }
        let P = g.player, f = g.walkSpot(home + V2(30, 0))
        put(f, 0.6)
        g.vehicles.removeAll { v in
            if dist(v.pos, f) < 9 {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        for (n, t, pose, sp) in [
            ("idle", Float(2), Pose.idle(1), Float(0)), ("aim", 1.5, .sight(.idle(1), 0.05), 0),
            ("punch", 0.25, .blow(.idle(1), 0.5, left: false), 0), ("hands", 1.5, .hands, 0), ("down", 1.5, .down, 0),
            ("run", 1.2, .move(1, 1), 6)
        ] where want(n) {
            for z in g.peds where dist(z.pos, P.pos) < 9 { g.removePed(z) }
            g.peds.removeAll { $0.removed }
            P.fig.pose = Pose()
            if n == "aim" {
                P.hasPistol = true
                g.setWeapon(.pistol)
            } else {
                g.setWeapon(.fists)
            }
            var k: Float = 0
            while k < t {
                P.fig.speed = sp
                P.fig.apply(pose, 1 / 60, rate: 15)
                k += 1 / 60
            }
            g.placePlayer()
            snap(n, P.pos, P.heading, n == "aim" ? 1.1 : 0.6, 3.6, 1.35, n == "down" ? 0.3 : 0.95)
        }
        if want("cop") {
            let c = g.spawnPed(.cop, P.pos + V2(2.4, 0), 0)
            g.arm(c)
            c.state = .stand
            for _ in 0..<60 { c.fig.apply(.sight(.idle(1), 0), 1 / 60) }
            c.fig.node.simdPosition = v3(c.pos, City.ground(c.pos) + 0.16)
            snap("cop", c.pos, 0, 0.8, 3.2)
            g.removePed(c)
            g.peds.removeAll { $0.removed }
        }
        if want("ride") {
            guard drop(.scooter, home + V2(20, 20)) else { return check(false, "mount the scooter") }
            sim(0.4)
            if let v = P.vehicle { snap("ride", v.pos, v.heading, 0.9, 3.4, 1.3, 0.8) }
        }
    }
    /// close-ups of street objects and the hatchback on a real pavement, always from the same places
    static func own(_ what: String) {
        if what.contains(":") { return cars(what) }
        let day = ProcessInfo.processInfo.environment["HOUR"].flatMap { Float($0) } ?? 16.5
        let on = Set(what.split(separator: ",").map(String.init))
        requireNames(Array(on), ["bench", "lamp", "car"])
        func want(_ n: String) -> Bool { on.isEmpty || on.contains(n) }
        begin()
        g.missions.lines = []
        noHud = true
        g.sky.hour = day
        g.fixedRain = 0
        g.sky.stale = true
        let c = g.walkSpot(
            ProcessInfo.processInfo.environment["STAGE"].map {
                let q = $0.split(separator: ",").map { Float($0) ?? 0 }
                return V2(q[0], q[1])
            } ?? V2(-72, 118))
        put(c, 2)
        sim(0.5)
        for q in g.peds { g.removePed(q) }
        g.peds.removeAll()
        g.player.fig.node.isHidden = true
        log("stage \(c)")
        func stage(_ m: Model, _ p: V2, _ yaw: Float) -> Node {
            let n = Node(geometry: m.lods[0])
            n.lods = zip(m.dist, m.lods.dropFirst()).map { ($0, $1) }
            n.simdPosition = v3(p, City.ground(p) + g.curbHeight(p))
            n.simdOrientation = simd_quatf(angle: yaw, axis: V3(0, 1, 0))
            g.scene.rootNode.addChildNode(n)
            return n
        }
        func snap(_ n: String, _ at: V2, _ off: V3, _ aim: Float, _ fov: Float) {
            let y = City.ground(at) + g.curbHeight(at)
            g.scene.cam.pos = V3(at.x + off.x, y + off.y, at.y + off.z)
            g.scene.cam.look = V3(at.x, y + aim, at.y)
            g.scene.cam.fieldOfView = fov
            g.camPos = g.scene.cam.pos
            g.atmosphere(0)
            g.scene.cut = true
            shot(n, 40)
        }
        if want("bench") {
            let m = Kit.bench()
            log("bench: \(m.lods.map { $0.tris })")
            let n = stage(m, c, .pi / 2)
            snap("bench", c, V3(1.9, 1.25, 2.2), 0.45, 44)
            snap("bench_close", c + V2(0.9, 0), V3(0.75, 0.95, 0.95), 0.42, 40)
            n.removeFromParentNode()
        }
        if want("lamp") {
            let m = Kit.lampPost(true)
            log("lamp: \(m.lods.map { $0.tris })")
            let n = stage(m, c, 0)
            snap("lamp", c, V3(3.2, 1.7, 4.6), 3.0, 62)
            snap("lamp_base", c, V3(0.9, 1.15, 1.25), 0.62, 46)
            snap("lamp_top", c, V3(1.3, 4.9, 1.7), 5.5, 46)
            g.sky.hour = 22
            g.sky.stale = true
            snap("lamp_night", c, V3(1.3, 4.9, 1.7), 5.5, 46)
            g.sky.hour = day
            g.sky.stale = true
            n.removeFromParentNode()
        }
        if want("car") {
            let q = g.roadSpot(V2(-95, 118))
            guard drop(.hatch, q.0, Int(ProcessInfo.processInfo.environment["PAINT"] ?? "") ?? 4) else {
                return check(false, "enter the hatchback")
            }
            sim(1.2)
            if let v = g.vehicles.last(where: { $0.kind == .hatch && $0.mission }) {
                for z in g.vehicles where z !== v && dist(z.pos, v.pos) < 9 { z.node.isHidden = true }
                g.player.fig.node.isHidden = true
                g.models.settle([v], v3(v.pos, v.y))
                log(
                    "hatch: \(v.shell.lods.map { $0.1.tris }), near \(v.shell.geometry!.tris), wheels \(g.models.wheels[Kind.hatch.rawValue * 8]!.lods.map { $0.tris })"
                )
                let f = v.fwd, r = perp(v.fwd)
                func car(_ n: String, _ a: Float, _ b: Float, _ up: Float, _ aim: Float, _ fov: Float, _ at: Float = 0) {
                    let e = v.pos + f * a + r * b, t = v.pos + f * at
                    g.scene.cam.pos = v3(e, v.y + up)
                    g.scene.cam.look = v3(t, v.y + aim)
                    g.scene.cam.fieldOfView = fov
                    g.camPos = g.scene.cam.pos
                    g.atmosphere(0)
                    g.scene.cut = true
                    shot(n, 40)
                }
                car("car_front", 4.0, 2.9, 1.45, 0.62, 44)
                car("car_rear", -4.0, 2.9, 1.5, 0.66, 44)
                car("car_side", 0, 5.6, 1.15, 0.66, 44)
                car("car_nose", 3.0, 0.9, 0.95, 0.60, 42, 1.4)
            }
        }
    }
    static func look(_ a: String) {
        begin()
        g.missions.lines = []
        noHud = ProcessInfo.processInfo.environment["HUD"] == nil
        for q in a.split(separator: ";") {
            let f = q.split(separator: ",").map(String.init), v = f.dropFirst().map { Float($0) ?? 0 }
            guard v.count >= 8 else { stop("look needs a name and eight numbers") }
            if f[0].contains("@"), let key = f[0].split(separator: "@").last {
                requireNames([String(key)], Array(Shops.places.keys))
            }
            g.sky.hour = v[4]
            g.fixedRain = v[5]
            g.sky.stale = true
            // name@shop: along its front and out from the glass
            var p = V2(v[0], v[1]), t = V2(v[2], v[3]), stay: V2?
            if let k = f[0].split(separator: "@").last.map(String.init), let s = Shops.places[k] {
                p = s.p + s.ex * v[0] + s.out * v[1]
                t = s.p + s.ex * v[2] + s.out * v[3]
                stay = s.p + s.ex * v[0] + s.out * (max(v[1], 0) + 5)
                log("\(f[0]),\(p.x),\(p.y),\(t.x),\(t.y)")
            }
            if v.count > 8, v[8] == -2 {
                let q = g.roadSpot(p)
                let f = headingVec(q.1) * (v[2] < 0 ? -1 : 1)
                p = q.0 - perp(headingVec(q.1)) * v[3]
                t = p + f * 20
            }
            let free = v[6] > 0
            if free && v[6] < 4 && g.city.insideBuilding(p) {
                p = g.walkSpot(p)
                log("view \(f[0]) was inside a building, moved to \(p)")
            }
            g.missions.clean()
            g.missions.cooldown = 99
            put(free ? stay ?? t : g.walkSpot(p), headingOf(free ? p - t : t - p))
            let kind = v.count > 8 ? Int(v[8].rounded(.down)) : -1
            if kind >= 0 {
                guard let k = Kind(rawValue: kind), drop(k, t, v.count > 9 ? Int(v[9]) : 3) else { stop("no car for view \(f[0])") }
            }
            sim(1.6)
            if free {
                g.scene.cam.pos = v3(p, City.ground(p) + v[6])
                g.scene.cam.look = v3(t, City.ground(p) + v[6] + v[7])
                g.scene.cam.fieldOfView = v.count > 10 ? v[10] : 50
                if kind >= 0, let c = g.vehicles.last(where: { $0.kind.rawValue == kind && $0.mission }) {
                    let q = c.pos + c.fwd * v[0] + perp(c.fwd) * v[1]
                    g.scene.cam.pos = v3(q, c.y + v[6])
                    g.scene.cam.look = v3(c.pos, c.y + v[6] + v[7])
                }
                g.camPos = g.scene.cam.pos
                g.atmosphere(0)
            }
            g.scene.cut = true
            shot(f[0], 40)
            // the same view while the camera walks on: every fourth picture of a run
            if let n = ProcessInfo.processInfo.environment["MOVE"].flatMap({ Int($0) }) {
                let d = simd_normalize(g.scene.cam.look - g.scene.cam.pos)
                var c = g.scene.cam.pos
                for k in 0..<n {
                    for _ in 0..<4 {
                        g.tick(1 / 60)
                        c += d * 0.03
                        g.camPos = c
                        g.scene.cam.pos = c
                        g.scene.cam.look = c + d * 10 + V3(-d.z, 0, d.x) * (0.03 * Float(k))
                        g.atmosphere(1 / 60)
                        r.save(g.scene, time: g.time, hud: nil, to: out + "/\(f[0])_\(k).jpg", frames: 1)
                    }
                }
            }
        }
    }
}
extension Game { func setWeaponQuiet(_ w: Weapon) { if player.weapon != w { setWeapon(w) } } }

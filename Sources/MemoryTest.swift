import Foundation
import Metal
import QuartzCore
import simd

/// What play makes and has to give back again. Every step here runs in a pool of its own, as every picture of the game does: without one the test itself would hold on to all work that was done on the side. `memory`: doors of several kinds of vehicle are opened, on the left and on the right by turns, their finest bodies thrown away and made again, over and over. `memory play:600`: so many seconds of ordinary play as fast as they can be worked out, walking, taking cars, driving, dying, in one quarter after the other
extension SelfTest {
    private final class Trace {
        weak var o: AnyObject?
        let of: String
        init(_ x: AnyObject, _ n: String) {
            o = x
            of = n
        }
    }
    /// everything of these kinds that was ever seen, without holding on to it
    private static var traces: [ObjectIdentifier: Trace] = [:], met: [String: Int] = [:]
    private static func trace(_ x: AnyObject?, _ n: String) {
        guard let x else { return }
        let i = ObjectIdentifier(x)
        if let t = traces[i], t.o === x { return }
        traces[i] = Trace(x, n)
        met[n, default: 0] += 1
    }
    private static func alive(_ n: String) -> Int { traces.values.reduce(0) { $0 + ($1.of == n && $1.o != nil ? 1 : 0) } }
    /// near versions and door cuts come and go by themselves, up to a limit of their own; `rest`: everything else on the chip
    private struct Held {
        var rest: Double { chip - near - cut }
        var chip = 0.0, foot = 0.0, geos = 0, rows = 0, store = 0.0, near = 0.0, cuts = 0, cut = 0.0, straps = 0, vehicles = 0, figures = 0
    }
    private static func held() -> Held {
        let k = r.known, s = GPU.space
        var bufs: [ObjectIdentifier: Int] = [:]
        for t in traces.values where t.of == "cut" {
            if let d = t.o as? CarDoor {
                for x in [d.rest, d.door] { for b in [x.vb, x.ib] { bufs[ObjectIdentifier(b)] = b.allocatedSize } }
            }
        }
        return Held(
            chip: Double(GPU.dev.currentAllocatedSize) / 1e6, foot: Memory.foot().now, geos: k.geos, rows: k.rows, store: Double(s.0) / 1e6,
            near: Double(g.models.nearSize) / 1e6, cuts: alive("cut"), cut: Double(bufs.values.reduce(0, +)) / 1e6, straps: g.riders.straps,
            vehicles: alive("vehicle"), figures: alive("figure"))
    }
    private static func tell(_ n: String, _ h: Held) {
        log(
            String(
                format:
                    "MEMORY %@: chip %.1f MB, game %.0f MB, %d geometries known, lists of %d, store %.2f MB, near versions %.1f MB, door cuts alive %d of %d with %.1f MB, %d belts, vehicles %d of %d (%d in town), figures %d of %d",
                n, h.chip, h.foot, h.geos, h.rows, h.store, h.near, h.cuts, met["cut"] ?? 0, h.cut, h.straps, h.vehicles,
                met["vehicle"] ?? 0, g.vehicles.count, h.figures, met["figure"] ?? 0))
    }
    private static func note() {
        for j in g.models.cuts.jobs.values where j.done.wait(timeout: .now()) == .success { trace(j.door, "cut") }
        for v in g.vehicles { trace(v, "vehicle") }
        for p in g.peds { trace(p.fig, "figure") }
    }

    static func memory(_ what: String) {
        begin()
        g.missions.lines = []
        g.fixedRain = 0
        r.resize(960, 600, 0.5)
        let P = g.player, a = what.split(separator: ":").map(String.init),
            paper = GPU.need(
                r.dev.makeTexture(
                    descriptor: {
                        let d = MTLTextureDescriptor.texture2DDescriptor(
                            pixelFormat: .bgra8Unorm, width: 960, height: 600, mipmapped: false)
                        d.usage = [.renderTarget, .shaderRead]
                        d.storageMode = .private
                        return d
                    }()))
        func draw(_ wait: Bool = false) {
            autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: paper, wait: wait) }
        }
        func clear() {
            g.vehicles.removeAll {
                $0.node.removeFromParentNode()
                return true
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
        }
        /// goes where no vehicle is until the finest versions that are too many have been given back
        func leave() {
            P.vehicle = nil
            clear()
            for i in 0..<(CarModels.patience + 60 * 40) {
                autoreleasepool { g.models.arrive([], V3(0, 900, 0)) }
                if i % 200 == 0 { draw() }
            }
            for _ in 0..<8 { draw(true) }
        }
        if let name = a.first { requireNames([name], ["play"]) }
        if a.first == "play" {
            play(a.count > 1 ? Float(a[1]) ?? 600 : 600, draw)
            return
        }
        let rounds = ProcessInfo.processInfo.environment["ROUNDS"].flatMap { Int($0) } ?? 2,
            kinds = (ProcessInfo.processInfo.environment["KINDS"] ?? "hatch,sedan,sport,van").split(separator: ",").compactMap { q in
                Kind.allCases.first { "\($0)" == q }
            }, at = V2(-60, 125)
        guard !kinds.isEmpty else { return check(false, "no vehicle kinds to test") }
        var l: [Held] = [], opened = 0
        for n in 0...rounds {
            let t0 = CACurrentMediaTime(), before = opened
            // all finest bodies and cuts of this round, made side by side
            autoreleasepool {
                P.vehicle = nil
                put(at, 0)
                clear()
                let s = g.roadSpot(at), l = kinds.map { g.spawnCar($0, 4, s.0, s.1) }
                g.models.settle(l, v3(s.0, City.ground(s.0) + 1))
                while CACurrentMediaTime() - t0 < 25,
                    !kinds.map({ k in (k == .bus ? [Float(-1)] : [1, -1]).map { CarDoor.of(k, g.models, $0) != nil }.allSatisfy { $0 } })
                        .allSatisfy({ $0 })
                { usleep(3000) }
            }
            for k in kinds {
                autoreleasepool {
                    P.vehicle = nil
                    put(at, 0)
                    clear()
                    let s = g.roadSpot(at), v = g.spawnCar(k, 4, s.0, s.1)
                    v.mission = true
                    let mid = v3(v.pos, v.y + 1)
                    for side in [k == .bus || n % 2 == 1 ? Float(-1) : 1] {
                        P.pos = v.pos - perp(v.fwd) * side * (v.hw + 1.6) - v.fwd
                        P.y = City.ground(P.pos)
                        g.models.settle([v], mid)
                        note()
                        g.openDoor(v, 0.12, side)
                        if g.doors.contains(where: { $0.v === v }) { opened += 1 }
                        for i in 0..<90 {
                            autoreleasepool {
                                g.vehicles.removeAll {
                                    if $0 !== v {
                                        $0.node.removeFromParentNode()
                                        return true
                                    }
                                    return false
                                }
                                P.velocity = .zero
                                g.tick(1 / 60)
                            }
                            g.scene.cam.pos = mid + V3(perp(v.fwd).x, 0.4, perp(v.fwd).y) * -side * 4.5
                            g.scene.cam.look = mid
                            draw()
                            if i > 20 && g.doors.isEmpty { break }
                        }
                    }
                }
            }
            // the painting she takes down is wanted again after every failure
            autoreleasepool {
                for _ in 0..<3 {
                    g.missions.start(g.missions.list[4])
                    g.missions.clean()
                }
            }
            note()
            leave()
            let h = held()
            l.append(h)
            tell(String(format: "round %d (%d doors, %.1f s)", n, opened - before, CACurrentMediaTime() - t0), h)
        }
        // compared with a round before it in which the doors on the same side were opened; with many rounds, one in which all that is kept for good was there
        let x = l[rounds % 2 + (rounds > 3 ? 2 : 0)], y = l[rounds]
        check(
            y.cuts <= kinds.count * 4 && (met["cut"] ?? 0) >= rounds * kinds.count,
            "of \(met["cut"] ?? 0) door cuts \(y.cuts) are still there")
        check(opened >= (rounds + 1) * kinds.count * 3 / 4, "\(opened) doors were opened")
        check(
            y.rest - x.rest < 8,
            String(
                format:
                    "opening doors again and again leaves the memory of the graphics chip as it is: %.1f MB, then %.1f MB, near versions and cuts not counted",
                x.rest, y.rest))
        check(
            y.geos == x.geos && y.rows == x.rows,
            "the renderer knows as many geometries as before: \(x.geos) in lists of \(x.rows), then \(y.geos) in \(y.rows)")
        check(y.store == x.store, String(format: "nothing new in the store that never shrinks: %.2f MB, then %.2f MB", x.store, y.store))
    }

    /// Play as fast as it can be worked out, thirty steps a second and a picture for every eighth of them, in stretches of 22 s: on foot, into a vehicle, driving, out again; every fourth time she dies and comes to at the hospital. Each stretch begins in another quarter with another kind of vehicle
    private static func play(_ secs: Float, _ draw: (Bool) -> Void) {
        let P = g.player, t0 = CACurrentMediaTime(),
            quarters = [
                V2(-60, 125), V2(-800, -505), V2(330, -60), V2(-40, 190), V2(-300, -470), V2(420, 60), V2(-995, -118), V2(-222, -266)
            ], kinds = [Kind.hatch, .police, .sport, .bus, .van, .scooter, .sedan, .taxi]
        var l: [Held] = [], n = 0, done: Float = 0, rides = 0, deaths = 0, stretch = 0, first = Set<Int>()
        func tick(_ t: Float, _ f: () -> Void = {}) {
            var e: Float = 0
            while e < t {
                autoreleasepool {
                    f()
                    g.tick(1 / 30)
                }
                e += 1 / 30
                n += 1
                if n % 8 == 0 { draw(false) }
                if n % 30 == 0 {
                    note()
                    shapes(g.scene.rootNode)
                }
            }
            done += t
        }
        func shapes(_ x: Node) {
            trace(x.geometry, "shape")
            for c in x.children { shapes(c) }
        }
        while done < secs && CACurrentMediaTime() - t0 < 165 {
            let at = quarters[stretch % 8], k = kinds[(stretch + stretch / 8) % 8]
            if P.vehicle != nil { g.exitCar(force: true) }
            autoreleasepool { put(g.walkSpot(at), Float(stretch)) }
            P.hp = 100
            first.insert(stretch % 8)
            g.input.key(13, true)
            tick(6) { g.yaw += 0.004 }
            g.input.key(13, false)
            for v in g.vehicles where v.mission { v.mission = false }
            if autoreleasepool(invoking: { drop(k, P.pos) }) { rides += 1 }
            g.vehicles.last?.mission = false
            g.input.rt = 0.8
            var s: Float = 0
            tick(9) {
                s += 1 / 30
                g.input.lx = sin(s * 0.9) * 0.4
            }
            g.input.rt = 0
            g.input.lx = 0
            if P.vehicle != nil {
                tick(1.5) { g.input.lt = 1 }
                g.input.lt = 0
                g.input.hit("use")
                tick(3)
                if P.vehicle != nil { g.exitCar(force: true) }
            }
            if stretch % 4 == 3 {
                P.hp = 1
                g.hurt(50)
                deaths += 1
                tick(2)
            }
            while g.mode == .over && CACurrentMediaTime() - t0 < 180 { tick(1) }
            tick(2)
            g.heat = 0
            stretch += 1
            if stretch % 3 == 0 {
                for _ in 0..<4 { draw(true) }
                let raw = held()
                g.models.settle([], V3(0, 900, 0))
                let h = held()
                if raw.rest - h.rest > 1 { log(String(format: "%.1f MB of near versions were still in the making", raw.rest - h.rest)) }
                l.append(h)
                tell(
                    String(
                        format: "after %.0f s of play, %.0f s on the clock, %d shapes alive of %d, numbers up to %d", done,
                        CACurrentMediaTime() - t0, alive("shape"), met["shape"] ?? 0, Geo.nextID()), h)
            }
        }
        log("play: \(Int(done)) s in \(Int(CACurrentMediaTime() - t0)) s, \(rides) rides, \(deaths) deaths, \(first.count) quarters")
        if l.count < 6 {
            check(false, "too little play to tell")
            return
        }
        // everything has to settle once all quarters and kinds have been met
        func most(_ a: ArraySlice<Held>) -> Double { a.map(\.rest).max()! }
        let half = l.count / 2, a = most(l[..<half]), b = most(l[half...])
        check(
            b - a < 12,
            String(
                format:
                    "the memory of the graphics chip settles in play: at most %.1f MB in the first half, %.1f MB in the second, near versions and door cuts not counted",
                a, b))
        let sorts = Kind.allCases.filter(CarDoor.has).count
        check(
            l.allSatisfy { $0.cuts <= sorts * 4 + 2 },
            "never more door cuts than kinds, sides and versions: at most \(l.map(\.cuts).max()!) at once, \(met["cut"] ?? 0) made")
        check(
            l.last!.store - l[0].store < 0.008 * Double(l.last!.straps - l[0].straps) + 0.01,
            String(
                format: "what is stored for good during play are the belts of new faces at the wheel: %.2f MB, %d belts",
                l.last!.store - l[0].store, l.last!.straps - l[0].straps))
        check(
            l.allSatisfy { $0.geos == l[0].geos && $0.rows == l[0].rows },
            "the renderer knows as many geometries at the end as at the start: \(l[0].geos), then \(l.last!.geos)")
        let v = l.last!
        check(
            v.vehicles <= g.vehicles.count + 12,
            "vehicles that have left the town are gone: \(v.vehicles) of \(met["vehicle"] ?? 0) alive, \(g.vehicles.count) in town")
    }
}

extension SelfTest {
    /// what saves memory on the road, as far as it can be tested without a chip: runs with the settings
    static func storageTest() {
        // ray tracing in the gap after a picture
        let gap = Gap()
        var ran: [Int] = []
        gap.hand { ran.append(1) }
        check(ran == [1], "without a picture on its way a build starts at once")
        gap.hand { ran.append(2) }
        check(ran == [1], "one build after the other")
        gap.pictureLeaves()
        gap.jobDone()
        check(ran == [1], "no build beside a picture")
        gap.hand { ran.append(3) }
        gap.pictureReturns()
        check(ran == [1, 2], "one build in the gap after a picture")
        gap.jobDone()
        check(ran == [1, 2, 3], "and the next as long as no picture comes")
        gap.pictureLeaves()
        gap.hand { ran.append(4) }
        gap.startAnew()
        check(ran == [1, 2, 3, 4], "no build waits for a picture that is lost")
        gap.jobDone()
        gap.jobDone()
        gap.pictureReturns()
        gap.hand { ran.append(5) }
        check(ran.last == 5, "what comes back late does no harm")
        // two pictures on their way, as on a busy chip: one build for each that returns
        let busy = Gap()
        var builds = 0
        for _ in 0..<2 { busy.pictureLeaves() }
        for _ in 0..<50 { busy.hand { builds += 1 } }
        for _ in 0..<50 {
            busy.pictureReturns()
            busy.pictureLeaves()
            busy.jobDone()
        }
        check(builds == 50, "builds get done on a busy chip as well: \(builds) of 50")

        // lists that are finished
        var grown: [V4] = []
        grown.reserveCapacity(4096)
        for i in 0..<100 { grown.append(V4(repeating: Float(i))) }
        let before = grown.capacity, kept = grown
        grown.trim()
        check(
            grown == kept && before >= 4096 && grown.capacity < 200,
            "a finished list gives its spare room back: \(before) to \(grown.capacity)")
        var none: [Int] = []
        none.trim()
        check(none.isEmpty, "an empty list stays empty")
        var cells = CellLists(5), plain = [[Int32]](repeating: [], count: 5), rng = RNG(3)
        for i in 0..<200 {
            let c = Int(rng.next() % 4)  // the last one stays empty
            cells.add(Int32(i), to: c)
            plain[c].append(Int32(i))
            if i == 120 { cells.pack() }  // somebody adds after all
        }
        cells.pack()
        check((0..<5).allSatisfy { Array(cells[$0]) == plain[$0] }, "packed cells hold what was put in, also after another addition")

        // a movement is stored once: every recorded turn has to come back from it
        let frames = 9, bones = 3
        var turns = [simd_quatf]()
        for _ in 0..<frames * bones {
            turns.append(simd_normalize(simd_quatf(vector: V4(rng.r(-1, 1), rng.r(-1, 1), rng.r(-1, 1), rng.r(-1, 1)))))
        }
        for loop in [false, true] {
            let clip = Clip(
                name: "test", fps: 30, frames: frames, bones: ["a", "b", "c"], rot: turns, root: [V3](repeating: .zero, count: frames),
                loop: loop)
            let off = (0..<frames * bones).filter {
                abs(abs(simd_dot(clip.turn($0 / bones, $0 % bones).vector, turns[$0].vector)) - 1) > 1e-5
            }
            check(off.isEmpty, "every turn of a \(loop ? "repeated" : "single") movement comes back: \(off.count) of \(turns.count) differ")
        }
    }
}

import Metal
import simd
import Foundation
import QuartzCore

/// Fast drives with a clock on every picture: what the game step cost, what the drawing cost, what came late, how much memory there is.
extension SelfTest {
    static func footprint() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &i) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        return r == KERN_SUCCESS ? Double(i.phys_footprint) / 1e6 : 0
    }
    static func memory() -> String {
        String(format: "memory %.0f MB, of it on the graphics chip %.0f MB", footprint(), Double(GPU.dev.currentAllocatedSize) / 1e6)
    }

    /// where a car is after s metres along a line, and which way it points
    struct Track {
        var p: [V2], s: [Float] = [0]
        var length: Float { s.last! }
        init(_ q: [V2]) {
            p = []
            for a in q where p.last.map({ dist($0, a) > 0.5 }) ?? true { p.append(a) }
            for i in 1..<max(p.count, 1) { s.append(s[i - 1] + dist(p[i], p[i - 1])) }
        }
        func at(_ d: Float) -> (V2, V2) {
            let d = clampf(d, 0, length)
            var i = 1
            while i < p.count - 1 && s[i] < d { i += 1 }
            let k = (d - s[i - 1]) / max(s[i] - s[i - 1], 1e-4)
            return (mix2(p[i - 1], p[i], k), norm(p[i] - p[i - 1]))
        }
        /// bends taken in a curve, as a fast car would
        func smooth(_ d: Float) -> (V2, V2) {
            var q = V2(0, 0)
            for k in -4...4 { q += at(d + Float(k) * 3).0 / 9 }
            let a = at(d - 6).0, b = at(d + 6).0
            return (q, dist(a, b) > 0.1 ? norm(b - a) : at(d).1)
        }

        struct Drive {
            // busy: what the processor really did for a picture; `work` is by the clock and grows when other programs want the computer
            var work: [Double] = [], busy: [Double] = [], step: [Double] = [], draw: [Double] = [], gpu: [Double] = [],
                causes: [String: (Int, Double)] = [:],
                notes: [String] = [], mem0 = 0.0, mem1 = 0.0, metres: Float = 0
            func over(_ ms: Double) -> Int { zip(work, gpu).filter { max($0, $1) > ms }.count }
        }
    }
    /// drives a real car along a track at a steady speed, one picture after the other at sixty a second. `each` may look at the state after every step
    static func fast(
        _ t: Track, speed: Float, W: Int = 1920, H: Int = 1200, stills: [Float] = [], name: String, own: Bool = false,
        each: (Float) -> Void = { _ in }
    ) -> Track.Drive {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let tx = r.dev.makeTexture(descriptor: d)!
        r.resize(W, H, sharp)
        var o = Track.Drive()
        let (p0, d0) = t.smooth(0)
        put(p0, headingOf(d0))
        g.vehicles.removeAll { v in
            if dist(v.pos, p0) < 14 {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        let car = g.spawnCar(.sport, 2, p0, headingOf(d0))
        car.mission = true
        g.player.pos = p0 + perp(d0) * 1.8
        g.yaw = headingOf(d0)
        g.input.hit("use")
        sim(0.1)
        g.letGo()
        g.player.vehicle = car
        sim(
            1.2,
            each: {
                car.pos = p0
                car.vel = .zero
                car.heading = headingOf(d0)
            })
        let me = car
        // warm up: the first pictures build what every later one shares
        for _ in 0..<90 {
            autoreleasepool {
                me.pos = p0
                me.vel = .zero
                me.heading = headingOf(d0)
                g.tick(1 / 60)
                r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                usleep(4000)
            }
        }
        // per picture: pieces swapped in, and 1000 for each build of tracing on the chip
        var load: [Int] = [], had = City.town?.swapped ?? 0
        o.mem0 = footprint()
        var s: Float = 0, still = stills, next = CACurrentMediaTime(), v: Float = 0
        // own: the game chooses how sharp to draw, as it does for the player
        var eye = Sharpness(), shown = CACurrentMediaTime(), steps = [Int](repeating: 0, count: Sharpness.scales.count)
        while s < t.length - 5 {
            autoreleasepool {
                if own {
                    let n = CACurrentMediaTime()
                    if eye.next(Float(n - shown), Float(r.gpuMS)) { r.resize(W, H, eye.scale) }
                    shown = n
                    steps[eye.step] += 1
                }
                // the road is kept free: this is about loading, not about driving
                v = min(speed, v + 22 / 60)
                s += v / 60
                let (p, dir) = t.smooth(s)
                g.vehicles.removeAll { q in
                    if q !== me && dist(q.pos, p + dir * 14) < 13 {
                        q.node.removeFromParentNode()
                        return true
                    }
                    return false
                }
                me.pos = p
                me.heading = headingOf(dir)
                me.vel = dir * v
                me.health = 100
                g.player.hp = 100
                g.heat = 0
                g.yaw += wrapPi(headingOf(dir) - g.yaw) * 0.12
                g.sinceMouse = 9
                g.slowest = ""
                let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                let a = CACurrentMediaTime()
                g.tick(1 / 60)
                me.pos = p
                let b = CACurrentMediaTime()
                r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: false)
                let c = CACurrentMediaTime()
                o.busy.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e6)
                clock += 1.0 / 60
                o.step.append((b - a) * 1000)
                o.draw.append((c - b) * 1000)
                o.work.append((c - a) * 1000)
                o.gpu.append(r.gpuMS)
                each(s)
                if let t = City.town {
                    load.append(t.swapped - had + 1000 * Tracer.shared.busy)
                    had = t.swapped
                }
                if b - a > 0.008 {
                    let w =
                        g.slowest.isEmpty
                        ? "many small things"
                        : g.slowest.split(separator: " ").enumerated().filter { $0.0 % 2 == 0 }.map { String($0.1) }.joined(separator: "+")
                    let e = o.causes[w] ?? (0, 0)
                    o.causes[w] = (e.0 + 1, max(e.1, (b - a) * 1000))
                    if o.notes.count < 14 { o.notes.append(String(format: "%.0f m: step %.1f ms [%@]", s, (b - a) * 1000, g.slowest)) }
                }
                if max(o.work.last!, r.gpuMS) > 25 && o.notes.count < 24 {
                    o.notes.append(
                        String(
                            format: "%.0f m: picture %.1f ms (step %.1f, preparing %.1f, chip %.1f) %@", s, max(o.work.last!, r.gpuMS),
                            (b - a) * 1000, (c - b) * 1000, r.gpuMS, r.lateNote)
                            + (load.isEmpty
                                ? ""
                                : "; pieces in the last 4 pictures \(load.suffix(4).reduce(0) { $0 + $1 % 1000 }), tracing builds \(load.suffix(4).reduce(0) { $0 + $1 / 1000 })")
                    )
                }
                next = max(next + 1.0 / 60, CACurrentMediaTime())
                let w = next - CACurrentMediaTime()
                if w > 0 { usleep(UInt32(w * 1e6)) }
                if let q = still.first, s >= q {
                    still.removeFirst()
                    shot("\(name)_\(Int(q))", 2)
                    r.resize(W, H, sharp)
                    for _ in 0..<12 { r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true) }
                    next = CACurrentMediaTime()
                }
            }
        }
        o.mem1 = footprint()
        o.metres = s
        func q(_ a: [Double], _ k: Double) -> Double {
            let b = a.sorted()
            return b.isEmpty ? 0 : b[min(b.count - 1, Int(Double(b.count) * k))]
        }
        let whole = zip(o.work, o.gpu).map { max($0, $1) }
        log(
            String(
                format:
                    "%@: %.0f m at %.0f km/h, %d pictures. Longest %.1f ms, 99.9%% under %.1f, 99%% under %.1f, middle %.1f; over 16.7 ms: %d, over 25 ms: %d",
                name, s, speed * 3.6, whole.count, whole.max() ?? 0, q(whole, 0.999), q(whole, 0.99), q(whole, 0.5), o.over(16.7),
                o.over(25)))
        log(
            String(
                format:
                    "   game step: middle %.1f, 99%% %.1f, longest %.1f ms; preparing: middle %.1f, 99%% %.1f, longest %.1f ms; chip: middle %.1f, 99%% %.1f, longest %.1f ms",
                q(o.step, 0.5), q(o.step, 0.99), o.step.max() ?? 0, q(o.draw, 0.5), q(o.draw, 0.99), o.draw.max() ?? 0, q(o.gpu, 0.5),
                q(o.gpu, 0.99), o.gpu.max() ?? 0))
        log(
            String(
                format:
                    "   the processor's own work for a picture: middle %.1f, 99%% %.1f, longest %.1f ms; what the clock shows beyond that is waiting",
                q(o.busy, 0.5), q(o.busy, 0.99), o.busy.max() ?? 0))
        if own {
            log(
                "   sharpness the game chose, pictures at each step: "
                    + zip(Sharpness.scales, steps).map { "\($0.0): \($0.1)" }.joined(separator: ", "))
            r.resize(W, H, sharp)
        }
        // the chip's time comes a picture or two later
        if load.count == whole.count && load.count > 9 {
            var a: [Double] = [], b: [Double] = []
            for i in 4..<load.count { if load[(i - 4)...i].allSatisfy({ $0 == 0 }) { b.append(whole[i]) } else { a.append(whole[i]) } }
            log(
                String(
                    format:
                        "   while something was loaded: %d pictures, middle %.1f, 99%% %.1f, longest %.1f ms, over 25 ms: %d; while nothing was: %d pictures, middle %.1f, 99%% %.1f, longest %.1f ms, over 25 ms: %d",
                    a.count, q(a, 0.5), q(a, 0.99), a.max() ?? 0, a.filter { $0 > 25 }.count, b.count, q(b, 0.5), q(b, 0.99), b.max() ?? 0,
                    b.filter { $0 > 25 }.count))
        }
        log(String(format: "   memory %.0f MB before, %.0f MB after, %@", o.mem0, o.mem1, memory()))
        for (k, v) in o.causes.sorted(by: { $0.value.1 > $1.value.1 }) {
            log(String(format: "   steps over 8 ms: %d x %@, up to %.1f ms", v.0, k, v.1))
        }
        for n in o.notes { log("   " + n) }
        g.player.vehicle = nil
        me.node.removeFromParentNode()
        g.vehicles.removeAll { $0 === me }
        return o
    }

    /// the small map: once round the ring road and through the middle at 200 km/h
    static func ringRoad() {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        log(memory())
        let ring: [Float] = [
            -1390, -760, -1010, -985, -500, -1120, 80, -1140, 500, -1060, 800, -800, 980, -320, 1010, 180, 985, 480, 910, 740, 560, 800,
            100, 790, -400, 740, -900, 620, -1290, 460, -1410, 200
        ]
        let a = fast(Track(Roads.P(ring)), speed: 55.6, name: "ring road")
        let R = g.city.roads,
            b = fast(
                Track(R.route(V2(-1000, -570), V2(820, 128)) + R.route(V2(820, 128), V2(-310, 0))), speed: 55.6, name: "through the middle")
        check(a.metres + b.metres > 5000, "drove \(Int(a.metres + b.metres)) m")
        log("over 25 ms: \(a.over(25) + b.over(25)) pictures")
    }

    /// the large town (start with PANAME_TOWN=1). what: stills, drive, far, churn or all
    static func town(_ what: String) {
        guard let t = City.town else { return check(false, "a town is loaded (PANAME_TOWN=1)") }
        if !what.hasPrefix("at:"), what.contains("+") {
            for part in what.components(separatedBy: "+") { tested(part) { town(part) } }
            return
        }
        let groups = what.components(separatedBy: ",")
        func want(_ s: String) -> Bool { what == "all" || groups.contains(s) || groups.contains(where: { $0.hasPrefix(s + ":") }) }
        if want("routes") || want("flow") {
            var waits = Traffic.Waits()
            waits.add(1, 2, false, 9)
            waits.add(2, 3, false, 9)
            check(!waits.first(1, 2, false, 9), "two full exits in a row still have to wait")
            waits.add(3, 1, nil, 9)
            check(waits.first(1, 2, false, 9) && !waits.first(2, 3, false, 9), "one gate opens when the exit queue leads back to it")
            let R = Roads(), f = V2(1, 0)
            R.nodes = [RoadNode(p: V2(-70, 0), edges: [0]), RoadNode(p: V2(10, 0), edges: [0])]
            R.edges = [RoadEdge(a: 0, b: 1, cls: 0, name: "", half: 1.3)]
            func road(_ p: V2, _ d: V2, _ r: Float) -> [[(V2, V2)]] { Driver.behind(R, Array(R.edges.indices), p, d, 1.42, r) }
            func gap(_ end: Float, _ wall: Float = 60, _ trail: [V2] = [], _ walk: Bool = false, _ partial: Bool = false) -> Driver.Bay? {
                Driver.bay(.zero, f, trail, 2.35, 0.91, 1.42, V2(1.85, 0.84), 0, { _, _ in 0 }, partial: partial, radius: 4.7, road: road) {
                    p, _, r, own in
                    p.x > -wall
                        && (own
                            || (!walk || abs(p.x + 4.5) > 0.6) && p.y - r > -1.32
                                && (p.y + r < 1.32 || p.x + r < -10 && p.x - r > -end && p.y + r < 3.3))
                }
            }
            let b = gap(24)
            check(
                (b?.metres ?? 0) > 10 && (b?.way.last?.y ?? 0) > 2 && gap(14) == nil && gap(24, 6) == nil && gap(24, 21) == nil,
                "backs into a reachable gap beyond the parked cars only with a clear way past")
            let trail = (0...27).reversed().map { V2(-Float($0) * 0.75, 0) }
            check(
                gap(24, 60, [], true) == nil && gap(24, 60, trail, true) != nil && gap(24, 5, trail, true) == nil,
                "a tyre may touch the walk only on the way it came, a post still stops it")
            let short = gap(14, 10, trail, false, true)
            check(
                short?.partial == true && (short?.metres ?? 0) > 7 && (short?.metres ?? 10) < 9,
                "without room to pass, goes only as far as the obstruction allows")
            if let b = short, b.way.count >= 7 {
                let i = b.reached(b.way[4], b.way.count - 7)
                check(i == 4 && b.track[i].3 == trail.count - 4, "keeps the untravelled trail when stopped short of the steering target")
            }
            check(
                Driver.follows(f * 6, f, V2(0.8, 0.6), 2.5, 2, 1.8) && !Driver.follows(f * 6, f, perp(f), 2, 2, 1.8)
                    && !Driver.follows(-f * 6, f, f, 1, 2, 1.8), "a car closing up behind joins the row, one crossing or ahead does not")
            var retry = Driver.Retry()
            check(
                (0..<4).allSatisfy { i in
                    let now = Float(i * 2), a = gap(24, 2, [], false, true), b = gap(24, 3, [], false, true)
                    return retry.ready(now, .zero, f * 6) && a == nil && b == nil && !retry.ready(now + 1, .zero, f * 6)
                } && retry.ready(8, .zero, f * 6) && Driver.firstBack(gap(24)?.metres, 1, nil, 2),
                "both ends blocked for four attempts, then one opens")
            check(
                retry.ready(9, .zero, f * 10) && retry.ready(9, -f * 4, f * 10),
                "either car moving more than three metres reopens the search")
            func back(_ k: Kind, _ o: Kind) -> Driver.Bay? {
                let a = Spec.all[k]!, b = Spec.all[o]!
                return Driver.bay(
                    .zero, f, [], a.L / 2, a.W / 2, a.base / 2, V2(b.L, b.W) / 2, 0, { _, _ in 0 }, partial: true,
                    radius: a.base / tan(a.steer), road: { Driver.behind(R, [0], $0, $1, a.base / 2, $2) }
                ) { p, _, r, _ in p.x > -10 && abs(p.y) + r < 1.37 }
            }
            let bus = back(.bus, .van), van = back(.van, .bus)
            check(
                bus?.partial == true && van?.partial == true && Driver.firstBack(van?.metres, 1, bus?.metres, 2, partial: (true, true))
                    && !Driver.firstBack(7, 2, 10, 1, rows: (3, 1)),
                "bus meets van, take the longer clear retreat if neither can pass, prefer the shorter queue")
            R.edges[0].stretch = 0
            var single = Driver.Single()
            let east = Driver.Single.key(R.edges[0], true), west = Driver.Single.key(R.edges[0], false)
            if single.open(east, 1) { single.take(east, 1) }
            if single.open(west, 1) { single.take(west, 1) }
            check(
                single.open(east, 1) && !single.open(west, 1) && single.open(west, 2),
                "two arrivals together, only the first end goes, a waiting driver holds nothing")
            single.see(R, 0, .zero, -f, false, false, 2)
            check(single.open(east, 2), "no claim by a parked car")
            single.see(R, 0, .zero, -f, false, true, 2)
            check(!single.open(east, 2) && single.open(east, 3), "hold for an oncoming car until it clears the stretch")
            single.see(R, 0, .zero, -f, true, false, 3)
            check(!single.open(east, 3) && single.open(west, 3), "the player standing in the stretch still counts")
            var e = R.edges[0]
            e.half = 1.37
            check(!Driver.fits(e, .bus) && !Driver.fits(e, .van), "no bus or van among the parked cars on a narrow two-way street")
            e.oneway = true
            check(!Driver.fits(e, .bus) && Driver.fits(e, .van), "on a one-way street the van fits alone")
            let Q = Roads()
            Q.nodes = [V2(-20, 0), .zero, V2(20, 0), V2(20, 20), V2(0, 20)].map { RoadNode(p: $0) }
            for (a, b) in [(0, 1), (1, 2), (2, 3), (3, 4), (4, 1)] {
                Q.nodes[a].edges.append(Q.edges.count)
                Q.nodes[b].edges.append(Q.edges.count)
                Q.edges.append(RoadEdge(a: a, b: b, cls: 1, name: "", oneway: true, half: a == 0 ? 1.37 : 4))
            }
            let exits = Driver.exits(Q, .bus)
            check(
                exits[0] == 20 && exits[2] == 0 && exits[3].isInfinite,
                "out of the narrow street straight onto the wide circuit, never against a one-way street")
            Q.edges[2].half = 1.6
            check(
                Driver.fits(Q.edges[2], .bus) && !Driver.corner(Q, 1, 2, 2, .bus) && Driver.exits(Q, .bus)[2].isInfinite,
                "a bus needs room round the corner too, even a street earlier")
            R.nodes[0] = RoadNode(p: V2(-10, 0), edges: [0, 1])
            R.nodes.append(RoadNode(p: V2(-50, 30), edges: [1]))
            R.edges.append(RoadEdge(a: 2, b: 0, cls: 0, name: "", oneway: true, half: 1.3))
            func round() -> Driver.Bay? {
                Driver.bay(.zero, f, [], 2.35, 0.91, 1.42, V2(1.85, 0.84), 25, { _, _ in 0 }, radius: 4.7, road: road) { p, _, _, _ in
                    p.x > -14 || p.y > 1
                }
            }
            check((round()?.way.last?.y ?? 0) > 8, "with no trail backs round the bend into the incoming one-way street")
            R.nodes[2].p = V2(-10, 50)
            R.nodes[0].edges.append(2)
            R.nodes.append(RoadNode(p: V2(-60, 0), edges: [2]))
            R.edges.append(RoadEdge(a: 3, b: 0, cls: 0, name: "", half: 1.3))
            let turn = round()?.way ?? []
            check(
                (turn.last?.y ?? 0) > 12
                    && (2..<max(2, turn.count)).allSatisfy { i in
                        let a = turn[i - 2] - turn[i - 1], b = turn[i - 1] - turn[i]
                        return len(norm(a) - norm(b)) * 4.7 < (len(a) + len(b)) / 2 + 0.003
                    }, "with no trail turns within steering lock at the junction when straight back is blocked")
            R.edges[1].a = 0
            R.edges[1].b = 2
            check(round() == nil, "does not turn into an outgoing one-way street in reverse")
            check(
                Driver.firstBack(9, 1, 12, 2) && !Driver.firstBack(12, 2, 9, 1) && Driver.firstBack(9, 2, 9, 1)
                    && !Driver.firstBack(nil, 2, 9, 1) && Driver.firstBack(12, 1, nil, 2),
                "shorter way back, then car number, never the one with no way back")
        }
        if !what.hasPrefix("at:") {
            let before = checks
            if townMore(t, what) {
                requireChecks(after: before, name: what)
                return
            }
        }
        let known = ["all", "stills", "around", "map", "drive", "views", "life", "churn", "picture"]
        if what.hasPrefix("at:") {
            requireNames(Array(groups.dropFirst()), known + ["ground", "who", "count"])
        } else {
            requireNames(groups, known)
        }
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        noHud = true
        log(
            "\(t.file.name): \(t.file.index.count) squares, \(t.file.edges.count) street pieces, \(t.file.blocks.count) blocks, \(g.city.lamps.count) lamps, \(g.city.slots.count) parking places, \(g.city.signals.count) signals; plan opened in \(Int(t.opened * 1000)) ms"
        )
        let w = t.arrive(g.player.pos, whole: true)
        log(String(format: "all pieces in reach after another %.2f s: ", w) + t.summary)
        log(memory())
        do {
            var n: [String: Int] = [:], boats: [String] = []
            for (_, l) in t.lays {
                for q in TownBank.things(l) {
                    n["\(q.kind)", default: 0] += 1
                    if [.barge, .house, .launch].contains(q.kind) {
                        boats.append(String(format: "%@ %.0f %.0f", "\(q.kind)", q.p.x + Float(l.x) * 256, q.p.z + Float(l.z) * 256))
                    }
                }
            }
            if !n.isEmpty {
                log(
                    "river bank: \(t.levelled) corners of the quays brought to their level, \(t.bank?.climbs ?? 0) even ramps; "
                        + n.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ") + "; boats: "
                        + boats.sorted().joined(separator: ", "))
            }
        }
        // pictures of any places: town at:<file>, one line each: name x z heading height hour rain [lookdown]. Height 0 is behind the player, more is a free camera that many metres over the ground
        if what.hasPrefix("at:") || what == "picture" {
            let rows: String
            if what == "picture" {
                rows = pictureRow(t)
            } else {
                do { rows = try String(contentsOfFile: String(groups[0].dropFirst(3)), encoding: .utf8) } catch {
                    stop("cannot read town views: \(error)")
                }
            }
            var count = 0
            for l in rows.split(separator: "\n") where !l.hasPrefix("#") {
                // town foot emits LOOK rows with a pitch in degrees. Older lists use the drop at 60 m.
                let degrees = l.hasPrefix("LOOK ")
                let f = l.dropFirst(degrees ? 5 : 0).split(separator: " ").map(String.init)
                let n = f.dropFirst().compactMap { Float($0) }
                guard n.count >= 6, n.count == f.count - 1, n.allSatisfy(\.isFinite) else {
                    stop("invalid town view: \(l)")
                }
                count += 1
                let up = n[3], h = n[2]
                g.sky.hour = n[4]
                g.fixedRain = n[5]
                g.sky.stale = true
                let q = up > 0 ? V2(n[0], n[1]) : g.walkSpot(V2(n[0], n[1]))
                put(q, h)
                t.arrive(q, whole: true)
                sim(1.5)
                g.player.fig.node.isHidden = up > 0
                if up > 0 {
                    let e = v3(q, City.ground(q) + up)
                    g.scene.cam.pos = e
                    let down = n.count > 6 ? n[6] : 0
                    g.scene.cam.look = e + v3(headingVec(h) * 60, degrees ? -60 * tan(down * .pi / 180) : -down)
                    g.scene.cam.fieldOfView = 62
                    g.camPos = e
                    g.atmosphere(0)
                }
                g.scene.cut = true
                // PURE=1: the slow reference with a ray for every point, to compare shades with
                if ProcessInfo.processInfo.environment["PURE"] != nil {
                    Renderer.truth = true
                    Renderer.cfg = ~(1 << 28 | 1 << 11)
                    shot(f[0], 240)
                    Renderer.truth = false
                    Renderer.cfg = ~0
                } else {
                    shot(f[0], 30)
                }
                log(
                    String(format: "%@ at %.1f, %.1f, ground %.2f (", f[0], q.x, q.y, City.ground(q))
                        + (t.what(q).map { "\($0)" } ?? "nothing")
                        + String(format: "): %d vehicles, %d people", g.vehicles.count, g.peds.count))
                // which houses stand there: along three lines of sight, for whoever wants to know why one looks as it does
                // what the ground is made of from eight metres ahead to two behind, half a metre a letter, and its height on three lines
                if what.hasSuffix(",ground") {
                    let d = headingVec(h)
                    for r in 0..<21 {
                        var row = "", high = ""
                        for c in 0..<33 {
                            let p: V2 = q + d * (8 - Float(r) * 0.5) - perp(d) * (Float(c) * 0.5 - 8)
                            guard let l = t.lays.values.first(where: { Int(floor(p.x / 256)) == $0.x && Int(floor(p.y / 256)) == $0.z })
                            else { continue }
                            let o = p - V2(Float(l.x), Float(l.z)) * 256
                            guard let k = l.top.find(o) else {
                                row += "."
                                continue
                            }
                            row += "\(l.top.kind[k])".prefix(1)
                            if c % 8 == 0 { high += String(format: " %.2f", l.top.level(l.top.y, k, o)) }
                        }
                        log("ground \(row)\(high)")
                    }
                }
                if what.hasSuffix(",who") {
                    for a in [Float(-0.45), 0, 0.45] {
                        let d = headingVec(h + a)
                        var s: Float = 1
                        while s < 160 {
                            let p = q + d * s, m = MM(Int(p.x * 1000), Int(p.y * 1000))
                            if let b = t.ready.values.lazy.flatMap({ $0.houses }).first(where: {
                                $0.home && Monument.inside(m, $0.rings[0])
                            }) {
                                let l = HouseLook(b)
                                log(
                                    String(
                                        format:
                                            "  %+.2f at %.0f m (%.0f, %.0f): house %d, %@, age %d, roof %d, %d floors, %.1f m, monument %d, %d corners, %@",
                                        a, s, p.x, p.y, b.id, "\(l.family)", b.age, b.roof, b.floors, Float(b.tall) / 100,
                                        (b.more?.flags ?? 0) & 1, b.rings[0].count, b.more == nil ? "made up" : "from the plan"))
                                break
                            }
                            s += 0.5
                        }
                    }
                }
            }
            guard count > 0 else { stop("no town views to test") }
            // where one shop of every trade is, as places to look at
            if TilePiece.count {
                log(
                    "made: "
                        + TilePiece.made.sorted { $0.value > $1.value }.prefix(70).map { "\($0.key) \($0.value / 1000)k" }.joined(
                            separator: ", "))
                return
            }
            if what.hasSuffix(",who") {
                var seen: [Int: Int] = [:]
                for q in t.ready.values.sorted(by: { ($0.x, $0.z) < ($1.x, $1.z) }) {
                    for b in q.houses where b.home {
                        for s in b.more?.spots ?? [] where s.kind == .shop && s.ring < b.rings.count && s.wide > 380 {
                            let r = b.rings[s.ring], a = V2(Float(r[s.side].x), Float(r[s.side].y)) / 1000,
                                e = V2(Float(r[(s.side + 1) % r.count].x), Float(r[(s.side + 1) % r.count].y)) / 1000, d = norm(e - a),
                                o = -perp(d), p = a + d * (Float(s.at) / 100) + o * 4.2
                            if seen[s.trade, default: 0] > 1 || t.what(p) == .house || t.what(p) == nil { continue }
                            seen[s.trade, default: 0] += 1
                            log(String(format: "shop %02d_%d %.1f %.1f %.2f 1.6 14 0 3", s.trade, seen[s.trade]!, p.x, p.y, headingOf(-o)))
                        }
                    }
                }
            }
            // and some yards with a door and things beside it
            if what.hasSuffix(",who") {
                var n = 0, all = 0
                for q in t.tiles.values.sorted(by: { ($0.x, $0.z) < ($1.x, $1.z) }) {
                    for (i, w) in q.sides.joined().enumerated() where w.door != nil {
                        all += 1
                        let k = w.things
                        if k.count > 1 && w.room >= 3.4 && i % 5 == 0 && n < 40 {
                            n += 1
                            let s = w.at(w.door!, 4.6) + V2(q.origin.x, q.origin.z)
                            log(String(format: "yard y%02d %.1f %.1f %.2f 1.6 14 0 6", n, s.x, s.y, headingOf(-w.o)))
                        }
                    }
                }
                log("doors in yards: \(all)")
            }
            if what.hasSuffix(",who") || !what.contains(",") { return }
        }
        func per(_ a: [Double]) -> String {
            let b = a.sorted()
            return b.isEmpty ? "none" : String(format: "%d, middle %.0f ms, longest %.0f ms", b.count, b[b.count / 2], b.last!)
        }
        log("squares made: " + per(t.squareMS) + "; fronts made: " + per(t.frontMS))
        let places = TownPlaces.of(t)
        if want("stills") {
            for (n, p, h, up, hr, wet) in places.stills {
                g.sky.hour = hr
                g.fixedRain = wet
                g.sky.stale = true
                let q = g.walkSpot(p)
                put(q, h)
                t.arrive(q, whole: true)
                sim(1)
                if up > 0 {
                    let y = City.ground(q) + up
                    g.scene.cam.pos = v3(q, y)
                    g.scene.cam.look = v3(q + headingVec(h) * 60, y - 12)
                    g.scene.cam.fieldOfView = 62
                    g.camPos = g.scene.cam.pos
                    g.atmosphere(0)
                }
                g.scene.cut = true
                shot("town_" + n, 40)
                log(
                    String(
                        format: "%@ at %.0f, %.0f, ground %.1f m, drawing origin %.0f, %.0f", n, q.x, q.y, City.ground(q), r.org.x, r.org.z)
                )
            }
        }
        if want("around") {
            for (n, off, h, up) in [
                ("start", V2(0, 0), Float(0.6), Float(0)), ("west", V2(-500, -200), 2.0, 0), ("above", V2(0, 0), 0.8, 70)
            ] {
                let q = g.walkSpot(t.start + off)
                put(q, h)
                t.arrive(q, whole: true)
                sim(2)
                if up > 0 {
                    let e = v3(q, City.ground(q) + up)
                    g.scene.cam.pos = e
                    g.scene.cam.look = e + v3(headingVec(h) * 60, -22)
                    g.scene.cam.fieldOfView = 62
                    g.camPos = e
                    g.atmosphere(0)
                }
                g.scene.cut = true
                shot("around_" + n, 40)
                log(
                    "\(n) at \(Int(q.x)), \(Int(q.y)): \(g.vehicles.count) vehicles, \(g.peds.count) people, inside a house: \(t.inside(q))"
                )
            }
        }
        if want("map") {
            put(g.walkSpot(t.start), 0.6)
            noHud = false
            sim(0.5)
            shot("town_hud")
            g.mode = .map
            g.hud.update(Float(0.01))
            shot("town_map")
            g.mode = .play
            noHud = true
        }
        if want("drive") {
            g.fixedRain = 0
            g.sky.hour = 14
            g.sky.stale = true
            t.forget()
            let f = TownGraph.Finder(t.graph), T = places.tour,
                track = Track(
                    T.count == 2 && t.way(T[0], T[1]).count > 2 ? t.way(T[0], T[1]) : zip(T, T.dropFirst()).flatMap { f.way($0, $1) ?? [] })
            t.arrive(track.p[0], whole: true)
            t.forget()
            let o = fast(track, speed: 55.6, stills: [900, 2600, 4700], name: "town drive")
            log(
                "   late squares in \(t.lateSquares) looks, late fronts in \(t.lateFronts); \(t.swapped) pieces shown; loading step: longest \(String(format: "%.2f", t.slowestStep)) ms, swapping in \(String(format: "%.2f", t.slowestSwap)) ms; "
                    + t.summary)
            log("   squares made: " + per(t.squareMS) + "; fronts made: " + per(t.frontMS))
            check(o.metres > places.longest, "drove \(Int(o.metres)) m")
            check(o.over(25) == 0, "no picture over 25 ms: \(o.over(25))")
            check(t.lateSquares + t.lateFronts == 0, "nothing came late")
            check(o.mem1 < (t.rim == nil ? 2000 : 5000), String(format: "memory %.0f MB", o.mem1))
        }
        if want("views") {
            let W = 1920, H = 1200, tx = target(W, H)
            r.resize(W, H, sharp)
            for (n, p, h, up, hr, wet) in places.views {
                g.sky.hour = hr
                g.fixedRain = wet
                g.sky.stale = true
                let q = g.walkSpot(p)
                put(q, h)
                t.arrive(q, whole: true)
                sim(0.5)
                var gpu: [Double] = [], cpu: [Double] = []
                func look(_ k: Int) {
                    let e = v3(q, City.ground(q) + up), a = h + Float(k) * 0.004
                    g.scene.cam.pos = e
                    g.scene.cam.look = e + v3(headingVec(a) * 60, up > 20 ? -14 : -1)
                    g.scene.cam.fieldOfView = 62
                    g.camPos = e
                    g.atmosphere(0)
                }
                for k in 0..<200 {
                    autoreleasepool {
                        g.tick(1 / 60)
                        look(k)
                        let a = CACurrentMediaTime()
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                        let b = CACurrentMediaTime()
                        if k > 50 {
                            gpu.append(r.gpuMS)
                            cpu.append((b - a) * 1000 - r.gpuMS)
                        }
                    }
                }
                gpu.sort()
                cpu.sort()
                log(
                    String(
                        format:
                            "view %@: chip quarter %.1f, middle %.1f, 95%% %.1f, longest %.1f ms; preparing middle %.1f, 95%% %.1f ms; ", n,
                        gpu[gpu.count / 4], gpu[gpu.count / 2], gpu[gpu.count * 95 / 100], gpu.last!, cpu[cpu.count / 2],
                        cpu[cpu.count * 95 / 100]) + r.stats)
                r.prof = true
                r.passMS = [:]
                for k in 200..<230 {
                    autoreleasepool {
                        g.tick(1 / 60)
                        look(k)
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                    }
                }
                r.prof = false
                log(
                    "   "
                        + r.passMS.map { ($0.key, $0.value.sorted()[$0.value.count / 2]) }.sorted { $0.1 > $1.1 }.prefix(9).map {
                            "\($0.0) \(String(format: "%.1f", $0.1))"
                        }.joined(separator: ", "))
            }
        }
        if want("life") {
            flow(t, places, pics: true)
            walks(t, places)
            crash(t, places)
            let (a, b) = t.box
            for z in stride(from: a.y + 700, to: max(b.y, a.y + 701), by: 1000) {
                for x in stride(from: a.x + 700, to: max(b.x, a.x + 701), by: 1000) { t.arrive(V2(x, z), whole: true) }
            }
            let s = t.sag
            log(
                String(
                    format:
                        "ground: where one stands is at most %.1f cm from the drawn surface (middle of every triangle of %d squares shown so far; worst in square %d, %d)",
                    s.0 * 100, s.3, s.1, s.2))
            check(s.0 < 0.03, "feet and wheels stand on the drawn ground")
        }
        if want("churn") {
            let tx = target(640, 400)
            r.resize(640, 400, sharp)
            let m0 = footprint()
            var made = 0
            for (k, p) in places.jumps.enumerated() {
                t.forget()
                t.arrive(p, whole: true)
                made += t.swapped
                for _ in 0..<8 {
                    t.step(p, V2(0, 0))
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                }
                log(String(format: "   jump %d: %d pieces so far, memory %.0f MB, ", k + 1, made, footprint()) + t.summary)
            }
            check(made > 0, "town pieces loaded")
            log(String(format: "%d pieces made and dropped: %.0f MB before, %.0f MB after", made, m0, footprint()))
        }
    }
    /// the small map written as a plan, read back and compared; open it with PANAME_TOWN=1 PANAME_PLAN=<file>
    static func export() {
        let t0 = CACurrentMediaTime(), (f, ts) = g.city.plan(), b = f.bytes(ts)
        do { try Data(b).write(to: URL(fileURLWithPath: out + "/today.plan")) } catch { stop("cannot write today.plan") }
        guard let q = PlanFile.read(Data(b)) else { return check(false, "the plan reads back") }
        log(
            String(
                format: "today's map as a plan: %d squares, %d street pieces, %d blocks, %d houses, %d things, %.0f kB, %.1f s", ts.count,
                f.edges.count, f.blocks.count, ts.reduce(0) { $0 + $1.houses.filter(\.home).count }, ts.reduce(0) { $0 + $1.items.count },
                Double(b.count) / 1000, CACurrentMediaTime() - t0))
        check(!ts.isEmpty && ts.allSatisfy { q.tile($0.x, $0.z) == $0 }, "every square reads back the same")
        check(q.edges == f.edges && q.nodes == f.nodes && q.blocks == f.blocks, "streets and blocks read back the same")
    }
    /// a saved game opens only in the world it was made in. Run once on the small map and once with PANAME_TOWN=1
    static func worlds() {
        begin()
        let P = g.player, keep = Game.saveOverride, here = City.town?.file.name ?? "today's map"
        let folder = URL(fileURLWithPath: out).appendingPathComponent(UUID().uuidString)
        Game.saveOverride = folder.appendingPathComponent("save.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        g.testing = false
        try? FileManager.default.createDirectory(at: Game.saveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        func put(_ world: String?, _ layout: Int?, _ at: V2 = V2(100, 100)) {
            let s = Game.Save(
                money: 4321, mission: 2, x: at.x, y: at.y, hour: 9, ammo: 7, pistol: true, snails: [], kills: 0, stolen: 0, km: 0,
                world: world, layout: layout)
            try! JSONEncoder().encode(s).write(to: Game.saveURL)
        }
        for (what, w, l) in [("another town", "Autre ville" as String?, 1 as Int?)]
            + (City.town == nil
                ? [("the invented town", "Ville d'essai", 1)]
                : [("today's map", nil, nil), ("an older layout of the same town", City.town!.file.name, City.town!.file.layout - 1)])
        {
            P.money = 80
            put(w, l)
            g.load()
            check(P.money == 80, "\(here) does not open a game of \(what)")
        }
        if let town = City.town, town.file.wholeSixth {
            let old = town.walk!.spot(town.start)
            put("Paris 1", 1, old)
            g.load()
            check(P.pos == old && P.money == 4321, "a first district pavement keeps its exact position")
            P.money = 80
            put("Paris 1", 1)
            g.load()
            check(
                P.money == 4321 && town.ashore(P.pos) && Game.place(town) == P.pos,
                "a first district save keeps its progress and opens on safe ground")
            put("Paris 1", 2)
            P.money = 80
            g.load()
            check(P.money == 80, "unrecognised first district layouts stay separate")
        }
        let at = g.walkSpot(City.town.map { $0.start + V2(300, 200) } ?? V2(300, 90))
        P.money = 1234
        P.pos = at
        g.save()
        P.money = 80
        P.pos = at + V2(50, 50)
        g.load()
        check(
            P.money == 1234 && dist(P.pos, at) < 40,
            String(format: "\(here) opens its own game, %.1f m from where it was saved", dist(P.pos, at)))
        g.testing = true
        Game.saveOverride = keep
    }
    /// one frozen street, the same slow walk of the camera, drawn as if it stood at different distances from the origin of the world, and compared picture by picture
    static func precision() {
        begin()
        g.fixedRain = 0
        g.sky.hour = 11
        g.sky.stale = true
        put(g.walkSpot(V2(-57, 125)), 1.4)
        sim(1)
        let W = 1280, H = 800, tx = target(W, H), buf = r.dev.makeBuffer(length: W * H * 4, options: .storageModeShared)!,
            c0 = g.scene.cam.pos, l0 = g.scene.cam.look, d = simd_normalize(l0 - c0)
        r.resize(W, H, sharp)
        func grab() -> [UInt8] {
            let q = GPU.queue.makeCommandBuffer()!, b = q.makeBlitCommandEncoder()!
            b.copy(
                from: tx, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: W, height: H, depth: 1),
                to: buf, destinationOffset: 0, destinationBytesPerRow: W * 4, destinationBytesPerImage: W * H * 4)
            b.endEncoding()
            q.commit()
            q.waitUntilCompleted()
            return [UInt8](UnsafeRawBufferPointer(start: buf.contents(), count: W * H * 4))
        }
        func walk(_ away: V3) -> [[UInt8]] {
            r.away = away
            var o: [[UInt8]] = []
            for k in 0..<256 {
                autoreleasepool {
                    let s = Float(max(0, k - 200)) * 0.004
                    g.scene.cam.pos = c0 + d * s
                    g.scene.cam.look = l0 + d * s
                    r.render(g.scene, time: 100, dt: 1 / 60, hud: nil, target: tx, wait: true)
                    if k >= 224 { o.append(grab()) }
                }
            }
            return o
        }
        /// average difference in steps of 1/255, and how many of a thousand pixels differ by more than 16 steps
        func far(_ a: [UInt8], _ b: [UInt8]) -> (Double, Double) {
            var s = 0, n = 0
            for i in stride(from: 1, to: a.count, by: 4) {
                let d = abs(Int(a[i]) - Int(b[i]))
                s += d
                if d > 16 { n += 1 }
            }
            return (Double(s) / Double(a.count / 4), Double(n) * 4000 / Double(a.count))
        }
        /// what jumps from one picture to the next and back: shaking shows here
        func shake(_ v: [[UInt8]]) -> Double {
            var s = 0
            for k in 1..<(v.count - 1) {
                for i in stride(from: 1, to: v[k].count, by: 4) { s += abs(Int(v[k + 1][i]) - 2 * Int(v[k][i]) + Int(v[k - 1][i])) }
            }
            return Double(s) / Double((v.count - 2) * v[0].count / 4)
        }
        func keep(_ n: String, _ a: [UInt8]) { try? Data(a).write(to: URL(fileURLWithPath: out + "/\(n).bgra")) }
        _ = walk(V3(0, 0, 0))
        _ = walk(V3(0, 0, 0))
        let home = walk(V3(0, 0, 0))
        keep("origin", home.last!)
        var base = shake(home)
        log(String(format: "at the origin: unrest %.3f", base))
        for (n, x, z) in [
            ("origin again", Float(0), Float(0)), ("1.4 km", 1000, 1000), ("9.0 km", 6400, 6300), ("6.4 km", 6400, 0),
            ("origin, third time", 0, 0), ("9.0 km, second time", 6400, 6300), ("18.1 km", 12800, 12800), ("origin, last time", 0, 0)
        ] {
            let v = walk(V3(x, 0, z)), q = far(home.last!, v.last!), u = shake(v)
            if x == 0 { base = max(base, u) }
            keep(n, v.last!)
            log(
                String(
                    format:
                        "%@: unrest %.3f, average difference from the first %.3f of 255, %.2f of 1000 pixels clearly different; drawing origin %.0f, %.0f",
                    n, u, q.0, q.1, r.org.x, r.org.z))
            if x > 0 { check(u < base * 1.10 + 0.02, "no more unrest than at the origin") }
        }
        // across the line where the drawing origin moves on by 512 m: the picture right after must follow the one before like any other
        r.away = V3(6400, 0, 0)
        g.scene.cam.pos = c0
        g.scene.cam.look = l0
        for _ in 0..<3 { r.render(g.scene, time: 100, dt: 1 / 60, hud: nil, target: tx, wait: true) }
        let sx: Float = d.x > 0 ? 1 : -1, from = r.org
        var last: [UInt8] = [], steps: [(Double, Bool)] = [], was = r.org
        r.away.x = from.x + sx * 384 - c0.x - d.x * 0.120
        for k in 0..<260 {
            autoreleasepool {
                let s = Float(max(0, k - 200)) * 0.004
                g.scene.cam.pos = c0 + d * s
                g.scene.cam.look = l0 + d * s
                r.render(g.scene, time: 100, dt: 1 / 60, hud: nil, target: tx, wait: true)
                if k > 204 {
                    let now = grab()
                    if !last.isEmpty { steps.append((far(last, now).0, r.org != was)) }
                    last = now
                }
                was = r.org
            }
        }
        let plain = steps.filter { !$0.1 }.map { $0.0 }.sorted(), at = steps.filter { $0.1 }
        log(
            String(
                format:
                    "origin moved %d times (%.0f to %.0f); one picture to the next differs by %.3f of 255 in the middle, %.3f at most; where the origin moves: ",
                at.count, from.x, r.org.x, plain[plain.count / 2], plain.last!)
                + at.map { String(format: "%.3f", $0.0) }.joined(separator: ", "))
        check(at.count == 1 && at[0].0 < plain.last! * 1.15 + 0.01, "nobody sees the origin move")
        r.away = V3(0, 0, 0)
    }
    static func target(_ W: Int, _ H: Int) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return r.dev.makeTexture(descriptor: d)!
    }
}

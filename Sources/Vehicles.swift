import Foundation
import simd
import CoreText

enum Kind: Int, CaseIterable { case hatch, sedan, sport, van, taxi, police, bus, scooter }

struct Spec {
    var name: String, L: Float, W: Float, H: Float, base: Float, mass: Float
    var vmax: Float, acc: Float, grip: Float, steer: Float, wheelR: Float, value: Int
    static let all: [Kind: Spec] = [
        .hatch: Spec(
            name: "Puce", L: 3.7, W: 1.68, H: 1.48, base: 2.35, mass: 1, vmax: 36, acc: 7.5, grip: 10.5, steer: 0.55, wheelR: 0.30,
            value: 250),
        .sedan: Spec(
            name: "Berline Royale", L: 4.7, W: 1.82, H: 1.45, base: 2.85, mass: 1.4, vmax: 43, acc: 8.2, grip: 10.5, steer: 0.55,
            wheelR: 0.33, value: 600),
        .sport: Spec(
            name: "Fronde GT", L: 4.3, W: 1.88, H: 1.22, base: 2.55, mass: 1.2, vmax: 60, acc: 14.5, grip: 13.5, steer: 0.55, wheelR: 0.34,
            value: 2500),
        .van: Spec(
            name: "Fourgon", L: 5.1, W: 1.98, H: 2.25, base: 3.1, mass: 2.2, vmax: 33, acc: 6, grip: 9, steer: 0.52, wheelR: 0.34,
            value: 400),
        .taxi: Spec(
            name: "Taxi Parisien", L: 4.7, W: 1.82, H: 1.45, base: 2.85, mass: 1.4, vmax: 42, acc: 8.5, grip: 10.5, steer: 0.55,
            wheelR: 0.33, value: 500),
        .police: Spec(
            name: "Patrouille", L: 4.5, W: 1.82, H: 1.5, base: 2.75, mass: 1.5, vmax: 50, acc: 11.5, grip: 12, steer: 0.58, wheelR: 0.33,
            value: 0),
        .bus: Spec(
            name: "Autobus", L: 11.5, W: 2.5, H: 3.0, base: 5.8, mass: 7, vmax: 25, acc: 4, grip: 8, steer: 0.62, wheelR: 0.48, value: 300),
        .scooter: Spec(
            name: "Moustique", L: 1.75, W: 0.62, H: 1.1, base: 1.25, mass: 0.28, vmax: 34, acc: 10, grip: 12, steer: 0.62, wheelR: 0.23,
            value: 120)
    ]
    static let paints: [V3] =
        [
            V3(0.64, 0.64, 0.62), V3(0.014, 0.015, 0.018), V3(0.15, 0.16, 0.175), V3(0.165, 0.0060, 0.0065), V3(0.014, 0.045, 0.16),
            V3(0.014, 0.075, 0.055),
            V3(0.60, 0.35, 0.030), V3(0.15, 0.30, 0.37), V3(0.48, 0.125, 0.016), V3(0.36, 0.30, 0.215)
        ]
        + [
            V3(0.66, 0.66, 0.65), V3(0.62, 0.63, 0.64), V3(0.64, 0.64, 0.62), V3(0.58, 0.57, 0.53), V3(0.66, 0.66, 0.65),
            V3(0.63, 0.635, 0.64),  // white, cold and warm
            V3(0.40, 0.405, 0.41), V3(0.34, 0.345, 0.35), V3(0.27, 0.275, 0.285), V3(0.38, 0.375, 0.36), V3(0.17, 0.175, 0.185),
            V3(0.115, 0.12, 0.13), V3(0.085, 0.088, 0.095), V3(0.20, 0.195, 0.185),  // silver and grey
            // black
            V3(0.010, 0.010, 0.011), V3(0.012, 0.012, 0.014), V3(0.022, 0.022, 0.024), V3(0.010, 0.011, 0.013), V3(0.030, 0.031, 0.034),
            V3(0.010, 0.022, 0.065), V3(0.012, 0.030, 0.085), V3(0.020, 0.040, 0.075), V3(0.075, 0.012, 0.016), V3(0.105, 0.135, 0.150),
            V3(0.060, 0.070, 0.055)
        ]  // night blue, wine, slate, moss
    /// colours as the streets of Paris wear them: vans mostly white, taxis dark or white, little that is bright
    static func paint(_ k: Kind, _ r: inout RNG) -> Int {
        func one(_ q: [Int]) -> Int { q[r.i(q.count)] }
        switch k {
        case .taxi: return one([1, 24, 25, 20, 21, 2, 0])
        case .van: return one([0, 10, 12, 0, 11, 14, 10, 16, 18, 29, 7])
        case .scooter: return one([1, 24, 26, 0, 10, 20, 4, 3, 22, 33, 5, 28])
        default: return r.chance(0.035) ? one([3, 5, 6, 7, 8]) : one([0, 1, 2, 4, 9] + Array(10..<34))
        }
    }
}

/// The two finest bodies take seconds to work out. Once made they lie in the caches folder of this very build of the game, and are there at once the next time
enum NearStore {
    private static let test = CommandLine.arguments.contains("--test")
    private static let home: URL? = {
        guard var k = BakeKey.build, let c = BakeKey.folder else { return nil }
        // Lettering cut into the bus and police car comes from the installed fonts.
        for name in ["HelveticaNeue-Bold", "HelveticaNeue-Medium", "AvenirNext-Bold", "AvenirNext-DemiBold"] {
            let font = CTFontCreateWithName(name as CFString, 1000, nil)
            guard let u = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL, let d = try? Data(contentsOf: u, options: .mappedIfSafe)
            else { return nil }
            d.withUnsafeBytes { k.add($0) }
        }
        let all = c.appendingPathComponent("Paname vehicles"), d = all.appendingPathComponent(String(k.h, radix: 16)),
            F = FileManager.default
        func born(_ u: URL) -> Date { (try? F.attributesOfItem(atPath: u.path))?[.creationDate] as? Date ?? .distantPast }
        for o in ((try? F.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? []).filter({
            $0.lastPathComponent != d.lastPathComponent
        }).sorted(by: { born($0) > born($1) }).dropFirst(2) { try? F.removeItem(at: o) }
        return (try? F.createDirectory(at: d, withIntermediateDirectories: true)) == nil ? nil : d
    }()  // what older builds left behind goes, except for the last two
    static func get(_ w: CarModels.What, _ make: () -> CarOrder.Raw) -> CarOrder.Raw {
        guard case .body(let k, let l) = w, l <= 1, l == 1 || !test || ProcessInfo.processInfo.environment["PANAME_NEAR"] != nil,
            let f = home?.appendingPathComponent("\(k)\(l)")
        else { return make() }
        let key = "1/" + f.deletingLastPathComponent().lastPathComponent + "/" + f.lastPathComponent
        let limit = (l == 1 ? 6 : 128) << 20
        if let size = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit,
            let d = try? Data(contentsOf: f, options: .mappedIfSafe), d.count <= limit, let r = open(d, key)
        {
            return r
        }
        let r = make()
        if 40 + r.0.count * 32 + (r.1.count + r.2.count + r.3.count) * 4 <= limit { try? pack(r, key).write(to: f, options: .atomic) }
        return r
    }
    private static func sum(_ b: UnsafeRawBufferPointer, _ key: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for x in key.utf8 { h = (h ^ UInt64(x)) &* 0x100000001b3 }
        for i in stride(from: 0, to: b.count, by: 4) {
            h = (h ^ UInt64(b.loadUnaligned(fromByteOffset: i, as: UInt32.self))) &* 0x100000001b3
        }
        return h
    }
    static func pack(_ r: CarOrder.Raw, _ key: String) -> Data {
        let n = [r.0.count, r.1.count, r.2.count, r.3.count]
        var d = Data()
        n.withUnsafeBytes { d.append(contentsOf: $0) }
        r.0.withUnsafeBytes { d.append(contentsOf: $0) }
        for i in [r.1, r.2, r.3] { i.withUnsafeBytes { d.append(contentsOf: $0) } }
        let h = d.withUnsafeBytes { sum($0, key) }
        withUnsafeBytes(of: h) { d.append(contentsOf: $0) }
        return d
    }
    static func open(_ d: Data, _ key: String) -> CarOrder.Raw? {
        d.withUnsafeBytes { b in
            if b.count < 40 || b.count > 128 << 20 { return nil }
            let n = (0..<4).map { b.loadUnaligned(fromByteOffset: $0 * 8, as: Int.self) }, s = MemoryLayout<PV>.stride
            guard n[0] > 0, n[1] > 0, !n.contains(where: { $0 < 0 || $0 > 1 << 26 }), n.dropFirst().allSatisfy({ $0 % 3 == 0 }),
                b.count == 40 + n[0] * s + (n[1] + n[2] + n[3]) * 4,
                b.loadUnaligned(fromByteOffset: b.count - 8, as: UInt64.self) == sum(UnsafeRawBufferPointer(rebasing: b.dropLast(8)), key)
            else { return nil }
            var at = 32
            func list<T>(_ n: Int, _ t: T.Type) -> [T] {
                if n == 0 { return [] }
                defer { at += n * MemoryLayout<T>.stride }
                return [T](unsafeUninitializedCapacity: n) { p, c in
                    if n > 0 { memcpy(p.baseAddress!, b.baseAddress! + at, n * MemoryLayout<T>.stride) }
                    c = n
                }
            }
            let v = list(n[0], PV.self), i = list(n[1], UInt32.self), c = list(n[2], UInt32.self), g = list(n[3], UInt32.self)
            return i.contains { $0 >= n[0] } || c.contains { $0 >= n[0] } || g.contains { $0 >= n[0] } ? nil : (v, i, c, g)
        }
    }
}

/// All vehicle shapes, made once at launch. Bodies have no wheels: parked cars wear a set of four, moving ones four that turn.
final class CarModels {
    struct Set { var lods: [Geo], dist: [Float] }
    /// kinds built the new way: one skin, exact cuts, four distance versions
    static func fine(_ k: Kind) -> Bool { k != .scooter }
    /// never parked, so the set of four standing wheels is made in one design only
    static func moving(_ k: Kind) -> Bool { k == .bus || k == .police }
    /// The version seen from arm's length. It is made when a vehicle that shows it comes near, on the side; until then the next one stands in. When none has been near for a while it is given up again
    final class Near {
        let what: What, geo: Geo, stand: Geo
        // state 0: not there, 1: being made, 2: there
        fileprivate(set) var state = 0, used = 0, size = 0, kept = false
        fileprivate weak var job: Operation?
        init(_ w: What, _ g: Geo, _ s: Geo) {
            what = w
            geo = g
            stand = s
        }
    }
    let cuts = CarDoor.Cache()
    var clearances: [Kind: Clearance] = [:]
    private var near: [Int: Near] = [:], ready: [(Near, Geo, [Geo]?)] = [], round = 0
    private let gate = NSLock(), left = DispatchGroup(),
        side = {
            let q = OperationQueue()
            q.qualityOfService = .userInitiated
            q.maxConcurrentOperationCount = 2
            return q
        }()
    private var rising: [Geo] = []
    /// bytes of near versions there right now, and of everything else that vehicles are made of
    private(set) var nearSize = 0, streetSize = 0
    /// metres from a vehicle's end at which its near versions are asked for, and the finest body of the three nearest ones, which takes seconds to make; pictures without any use after which one may go, and how much may stay all the same
    static let reach: Float = 10, early: Float = 24, patience = 1500, spare = 24 << 20
    enum What {
        case body(Kind, Int), trace(Kind), wheel(Kind, Int, Int), four(Kind, Int, Int), lamp(Kind, Int, Int), fork(Int), legs(Int), stand(
            Int), box(Int, Int), driver(Int, Int, Int), badge(Int, Int), beacon(Int, Int), display(Int), rider(Int, Int), wiper(
                Kind, Int, Int, Int), burnt(Kind, Int), ashes(Kind, Int)
    }
    /// the wipers of a kind, and in how many positions their blades are bent to the glass; in between they are turned
    static func wipers(_ k: Kind) -> [CarParts.Wipe] {
        switch k {
        case .hatch: return HatchCar.wipers
        case .sedan, .taxi, .police: return SaloonCar.wipers
        case .van: return VanCar.wipers
        case .sport: return SportCar.wipers
        case .bus: return BusCar.wipers
        case .scooter: return []
        }
    }
    static func screen(_ k: Kind, _ x: Float, _ y: Float) -> CarParts.P {
        switch k {
        case .hatch: return HatchCar.hull.front(x, y)
        case .van: return VanCar.hull.front(x, y)
        case .sport: return SportCar.hull.front(x, y)
        case .bus: return BusCar.onFront(x, y)
        default: return SaloonCar.hull.front(x, y)
        }
    }
    static let bends = 8
    static func make(_ w: What) -> Mesh {
        switch w {
        case .body(let k, let l):
            let m = shape(k, l, false)
            if l == 0 && fine(k) { Panels.refine(m, k) }
            Panels.stamp(m, k)
            return m
        case .trace(let k):
            let m = shape(k, fine(k) ? 3 : 2, true)
            for q in wheelPos(k) { wheel(m, q, k, 0, 3, 0) }
            if k == .scooter {
                var t = matrix_identity_float4x4
                t.columns.3 = V4(wheelPos(k)[0], 1)
                m.append(Scooter.fork(2), t)
            }
            return m
        case .wheel(let k, let d, let l):
            let m = Mesh()
            wheel(m, .zero, k, d, l, 1)
            return m
        case .four(let k, let d, let l):
            let m = Mesh()
            for q in wheelPos(k) { wheel(m, q, k, d, l, q.x < 0 ? -1 : 1) }
            if k == .scooter {
                var t = matrix_identity_float4x4
                t.columns.3 = V4(wheelPos(k)[0], 1)
                m.append(Scooter.fork(l), t)
                t.columns.3 = V4(Scooter.hinge, 1)
                m.append(Scooter.stand(l), t)
            }
            return m
        case .lamp(let k, let p, let l): return lamp(k, p, l)
        case .fork(let l): return Scooter.fork(l, 1)
        case .legs(let l): return Scooter.fork(l, 2)
        case .stand(let l): return Scooter.stand(l)
        case .box(let b, let l):
            return b > 6 ? SaloonCar.fare(b == 8) : b > 2 ? VanCar.livery(b - 3, l) : b == 2 ? VanCar.rack(l) : Scooter.box(b, l)
        case .driver(let q, let p, let l): return CarDriver.build(q, p, l)
        case .burnt(let k, let l): return burn(k, l)
        case .ashes(let k, let d):
            let m = Mesh()
            wheel(m, .zero, k, d, 1, 1)
            return scorched(m)
        case .badge(let q, let l): return CarDriver.badge(q, l)
        case .beacon(let s, let l): return PoliceCar.beacon(s, l)
        case .display(let l): return BusCar.display(l)
        case .rider(let n, let l): return Rider.build(n, l)
        case .wiper(let k, let i, let b, let l):
            let m = Mesh(), w = wipers(k)[i], on = { (x: Float, y: Float) -> CarParts.P in screen(k, x, y) }, u = w.lift(on),
                t = Float(b) / Float(bends - 1)
            CarParts.wiper(m, on, w.turn(w.a, t, u), w.turn(w.b, t, u), w.c, l)
            return m
        }
    }
    var bodies: [Int: Set] = [:], boxes: [Set] = [], drivers: [Set] = [], badges: [Set] = [], beacons: [Set] = [], riders: [Set] = [],
        display: Set!, forks: Set!, legs: Set!, stands: Set!, wheels: [Int: Set] = [:], fours: [Int: Set] = [:], lamps: [Int: Set] = [:]
    private(set) var traced: [Geo] = []
    var wings: [Kind: Wings] = [:]
    /// one wiper: its blade bent to the glass in every position, and what it turns round
    struct Arm { var bent: [Set], at: V3, axis: V3, sweep: Float }
    private(set) var arms: [Int: [Arm]] = [:]
    static let trims = 4
    /// every shape with its distance versions, except for those that are made when something burns
    var sets: [Set] {
        var l: [Set] = Array(bodies.values)
        l += boxes
        l += drivers
        l += badges
        l += beacons
        l += riders
        l.append(display)
        l.append(forks)
        l.append(stands)
        l += Array(wheels.values)
        l += Array(fours.values)
        l += Array(lamps.values)
        for a in arms.values { for x in a { l += x.bent } }
        return l
    }
    init() {
        // every mesh is a job; upload happens afterwards, on this thread
        var jobs: [What] = [], later: [What] = []
        func ask(_ w: What, _ l: Int, _ heavy: Bool) { if l == 0 && heavy { later.append(w) } else { jobs.append(w) } }
        for k in Kind.allCases {
            let f = CarModels.fine(k), s = k == .scooter
            for l in 0..<(f ? 4 : 3) { ask(.body(k, l), l, f || s) }
            jobs.append(.trace(k))
            for d in s ? 0..<1 : CarModels.rims(k).indices {
                for l in 0..<(s ? 3 : 4) {
                    ask(.wheel(k, d, l), l, true)
                    if (l > 0 || s) && (d == 0 || !CarModels.moving(k)) { ask(.four(k, d, l), l, true) }
                }
            }
            for p in 0..<(s ? 5 : 4) { for l in 0..<(p < 2 || p == 4 ? 3 : 1) { jobs.append(.lamp(k, p, l)) } }
        }
        for l in 0..<3 {
            ask(.fork(l), l, true)
            ask(.legs(l), l, true)
            jobs.append(.stand(l))
            ask(.box(0, l), l, true)
            ask(.box(1, l), l, true)
            for b in 2..<7 { ask(.box(b, l), l, true) }
            jobs += [.beacon(0, l), .beacon(1, l), .display(l)]
            for q in 0..<CarDriver.looks { jobs.append(.badge(q, l)) }
            for n in Rider.looks.indices { ask(.rider(n, l), l, true) }
            for p in 0..<CarDriver.places { for q in 0..<CarDriver.looks { ask(.driver(q, p, l), l, true) } }
        }
        jobs += [.box(7, 0), .box(8, 0)]
        for k in [Kind.hatch, .sedan, .van, .sport, .bus] {
            for i in 0..<2 { for b in 0..<CarModels.bends { for l in 0..<2 { ask(.wiper(k, i, b, l), l, true) } } }
        }
        // long ones first
        func weight(_ w: What) -> Int {
            if case .body(let k, let l) = w { return (CarModels.fine(k) ? 100 : 30) - l * 20 }
            if case .trace = w { return 15 }
            return 0
        }
        jobs.sort { weight($0) > weight($1) }
        var out: [CarOrder.Raw?] = Array(repeating: nil, count: jobs.count)
        let lock = NSLock(), list = jobs
        out.withUnsafeMutableBufferPointer { b in
            let p = UncheckedBox(b)
            DispatchQueue.concurrentPerform(iterations: list.count) { n in
                let m = NearStore.get(list[n]) { CarOrder.tidy(CarModels.make(list[n]).raw()) }
                lock.lock()
                p.v[n] = m
                lock.unlock()
            }
        }
        var got: [Int: [Int: Geo]] = [:], tr: [Int: Geo] = [:]
        func at(_ j: What) -> (Int, Int) {
            switch j {
            case .body(let k, let l): return (k.rawValue, l)
            case .trace(let k): return (-1 - k.rawValue, 0)
            case .wheel(let k, let d, let l): return (1000 + k.rawValue * 8 + d, l)
            case .four(let k, let d, let l): return (2000 + k.rawValue * 8 + d, l)
            case .lamp(let k, let p, let l): return (3000 + k.rawValue * 8 + p, l)
            case .fork(let l): return (4000, l)
            case .legs(let l): return (4004, l)
            case .stand(let l): return (4003, l)
            case .box(let b, let l): return (b < 2 ? 4001 + b : 4008 + b, l)
            case .driver(let q, let p, let l): return (4020 + p * CarDriver.looks + q, l)
            case .wiper(let k, let i, let b, let l): return (5000 + k.rawValue * 32 + i * 16 + b, l)
            case .beacon(let s, let l): return (4040 + s, l)
            case .display(let l): return (4042, l)
            case .badge(let q, let l): return (4044 + q, l)
            case .rider(let n, let l): return (4050 + n, l)
            case .burnt, .ashes: return (9000, 0)
            }
        }
        for (n, j) in jobs.enumerated() {
            let (i, l) = at(j)
            if let r = out[n], !r.0.isEmpty {
                out[n] = nil
                let g = Geo(r.0, r.1, r.2, r.3)
                streetSize += CarModels.size(g)
                if i < 0 { tr[-1 - i] = g } else { got[i, default: [:]][l] = g }
            }
        }
        for w in later {
            let (i, _) = at(w)
            let s = got[i]![1]!, g = Geo(standIn: s)
            got[i]![0] = g
            near[g.gid] = Near(w, g, s)
        }
        for (i, g) in got {
            let l = g.keys.sorted().map { g[$0]! }
            if i == 4000 {
                forks = Set(lods: l, dist: [5, 22])
                continue
            }
            if i == 4004 {
                legs = Set(lods: l, dist: [5, 22])
                continue
            }
            if i > 4000 { continue }
            let k = Kind(rawValue: i >= 1000 ? (i % 1000) / 8 : i)!, d = i % 1000 % 8, s = k == .scooter
            if i < 1000 {
                l.forEach { $0.trace = tr[i] }
                let q = Set(lods: l, dist: k == .bus ? [12, 26, 60] : CarModels.fine(k) ? [6.5, 16, 46] : (s ? [5, 22] : [13, 55]))
                bodies[i * 2] = q
                bodies[i * 2 + 1] = q
            } else if i < 2000 {
                wheels[k.rawValue * 8 + d] = Set(lods: l, dist: s ? [5, 22] : k == .bus ? [9, 20, 50] : [6, 14, 44])
            } else if i < 3000 {
                fours[k.rawValue * 8 + d] = Set(lods: l, dist: s ? [5, 22] : k == .bus ? [22, 50] : [14, 44])
            } else {
                lamps[k.rawValue * 8 + d] = Set(lods: l, dist: k == .bus ? [18, 60] : [14, 34])
            }
        }
        for b in 0..<2 { boxes.append(Set(lods: (0..<3).map { got[4001 + b]![$0]! }, dist: [5, 22])) }
        for b in 0..<(CarDriver.places * CarDriver.looks) { drivers.append(Set(lods: (0..<3).map { got[4020 + b]![$0]! }, dist: [5, 18])) }
        for b in 2..<7 { boxes.append(Set(lods: (0..<3).map { got[4008 + b]![$0]! }, dist: [6.5, 20])) }
        for b in 7..<9 { boxes.append(Set(lods: [got[4008 + b]![0]!], dist: [])) }
        func three(_ i: Int, _ d: [Float]) -> Set { Set(lods: (0..<3).map { got[i]![$0]! }, dist: d) }
        for b in 0..<2 { beacons.append(three(4040 + b, [9, 34])) }
        stands = three(4003, [5, 22])
        display = three(4042, [9.5, 40])
        badges = (0..<CarDriver.looks).map { three(4044 + $0, [5, 18]) }
        riders = Rider.looks.indices.map { three(4050 + $0, [4.5, 14]) }
        for k in [Kind.hatch, .sedan, .taxi, .van, .police, .sport, .bus] {
            arms[k.rawValue] = CarModels.wipers(k).indices.map { i in
                let w = CarModels.wipers(k)[i], p = CarModels.screen(k, abs(w.c.x), w.c.y)
                return Arm(
                    bent: (0..<CarModels.bends).map { b in
                        let g = got[5000 + (k == .taxi || k == .police ? Kind.sedan : k).rawValue * 32 + i * 16 + b]!
                        return Set(lods: [g[0]!, g[1]!], dist: [k == .bus ? 11 : 6.5])
                    }, at: CarParts.X(p.p, w.c.x < 0 ? -1 : 1), axis: CarParts.X(p.n, w.c.x < 0 ? -1 : 1), sweep: w.sweep)
            }
        }
        _ = BusCab.wheel
        for k in Kind.allCases { clearances[k] = Clearance(k, self) }
        for k in Kind.allCases { traced.append(tr[k.rawValue]!) }
    }
    private static func size(_ g: Geo) -> Int { g.vn * 32 + g.blend.upperBound * g.step }
    /// has a near version made on the side, two at a time, what is nearest first. Bodies are kept on disk from then on
    private func order(_ q: Near, _ first: Bool = false) {
        if q.state == 1, first { q.job?.queuePriority = .veryHigh }
        if q.state != 0 { return }
        q.state = 1
        left.enter()
        let o = BlockOperation { [self] in
            var pieces: [Geo]?
            let r = autoreleasepool {
                let r = NearStore.get(q.what) { CarOrder.tidy(CarModels.make(q.what).raw(), group: true) },
                    g = Geo(r.0, r.1, r.2, r.3, apart: true)
                if case .body(let k, _) = q.what, k != .scooter { pieces = CarModels.split(g) } else { g.group() }
                return g
            }
            gate.lock()
            ready.append((q, r, pieces))
            gate.unlock()
            left.leave()
        }
        o.queuePriority = first ? .veryHigh : .normal
        q.job = o
        side.addOperation(o)
    }
    /// takes in one finished near version, in store of its own so that it can be given back
    private func take() -> Bool {
        gate.lock()
        let n = ready.popLast()
        gate.unlock()
        guard let (q, r, l) = n else { return false }
        q.geo.become(r)
        if case .body(let k, _) = q.what { change(k, l) }
        q.state = 2
        q.size = CarModels.size(r)
        nearSize += q.size
        rising.append(q.geo)
        return true
    }
    /// near versions of everything that is close to the eye: asks for those that are missing, and notes that they are in use
    private func look(_ all: [Vehicle], _ eye: V3) {
        var three: [(Float, Vehicle)] = []
        for v in all {
            let d = simd_distance(v3(v.pos, v.y), eye) - v.hl
            v.unseen = d > 80
            if d < CarModels.early && !v.shell.isHidden && !v.node.isHidden {
                let i = three.firstIndex { d < $0.0 } ?? three.count
                if i < 3 {
                    three.insert((d, v), at: i)
                    if three.count > 3 { three.removeLast() }
                }
            }
        }
        for (n, x) in three.enumerated() {
            if let g = x.1.shell.lodSource ?? x.1.shell.geometry, let q = near[g.gid] {
                q.used = round
                order(q, n == 0)
            }
        }
        func go(_ x: Node) {
            if x.isHidden { return }
            if let g = x.geometry, let q = near[g.gid] {
                q.used = round
                order(q)
            }
            for c in x.children { go(c) }
            if let c = x.close { go(c.1) }
        }
        for v in all where simd_distance(v3(v.pos, v.y), eye) < CarModels.reach + v.hl {
            for c in v.node.children where c !== v.shell { go(c) }
            if v.shell.isHidden || v.node.isHidden { continue }
            if let g = v.shell.lodSource ?? v.shell.geometry, let q = near[g.gid] {
                q.used = round
                order(q)
            }
            // of a bus full of people only those who sit near by
            for c in v.shell.children {
                if c !== v.riders {
                    go(c)
                    continue
                }
                if c.isHidden { continue }
                for r in c.children where simd_distance(v.node.simdPosition + v.node.simdOrientation.act(r.simdPosition), eye) < 7.5 {
                    go(r)
                }
            }
        }
    }
    /// once a picture: takes in one near version that is done, asks for those that are needed, and gives up the one that has been of no use for longest
    func arrive(_ all: [Vehicle], _ eye: V3) {
        round += 1
        if take(), let g = rising.last { g.fresh = 0 }
        // it takes over within half a second
        rising.removeAll {
            $0.fresh = min($0.fresh + 1.0 / 24, 1)
            return $0.fresh >= 1
        }
        look(all, eye)
        if nearSize > CarModels.spare, round % 60 == 0,
            let q = near.values.filter({ $0.state == 2 && !$0.kept && round - $0.used > CarModels.patience }).min(by: { $0.used < $1.used })
        {
            if case .body(let k, _) = q.what {
                cuts.drop(k)
                change(k)
            }
            q.geo.become(q.stand)
            q.state = 0
            nearSize -= q.size
        }
    }
    private func finish() {
        guard left.wait(timeout: .now() + 120) == .success else { GPU.stop("vehicle loading timed out") }
        while take() {}
        for g in rising { g.fresh = 1 }
        rising = []
    }
    /// waits for all that is close to the eye, for pictures and measurements
    func settle(_ all: [Vehicle], _ eye: V3) {
        look(all, eye)
        finish()
    }
    /// makes sure that a near version is there and stays, for whoever wants to read its triangles. All of them if none is named
    func settle(_ g: Geo? = nil) {
        let l = near.values.filter { g == nil || $0.geo === g }
        for q in l {
            q.kept = true
            order(q)
        }
        finish()
    }
    /// how far a burnt-out body drops: its tyres are gone and it stands on its rims
    static func drop(_ k: Kind) -> Float { Spec.all[k]!.wheelR - rims(k)[0].rim - 0.004 }
    private var ruins: [Int: (body: Set, wheels: [Set], parts: [Near])] = [:]
    /// what is left of a kind after a fire, or nil while it is still being made: when the first one burns, on the side, and then kept
    func ruin(_ kind: Kind) -> (body: Set, wheels: [Set])? {
        let k = kind == .taxi ? Kind.sedan : kind, i = k.rawValue
        if ruins[i] == nil {
            let w = (0..<2).compactMap { $0 == 0 || k == .bus ? wheels[i * 8 + $0] : nil }
            guard let s = bodies[i * 2], !w.isEmpty else { return nil }
            func ask(_ w: What, _ g: Geo) -> Near {
                let o = Geo(standIn: g)
                o.trace = g.trace
                let q = Near(w, o, g)
                q.kept = true
                near[o.gid] = q
                order(q)
                return q
            }
            let p = [ask(.burnt(k, 1), s.lods[1]), ask(.burnt(k, 2), s.lods[2])] + w.indices.map { ask(.ashes(k, $0), w[$0].lods[1]) }
            ruins[i] = (
                Set(lods: [p[0].geo, p[1].geo], dist: [k == .bus ? 34 : 16]), p.dropFirst(2).map { Set(lods: [$0.geo], dist: []) }, p
            )
        }
        let r = ruins[i]!
        return r.parts.allSatisfy { $0.state == 2 } ? (r.body, r.wheels) : nil
    }
    /// fire takes glass, lamps, rubber and everything thin. What stays goes into one material that F_PAINT draws as burnt sheet metal; its red channel says what it was: 1 steel, 0.5 plastic, cloth and foam, 0 a black hole
    private static func scorched(_ m: Mesh, bus: Bool = false) -> Mesh {
        let gone: [M] = [.glass, .glassWin, .head, .tail, .signal, .glowCard, .decal, .plate, .tyre, .rubber],
            steel: [M] = [.paint, .alloy, .chrome]
        for t in gone { m.idx[t.rawValue] = [] }
        for t in M.allCases where !m.idx[t.rawValue].isEmpty {
            let k0: Float = steel.contains(t) ? 1 : t == .flat || t == .lens ? 0 : 0.5
            for i in Swift.Set(m.idx[t.rawValue]) {
                let j = Int(i), k: Float = bus && t == .lens && m.v[j].py > 0.95 ? 1 : k0
                (m.v[j].r, m.v[j].g, m.v[j].b, m.v[j].tint, m.v[j].wind) = (k, k, k, 0, 0)
            }
            if t != .paint {
                m.idx[M.paint.rawValue] += m.idx[t.rawValue]
                m.idx[t.rawValue] = []
            }
        }
        return m
    }
    /// a burnt-out body: the roof sags between its pillars, the bonnet has buckled, the whole of it is down on the rims
    private static func burn(_ k: Kind, _ l: Int) -> Mesh {
        let m = scorched(shape(k, l, false), bus: k == .bus), H = Spec.all[k]!.H, low = drop(k), van = k == .van,
            zc: Float = van ? -0.70 : -0.30, nose: Float = van ? 1.75 : k == .hatch ? 0.98 : 1.12
        func d(_ q: V3) -> Float {
            // a long roof falls in between its posts
            if k == .bus {
                let a = (q.z - 1.3) / 1.15, b = (q.z + 2.1) / 1.45, c = max(1 - q.x * q.x / 1.55, 0) * 0.78 + 0.22
                return -smooth(2.34, 2.62, q.y) * c * (0.115 * exp(-a * a) + 0.165 * exp(-b * b) + 0.012 * sin(q.z * 4 + q.x * 2))
            }
            let u = (q.x - 0.10) / 0.52, v = (q.z - zc) / (van ? 1.30 : 0.62), roof = smooth(H * 0.72, H * 0.97, q.y),
                sag = (van ? 0.115 : 0.085) * exp(-u * u - v * v) + 0.010 * sin(q.x * 7 + 1) * sin(q.z * 5)
            let hood = smooth(nose, nose + 0.22, q.z) * smooth(H * 0.42, H * 0.50, q.y) * smooth(0.78, 0.52, abs(q.x)) * (1 - roof),
                t = q.x / 0.5
            return -roof * sag + hood * (0.030 * exp(-t * t * 2) + 0.013 * sin(q.z * 13 + q.x * 4) - 0.006)
        }
        let e: Float = 0.004
        for i in m.v.indices {
            let q = V3(m.v[i].px, m.v[i].py, m.v[i].pz), n = V3(m.v[i].nx, m.v[i].ny, m.v[i].nz), y = d(q),
                g =
                    V3(
                        d(q + V3(e, 0, 0)) - d(q - V3(e, 0, 0)), d(q + V3(0, e, 0)) - d(q - V3(0, e, 0)),
                        d(q + V3(0, 0, e)) - d(q - V3(0, 0, e))) / (2 * e), w = simd_normalize(n - g * (n.y / max(1 + g.y, 0.2)))
            m.v[i].py = q.y + y - low
            (m.v[i].nx, m.v[i].ny, m.v[i].nz) = (w.x, w.y, w.z)
        }
        return m
    }
    static func tyre(_ k: Kind) -> Float { k == .scooter ? 0.12 : (k == .bus ? 0.30 : (k == .sport ? 0.24 : 0.205)) }
    /// wheel designs a kind can wear
    static func rims(_ k: Kind) -> [CarParts.Rim] {
        let r = Spec.all[k]!.wheelR, h = tyre(k) / 2
        func w(_ q: Float, _ d: [Int]) -> [CarParts.Rim] { d.map { CarParts.Rim(R: r, hw: h, rim: q, design: $0) } }
        switch k {
        case .hatch: return w(0.2125, [2, 0, 1])
        case .sedan: return w(0.236, [1, 4, 0])
        case .taxi: return w(0.236, [1, 0])
        case .police: return w(0.236, [0])
        case .van: return w(0.212, [3, 2])
        case .bus: return w(0.286, [3, 3])
        default: return w(0.262, [5])
        }
    }
    static func wheel(_ m: Mesh, _ c: V3, _ k: Kind, _ d: Int, _ l: Int, _ side: Float) {
        if k == .scooter { return Scooter.wheel(m, c, l) }
        if k == .bus { return BusCar.wheel(m, c, twin: c.z < -1 || d == 1, l, side: side) }
        let r = rims(k)
        CarParts.wheel(m, c, r[d % r.count], l, side: side)
    }
    static func shape(_ k: Kind, _ lod: Int, _ trace: Bool) -> Mesh {
        switch k {
        case .hatch: return HatchCar.build(lod, trace: trace)
        case .sedan, .taxi: return SaloonCar.build(lod, trace: trace, taxi: k == .taxi)
        case .van: return VanCar.build(lod, trace: trace)
        case .police: return PoliceCar.build(lod, trace: trace)
        case .bus: return BusCar.build(lod, trace: trace)
        case .sport: return SportCar.build(lod, trace: trace)
        case .scooter: return Scooter.build(lod)
        }
    }
    /// what shines. part 0 head and tail, 1 brakes, 2 left, 3 right; far away the lamps bloom instead of flickering
    static func lamp(_ k: Kind, _ part: Int, _ step: Int) -> Mesh {
        let m = lampParts(k, part, max(step - 1, 0))
        // brakes and indicators are dimmed through the tint of their node (9 by day), their halos are not
        if part > 0 && part < 4 {
            let halo = Swift.Set(m.idx[M.glowCard.rawValue])
            for i in m.v.indices {
                let f: Float = halo.contains(UInt32(i)) ? 4 : 1 / 9
                m.v[i].r *= f
                m.v[i].g *= f
                m.v[i].b *= f
                m.v[i].tint = 1
            }
        } else {
            if step == 0 {
                for i in Swift.Set(m.idx[M.head.rawValue]) {
                    m.v[Int(i)].r *= 0.22
                    m.v[Int(i)].g *= 0.22
                    m.v[Int(i)].b *= 0.22
                }
            }
            for i in Swift.Set(m.idx[M.tail.rawValue]) {
                m.v[Int(i)].r *= 0.07
                m.v[Int(i)].g *= 0.07
                m.v[Int(i)].b *= 0.07
            }
        }
        return m
    }
    private static func lampParts(_ k: Kind, _ part: Int, _ lod: Int) -> Mesh {
        switch k {
        case .hatch: return HatchCar.lights(part, lod)
        case .sedan, .taxi: return SaloonCar.lights(part, lod, taxi: k == .taxi)
        case .van: return VanCar.lights(part, lod)
        case .scooter: return Scooter.lights(part, lod)
        case .police: return PoliceCar.lights(part, lod)
        case .bus: return BusCar.lights(part, lod)
        case .sport: return SportCar.lights(part, lod)
        }
    }
    static func colour(_ c: Int) -> V3 { c >= 100 ? [V3(0.64, 0.64, 0.64), BusCar.white][c - 100] : Spec.paints[c] }
    func node(_ s: Set) -> Node {
        let n = Node(geometry: s.lods[0])
        n.soft = 0.10
        n.lods = Array(zip(s.dist, s.lods.dropFirst()))
        return n
    }
    func dress(_ n: Node, _ k: Kind, _ color: Int) {
        let s = bodies[k.rawValue * 2]!
        n.geometry = s.lods[0]
        n.soft = 0.10
        n.lods = Array(zip(s.dist, s.lods.dropFirst()))
        n.tint = CarModels.colour(color)
    }
    func wheel(_ k: Kind, _ trim: Int) -> Node { node(wheels[k.rawValue * 8 + trim % CarModels.rims(k).count] ?? wheels[k.rawValue * 8]!) }
    /// all wheels of a parked car in one piece; from close by the four single ones stand in, so the finest version is kept only once
    func four(_ k: Kind, _ trim: Int) -> Node {
        let n = node(fours[k.rawValue * 8 + trim % CarModels.rims(k).count] ?? fours[k.rawValue * 8]!)
        if k == .scooter { return n }
        let c = Node()
        c.seed = n.seed
        for p in CarModels.wheelPos(k) {
            let w = wheel(k, trim)
            w.simdPosition = p
            if p.x < 0 { w.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0)) * simd_quatf(angle: .pi, axis: V3(1, 0, 0)) }
            c.addChildNode(w)
        }
        n.close = (6, c)
        return n
    }
    /// the shining parts, hidden until they are switched on
    func lamp(_ k: Kind, _ part: Int) -> Node? {
        lamps[k.rawValue * 8 + part].map {
            let n = node($0)
            n.castsShadow = false
            n.isHidden = true
            n.tint = V3(1, 1, 1) * 9
            return n
        }
    }
    static func wheelPos(_ k: Kind) -> [V3] {
        let s = Spec.all[k]!
        if k == .scooter { return [V3(0, s.wheelR, s.base / 2), V3(0, s.wheelR, -s.base / 2)] }
        let x = s.W / 2 - tyre(k) / 2 - 0.022,
            (f, b) = k == .police ? PoliceCar.wheels : (s.base / 2 + (k == .bus ? 0.4 : 0.05), -s.base / 2)
        return [V3(x, s.wheelR, f), V3(-x, s.wheelR, f), V3(x, s.wheelR, b), V3(-x, s.wheelR, b)]
    }
}

final class Vehicle {
    static var counter = 0
    let id: Int, kind: Kind
    var spec: Spec { c.of.spec }
    private(set) var color: Int
    let node = Node(), shell = Node()
    var wheels: [Node] = [], brakeNode: Node?, beacons: [Node] = [], lampNode: Node?, turnNodes: [Node?] = [nil, nil], four: Node?,
        fork: Node?, legs: Node?, prop: Node?, beam: Node?, load: Node?, body: Node?, riders: Node?, trim = 0
    weak var swing: DoorSwing?
    var fold = V2(0, 0), calm = V2(0, 0), mirrors: [Node] = [], brushed = -1  // the outside mirrors, left and right, see Wings.swift
    var sweep: [WingStep] = [], swept: Float = 0
    /// everything about its movement, see Drive.swift; what is drawn lies between the last two steps
    var c: Chassis, old: Chassis, hands = Hands(), landed = false  // landed: stands on its wheels
    var pos: V2 {
        get { c.pos }
        set { c.pos = newValue }
    }
    var heading: Float {
        get { c.heading }
        set { c.heading = newValue }
    }
    var vel: V2 {
        get { c.vel }
        set { c.vel = newValue }
    }
    var yaw: Float {
        get { c.yaw }
        set { c.yaw = newValue }
    }
    var y: Float {
        get { c.mid }
        set { c.z = newValue + c.of.e * c.pitch }
    }
    var vy: Float {
        get { c.vz }
        set { c.vz = newValue }
    }
    // how far the front wheels are turned
    var steer: Float {
        get { c.bars }
        set {
            c.steer = newValue
            c.bars = newValue
        }
    }
    var skid: Float { c.skid }
    var lean: Float {
        get { c.lean }
        set { c.lean = newValue }
    }  // two wheels: to the left
    private(set) var spin: Float = 0  // turns of the front left wheel
    var airborne: Bool { c.air > 0.08 }
    var throttle: Float = 0, turn: Float = 0, hand = false  // inputs: throttle -1...1 (brake/reverse), turn -1...1 (right positive)
    var health: Float = 100, burning: Float = 0, dead = false, slot: Int? = nil, awake = false, served = false, gone = false
    var driver: Driver? = nil, siren = false, locked = false, mission = false, wasHit: Float = 0
    unowned let models: CarModels
    var fwd: V2 { headingVec(heading) }
    var speed: Float { simd_dot(vel, fwd) }
    var hl: Float { spec.L * 0.5 }
    var hw: Float { spec.W * 0.5 }

    init(_ k: Kind, _ c: Int, _ p: V2, _ h: Float, _ models: CarModels, parked: Bool = false) {
        Vehicle.counter += 1
        id = Vehicle.counter
        kind = k
        self.c = Chassis(Chassis.Frame.all[k]!)
        old = self.c
        color = k == .police ? 100 : (k == .bus ? 101 : c)
        self.models = models
        pos = p
        heading = h
        node.addChildNode(shell)
        // wheels, plate and dirt: always the same for a car parked in the same place
        var g = RNG(UInt64(bitPattern: Int64(Int(p.x * 8) &* 73856093 ^ Int(p.y * 8) &* 19349663 ^ c &* 83492791)))
        trim = g.i(12)
        shell.seed = g.f()
        if parked {
            models.dress(shell, k, color)
            let f = models.four(k, trim)
            f.tint = CarModels.colour(color)
            f.seed = shell.seed
            f.close?.1.children.forEach { $0.seed = shell.seed }
            shell.addChildNode(f)
            four = f
        } else {
            wake()
        }
        carry()
        for a in models.arms[k.rawValue] ?? [] {
            let n = models.node(a.bent[0]), h = Node()
            n.castsShadow = false
            h.castsShadow = false
            h.close = (kind == .bus ? 22 : 16, n)
            if kind == .police { h.simdScale = V3(1, 1, PoliceCar.squash) }
            shell.addChildNode(h)
            arms.append((h, n, a))
        }
        y = City.ground(p)
        place()
    }
    /// some scooters have a box behind the seat: the one from the restaurant (paint 3) always a delivery crate. One van in six carries a ladder, one in three the name of its owner; the sign of a taxi is lit while it is driven
    private func carry() {
        load?.removeFromParentNode()
        load = nil
        let pale = simd_reduce_add(CarModels.colour(color)) > 1, b: Int
        switch kind {
        case .van: b = trim % 6 == 1 ? 2 : trim % 3 == 2 && pale ? 3 + trim / 3 : -1
        case .taxi: b = awake ? 7 + trim % 2 : -1
        case .scooter: b = color == 3 || trim % 4 == 0 ? 0 : (trim % 4 < 3 ? 1 : -1)
        default: b = -1
        }
        if b >= 0 {
            let n = models.node(models.boxes[b])
            n.seed = shell.seed
            if kind == .taxi { n.castsShadow = false }
            shell.addChildNode(n)
            load = n
        }
    }
    func wake() {
        node.unpark()
        if awake { return }
        awake = true
        if kind == .scooter {
            let n = models.node(models.forks)
            n.simdPosition = CarModels.wheelPos(kind)[0]
            n.tint = CarModels.colour(color)
            n.seed = shell.seed
            shell.addChildNode(n)
            fork = n
            let g = models.node(models.legs)
            g.simdPosition = n.simdPosition
            g.tint = n.tint
            g.seed = shell.seed
            shell.addChildNode(g)
            legs = g
            let p = models.node(models.stands)
            p.simdPosition = Scooter.hinge
            p.seed = shell.seed
            shell.addChildNode(p)
            prop = p
            if let l = models.lamp(kind, 4) {
                n.addChildNode(l)
                beam = l
            }
        }
        models.dress(shell, kind, color)
        hang()
        four?.removeFromParentNode()
        four = nil
        for p in CarModels.wheelPos(kind) {
            let n = models.wheel(kind, kind == .bus ? (p.z < 0 ? 1 : 0) : trim), hub = Node()
            n.seed = shell.seed
            hub.simdPosition = p
            hub.addChildNode(n)
            if p.x < 0 { n.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0)) }
            (kind == .scooter ? shell : node).addChildNode(hub)
            wheels.append(hub)
        }
        func add(_ i: Int) -> Node? {
            let n = models.lamp(kind, i)
            if let n { shell.addChildNode(n) }
            return n
        }
        lampNode = add(0)
        brakeNode = add(1)
        turnNodes = [add(2), add(3)]
        if kind == .taxi { carry() }
        if kind == .police {
            for s in models.beacons {
                let n = models.node(s)
                n.castsShadow = false
                n.isHidden = true
                shell.addChildNode(n)
                beacons.append(n)
            }
        }
        if kind == .bus {
            let h = Node(), b = BusCab.node()
            h.close = (60, b)
            shell.addChildNode(h)
            rim = b
            let n = models.node(models.display)
            n.castsShadow = false
            n.isHidden = true
            shell.addChildNode(n)
            beacons.append(n)
            board(id)
        }
    }
    /// fills the bus with passengers. They get on with its own driver and stay when the player takes the wheel, until nobody can see them leave
    private func board(_ n: Int) {
        riders?.removeFromParentNode()
        let r = Rider.load(n, models)
        r.isHidden = true
        shell.addChildNode(r)
        riders = r
    }
    private(set) var rim: Node?
    fileprivate(set) var unseen = false
    private var aboard = false
    static var guests: Bool?  // pictures only: full or empty with the player at the wheel
    /// lamps on at night when someone drives; indicators blink before and during a turn
    func shine(_ night: Bool, _ time: Float) {
        if dead { smoulder() }
        let on = !dead && night && (driver != nil || manned)
        lampNode?.isHidden = !on
        beam?.isHidden = !on
        let sits = !dead && (driver != nil && !away || manned)
        if sits && body == nil, let at = CarDriver.seats[kind] {
            let n = models.node(models.drivers[CarDriver.place(kind) * CarDriver.looks + (manned ? 1 : trim % 2)])
            n.simdPosition = at
            n.shelter = 1
            let duty = !manned && (kind == .police || kind == .bus)
            n.tint = manned ? CarDriver.hers : duty ? CarDriver.uniform : CarDriver.clothes[(trim * 5 + color) % 8]
            n.castsShadow = false
            if duty {
                let b = models.node(models.badges[trim % 2])
                b.castsShadow = false
                n.addChildNode(b)
            }
            shell.addChildNode(n)
            body = n
        }
        body?.isHidden = !sits
        if driver != nil { aboard = true } else if unseen { aboard = false }
        riders?.isHidden = dead || !(manned ? Vehicle.guests ?? aboard : aboard)
        let f = kind == .bus ? (sits ? 0 : -1) : flash(time)
        for (i, b) in beacons.enumerated() {
            b.isHidden = f != i
            b.tint = CarParts.one * (kind == .bus ? (night ? 0.30 : 1.0) : (night ? 1.1 : 2.8))
        }
        let
            bend =
                driver?.cruise != nil || dead || !(driver != nil || manned)
                ? 0 : (abs(steer) > 0.13 && speed > 0.3 && speed < 11 ? (steer > 0 ? 2 : 1) : 0), want = cue > 0 && !dead ? cue : bend
        if want != 0 {
            blinkSide = want
            blinkFor = 0.9
        } else {
            blinkFor -= 1 / 60
        }
        let lit = blinkFor > 0 && (time * 1.45).truncatingRemainder(dividingBy: 1) < 0.5
        // by night the eye is wide open: full strength would burn out to white
        for i in 0..<2 {
            turnNodes[i]?.isHidden = !(lit && !dead && (blinkSide == i + 1 || blinkSide == 3))
            turnNodes[i]?.tint = CarParts.one * (night ? 1.6 : 9)
        }
        brakeNode?.tint = CarParts.one * (night ? 3.6 : 9)
        if kind == .taxi, !dead {
            load?.isHidden = driver == nil && !manned
            load?.tint = CarParts.one * (night ? 0.42 : 0.9)
        }
    }
    /// who rides it, if it has two wheels; which bicycle it is; lying on its side
    var rider: Cyclists.Rider? = nil, bike = -1, away = false  // away: whoever drives it is at work outside
    var pickup: (q: simd_quatf, p: V3, front: V3, rear: V3, t: Float)?
    var fallen: Bool {
        get { c.fallen }
        set { c.fallen = newValue }
    }
    var cue = 0, stopLamp = false
    var blinking: Bool { blinkFor > 0 }
    /// the player sits in it. `holding`: whoever drives keeps a foot on the brake, waiting at a light or in a queue
    var manned = false {
        didSet {
            if manned != oldValue {
                body?.removeFromParentNode()
                body = nil
            }
        }
    }
    var holding = false, tucked: Float = 0
    private(set) var shownBars: Float = 0, pace: Float = 0
    private var blinkSide = 0, blinkFor: Float = 0, shown = SIMD4<Float>(repeating: 0)
    private var arms: [(Node, Node, CarModels.Arm)] = [], round: Float = -1
    /// wipers of whoever drives: without a break in heavy rain, now and then in light rain, and always back to rest at the end
    func wipe(_ rain: Float, _ dt: Float) {
        let on = rain > 0.06 && !dead && (driver != nil || manned)
        if arms.isEmpty || !on && round < 0 { return }
        let rest = 2.2 * max(0, 1 - rain / 0.5)
        round = max(round, 0) + dt / 1.25
        if round >= 1 && !on {
            round = -1
        } else if round >= 1 + rest {
            round -= 1 + rest
            if round > 1 { round = 0 }
        }
        let t = 0.5 - 0.5 * cos(2 * .pi * clampf(round, 0, 1)), k = Float(CarModels.bends - 1), i = Int((t * k).rounded())
        shell.sweep = round < 0 ? 0 : 2 + round
        for (_, n, a) in arms {
            n.geometry = a.bent[i].lods[0]
            n.lods = [(a.bent[i].dist[0], a.bent[i].lods[1])]
            let q = simd_quatf(angle: -(t - Float(i) / k) * a.sweep, axis: a.axis)
            n.simdOrientation = q
            n.simdPosition = a.at - q.act(a.at)
        }
    }
    /// a new colour on everything that is painted
    func repaint(_ c: Int) {
        color = c
        let t = CarModels.colour(c)
        shell.tint = t
        for n in mirrors { n.tint = t }
        fork?.tint = t
        legs?.tint = t
        four?.tint = t
        if kind == .van {
            carry()
            load?.damage = shell.damage
        }
    }
    /// at the garage: any paint of the town that is plainly not the one it wears
    func respray(_ r: inout RNG) {
        func eye(_ c: V3) -> V3 { V3(c.x.squareRoot(), c.y.squareRoot(), c.z.squareRoot()) }
        let now = eye(shell.tint), all = Spec.paints.indices.filter { simd_distance(eye(Spec.paints[$0]), now) > 0.22 }
        repaint(all[r.i(all.count)])
    }
    /// the mist that wheels throw up on a wet road
    func spray(_ s: Scene, _ wet: Float) {
        func r(_ a: Float) -> Float { Float.random(in: -a...a) }
        let k = min(speed / 14, 1), side: Float = kind == .scooter ? 0 : (Bool.random() ? hw - 0.15 : 0.15 - hw)
        s.parts.append(
            Particle(
                p: v3(pos - fwd * (0.35 - c.of.wheels.last!.y) + perp(fwd) * side, y + 0.16),
                v: v3(vel * 0.62 + V2(r(0.5), r(0.5)), 0.5 + 1.1 * k + r(0.3)), col: V3(0.80, 0.82, 0.85), alpha: 0.055 * k * wet,
                size: 0.10, grow: 5.5, life: 0.60 + r(0.2), type: 0, g: 1.6, drag: 1.5))
    }
    private var ruined = 0  // 1: waiting for its burnt shape, 2: wearing it
    /// puts on the burnt shape as soon as it is made; the rims rest on the ground whichever way they stand
    private func smoulder() {
        if ruined == 1, let r = models.ruin(kind) {
            ruined = 2
            shell.geometry = r.body.lods[0]
            shell.lods = Array(zip(r.body.dist, r.body.lods.dropFirst()))
            shell.override = nil
            shell.tint = V3(0.060, 0.034, 0.022)
            shell.seed = 2 + shell.seed - floor(shell.seed)
            for (i, w) in wheels.enumerated() {
                for n in w.children {
                    n.geometry = r.wheels[i > 1 ? r.wheels.count - 1 : 0].lods[0]
                    n.lods = []
                    n.override = nil
                    n.tint = shell.tint
                    n.seed = shell.seed
                }
            }
            // the lettering has burnt off, the ladder has not
            if kind == .van, let l = load {
                let s = models.boxes[2]
                l.isHidden = trim % 6 != 1 && !VanCar.trades[trim / 3].rack
                l.geometry = s.lods[0]
                l.lods = Array(zip(s.dist, s.lods.dropFirst()))
                l.simdPosition = V3(0, -CarModels.drop(kind), 0)
            }
        }
        if ruined == 2 {
            let d = V3(0, -CarModels.drop(kind), 0)
            for w in wheels {
                let p = w.simdOrientation.inverse.act(d)
                for n in w.children { n.simdPosition = p }
            }
        }
    }
    /// burnt out: a black shell without glass, the seats and wheels burnt with it; kinds with a finely made body change to a shape of their own once it is ready. The others change to their coarse body, which brings its own wheels
    func wreck() {
        node.unpark()
        hang()
        let t = V3(0.0070, 0.0063, 0.0057), open = shell.lods.count > 2
        if open {
            shell.geometry = shell.lods[1].1
            shell.lods = Array(shell.lods.dropFirst(2))
            for w in wheels {
                for n in w.children {
                    n.override = .flat
                    n.tint = t
                }
            }
        } else {
            shell.geometry = shell.geometry?.trace ?? shell.geometry
            shell.lods = []
        }
        shell.override = .flat
        shell.tint = t
        for n in beacons + arms.map(\.0) + (open ? [] : wheels) + [brakeNode, fork, legs, prop, beam, body, rim] { n?.isHidden = true }
        load?.override = .flat
        load?.tint = t
        if kind == .taxi { load?.isHidden = true }
        if open {
            ruined = 1
            _ = models.ruin(kind)
        }
    }
    /// pictures only: pick a trim
    func restyle(_ n: Int) {
        trim = n % 12
        shell.seed = Float(n) * 0.0831
        carry()
        if kind == .bus && awake { board(n) }
        for w in wheels {
            w.children.forEach { $0.removeFromParentNode() }
            let k = models.wheel(kind, kind == .bus ? (w.simdPosition.z < 0 ? 1 : 0) : trim)
            if w.simdPosition.x < 0 { k.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0)) }
            w.addChildNode(k)
        }
    }
    func place() {
        old = c
        show(1)
    }
    func land(_ city: City, _ wet: Float) {
        let level = y
        c.settle { city.under($0, wet, y: level) }
        landed = true
        place()
    }
    /// puts body and wheels where they are between the last step but one (0) and the last (1)
    func show(_ k: Float) {
        let s = k < 1 ? Chassis.between(old, c, k) : c
        node.simdPosition = v3(s.pos, s.mid)
        node.simdOrientation =
            simd_quatf(angle: s.heading, axis: V3(0, 1, 0)) * simd_quatf(angle: -s.pitch, axis: V3(1, 0, 0))
            * simd_quatf(angle: s.roll, axis: V3(0, 0, 1))
        if kind == .scooter {
            shell.simdPosition = V3(0, s.of.lift(s.lean), 0)
            shell.simdOrientation = simd_quatf(angle: -s.lean, axis: V3(0, 0, 1))
            let b = s.bars + s.jolt.x
            fork?.simdOrientation = Scooter.turned(b)
            legs?.simdOrientation = Scooter.turned(b)
            shownBars = b
            pace = c.pace
        }
        // the front wheel of a leaning bike stands at another angle than the rest once it is turned, and so at another height
        var tuck: Float = 0
        if kind == .scooter && !s.fallen && abs(s.lean) + abs(s.bars) > 0.05 {
            let a = asin(clampf(abs((node.simdOrientation * shell.simdOrientation * Scooter.turned(s.bars)).act(V3(1, 0, 0)).y), 0, 1)),
                R = s.of.spec.wheelR
            tuck = s.of.lift(a) + R * cos(a) - s.of.lift(s.lean) - R * cos(s.lean)
        }
        spin = s.spin.x
        for (i, w) in wheels.enumerated() {
            let a = s.of.wheels[i]
            w.simdPosition = V3(-a.x, s.of.spec.wheelR + (s.travel[i] + (a.y > 0 ? tuck : 0)) / max(cos(s.lean), 0.5), a.y)
            if a.y > 0, let g = legs {
                let up = w.simdPosition.y - Scooter.R
                w.simdPosition = Scooter.axle + Scooter.head * (up / Scooter.head.y)
                g.simdPosition = w.simdPosition
            }
            let q =
                kind == .scooter && a.y > 0
                ? Scooter.turned(s.bars + s.jolt.x) : simd_quatf(angle: a.y > 0 ? -s.bars : 0, axis: V3(0, 1, 0))
            w.simdOrientation = q * simd_quatf(angle: s.spin[i], axis: V3(1, 0, 0))
            // for the blur a fast wheel turns only as far as its edge still moves along itself: the straight line between two places far apart on a circle would smear the tyre over what stands around it
            let d = s.spin[i] - shown[i]
            shown[i] = s.spin[i]
            w.was = abs(d) > 0.2 ? simd_quatf(angle: d - (d > 0 ? 0.2 : -0.2), axis: V3(1, 0, 0)) : nil
        }
        if kind == .scooter {
            if s.fallen {
                pickup = nil
                lieDown(s)
            } else if let from = pickup {
                let u = smooth(0, 0.4, max(0, from.t - (1 - k) * Chassis.h))
                shell.simdOrientation = simd_slerp(from.q, shell.simdOrientation, u)
                shell.simdPosition = mix3(from.p, shell.simdPosition, u)
                wheels[0].simdPosition = mix3(from.front, wheels[0].simdPosition, u)
                wheels[1].simdPosition = mix3(from.rear, wheels[1].simdPosition, u)
                legs?.simdPosition = wheels[0].simdPosition
                if u >= 1 { pickup = nil }
            }
        }
        if let p = prop { p.simdOrientation = simd_slerp(simd_quatf(angle: 0, axis: V3(0, 1, 0)), Scooter.folded, smooth(0, 1, tucked)) }
        brakeNode?.isHidden =
            dead || !(driver != nil || manned)
            || (driver?.cruise != nil ? !stopLamp : !(throttle < 0 && speed > 0.5 || hand || holding && driver != nil))
    }
    /// three circles along the body
    var circles: [(Float, Float)] {
        if kind == .scooter { return [(0.45, 0.34), (-0.45, 0.34)] }
        if kind == .bus { return [(4.5, 1.25), (2.25, 1.25), (0, 1.25), (-2.25, 1.25), (-4.5, 1.25)] }
        let o: Float = hl - hw * 0.9, r: Float = hw * 0.92
        return [(o, r), (Float(0), hw), (-o, r)]
    }

    /// how far the front wheels turn at this speed; `turn` is a share of it
    var lock: Float { c.lock(speed) }
    /// one step of 1/120 s. Returns impact speed against the static world
    func step(_ city: City, _ wet: Float) -> Float {
        let level = y
        if !landed {
            landed = true
            c.settle { city.under($0, wet, y: level) }
        }
        old = c
        let v = speed
        c.crew = manned || driver != nil
        c.own = manned && driver == nil
        if manned && driver == nil {
            hands.shape(throttle, turn, v, c.of.ride, Chassis.h, two: kind == .scooter)
            c.step(hands.foot, hands.wheel * lock, hand) { city.under($0, wet, y: level) }
        } else {
            hands.foot = 0
            hands.wheel = 0
            let w = turn * lock
            c.step(throttle, c.steer + clampf(w - c.steer, -3.5 * Chassis.h, 3.5 * Chassis.h), hand) { city.under($0, wet, y: level) }
        }
        if kind == .scooter { pickup?.t += Chassis.h }
        if prop != nil {
            let to: Float = manned || driver != nil || c.fallen ? 1 : 0
            tucked += clampf(to - tucked, -3.6 * Chassis.h, 3.6 * Chassis.h)
        }
        return c.meet(city, old)
    }

    /// how much of the way from the player's head to the eye is free of vehicles, 0...1. Cars that drive past do not push the eye about, what is as tall as a wall always does
    static func sight(_ a: V3, _ b: V3, _ all: [Vehicle]) -> Float {
        var best: Float = 1
        for v in all where v.kind != .scooter && dist(v.pos, V2(a.x, a.z)) < v.hl + 9 {
            let tall = v.kind == .bus || v.kind == .van
            if !tall && len(v.vel) > 2 { continue }
            let f = v.fwd, r = perp(f), h = V3(v.hw, v.spec.H * 0.5, v.hl), m = v3(v.pos, v.y + h.y)
            func own(_ q: V3) -> V3 {
                let d = q - m
                return V3(simd_dot(V2(d.x, d.z), r), d.y, simd_dot(V2(d.x, d.z), f))
            }
            let p = own(a), d = own(b) - p, pad = clampf((abs(p) - h).max() - 0.02, 0, 0.26), w = h + V3(pad, pad, pad)
            var t0: Float = 0, t1: Float = 1
            for i in 0..<3 {
                if abs(d[i]) < 1e-5 {
                    if abs(p[i]) > w[i] { t1 = -1 }
                    continue
                }
                let u = (-w[i] - p[i]) / d[i], k = (w[i] - p[i]) / d[i]
                t0 = max(t0, min(u, k))
                t1 = min(t1, max(u, k))
            }
            if t0 <= t1 { best = min(best, t0) }
        }
        return best
    }
    /// how high an eye has to be here to pass over the vehicles; round them it falls off like a bank of earth, so that nothing jumps
    static func crest(_ q: V3, _ all: [Vehicle]) -> Float {
        all.reduce(-1e4) { y, v in
            if v.kind == .scooter { return y }
            let d = V2(q.x, q.z) - v.pos, o = max(abs(simd_dot(d, perp(v.fwd))) - v.hw, abs(simd_dot(d, v.fwd)) - v.hl) - 0.35
            return o > 6 ? y : max(y, v.y + v.spec.H + 0.6 - max(o, 0) * 0.7)
        }
    }
    func corners() -> [V2] {
        let f = fwd * hl, r = perp(fwd) * hw
        return [pos + f + r, pos + f - r, pos - f - r, pos - f + r]
    }
    func contains(_ p: V2, _ pad: Float = 0) -> Bool {
        let d = p - pos
        return abs(simd_dot(d, fwd)) < hl + pad && abs(simd_dot(d, perp(fwd))) < hw + pad
    }
}

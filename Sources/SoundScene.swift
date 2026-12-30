import Foundation
import simd

/// Listens to the street for the synthesiser: what stands and moves round the player, how far away, behind which houses, on what ground, in what weather.
/// Runs once per picture on the game's side and hands the mixer one `Frame`, up to 40 lasting sources and the short sounds that begin now.
final class SoundScene {
    unowned let g: Game, a: Audio, mx: Mixer
    var ear = V2(0, 0), vel = V2(0, 0), yaw: Float = 0, front = V2(0, 0), t: Float = 0, rng = RNG(19571), calm: Float = 0
    /// the town as a listener knows it: 40 m squares with trees, covers in the roadway, gratings round trees
    private(set) var trees: [Int: [V2]] = [:]
    private var covers: [Int: [V2]] = [:], grates: [Int: [V2]] = [:], pools: [Int: [V2]] = [:], mouths: [Int: [V2]] = [:]
    /// the hum of the place, see `SceneCity`; the sounds of single spots, see `ScenePlaces`
    var bed = CityBed(), here = CityBed.Spot(), reelT: Float = 0, sources: [SpotSource] = [], findT: Float = 0,
        alarms: [(v: Vehicle, end: Float)] = [], cranks: [Int: Float] = [:], pealT: [Int: Float] = [:], pealH: Float?, terrace: (V2, Int)?,
        stormT: Float = 20, storms = 0, flock: Float = 0
    init(_ g: Game, _ a: Audio) {
        self.g = g
        self.a = a
        mx = a.mixer
        ear = V2(g.camPos.x, g.camPos.z)
        guard City.town == nil else { return }
        let c = g.city, tr = Set(c.mTree)
        for (_, _, l) in c.world.cells {
            for q in l {
                let p = V2(q.p.x, q.p.z)
                if tr.contains(q.model) {
                    trees[City.key(p, 40), default: []].append(p)
                } else if q.model == c.mHole {
                    covers[City.key(p, 40), default: []].append(p)
                } else if q.model == c.mGrate {
                    grates[City.key(p, 40), default: []].append(p)
                } else if q.model == c.mFountain {
                    pools[City.key(p, 40), default: []].append(p)
                } else if q.model == c.mMetro {
                    mouths[City.key(p, 40), default: []].append(p)
                }
            }
        }
    }
    func near(_ kind: TownSenses.Kind, _ p: V2, _ r: Float) -> [V2] {
        if let town = City.town { return TownSenses.near(town, kind, p, r) }
        let d: [Int: [V2]]
        switch kind {
        case .tree: d = trees
        case .cover: d = covers
        case .grate: d = grates
        case .pool: d = pools
        case .mouth: d = mouths
        default: return []
        }
        var o: [V2] = []
        let n = Int(ceil(r / 40)), k = City.key(p, 40)
        for x in -n...n {
            for y in -n...n { for q in d[k + x * 20000 + y] ?? [] where simd_distance_squared(q, p) < r * r { o.append(q) } }
        }
        return o
    }

    // MARK: sight
    /// How far something is hidden behind houses, 0...1, from three lines of sight that are looked at in turn.
    private struct Veil {
        var b = SIMD3<Float>(0, 0, 0), k = 0, t: Float = 0, on = false
        var v: Float { b.sum() / 3 }
    }
    private var veils: [Int: Veil] = [:], rays = 0
    func veil(_ id: Int, _ p: V2) -> Float {
        let d = p - ear, L = len(d)
        if L < 5 { return 0 }
        var v = veils[id] ?? Veil()
        if (v.on && t < v.t) || rays <= 0 { return v.v }
        let k = v.on ? v.k : 1, q = p + perp(d / L) * Float(k - 1) * 3, r: Float = g.city.raycast(ear, q) < 0.985 ? 1 : 0
        rays -= 1
        if v.on {
            v.b[k] = r
        } else {
            v.b = SIMD3(repeating: r)
            v.on = true
        }
        v.k = (k + 1) % 3
        v.t = t + 0.16
        veils[id] = v
        return v.v
    }
    /// one look, for a short sound
    func hidden(_ p: V2) -> Float {
        if rays <= 0 || dist(p, ear) < 5 { return 0 }
        rays -= 1
        return g.city.raycast(ear, p) < 0.985 ? 1 : 0
    }
    /// the room round the ear, from twelve lines of sight, two looked at per picture
    private(set) var look = [Float](repeating: 60, count: 12), lk = 0,
        room = Room(rt: 1.3, level: 0.1, damp: 0.45, wall: SIMD4(20, 20, 60, 60))
    private(set) var open: Float = 0.3, width: Float = 25
    private func probe() {
        for _ in 0..<2 {
            let h = Float(lk) / 12 * 2 * .pi
            look[lk] = g.city.raycast(ear, ear + headingVec(h) * 60) * 60
            lk = (lk + 1) % 12
        }
        var W: Float = 120, far = 0
        for i in 0..<6 { W = min(W, look[i] + look[i + 6]) }
        for x in look where x > 58 { far += 1 }
        let O = Float(far) / 12, shut = smooth(0.09, 0, O) * smooth(34, 22, look.max()!)
        open = O
        width = W
        // narrow street, boulevard, square; a yard; a quay
        var rt = mix(1.7, 1.35, smooth(11, 24, W)), lv = mix(0.30, 0.15, smooth(10, 26, W))
        rt = mix(rt, 1.1, smooth(38, 70, W))
        lv = mix(lv, 0.085, smooth(38, 70, W))
        rt = mix(rt, 1.9, shut)
        lv = mix(lv, 0.36, shut)
        let q = smooth(0.45, 0.72, O)
        rt = mix(rt, 0.7, q)
        lv = mix(lv, 0.045, q)
        // left lies at a larger angle than right
        room.rt = rt
        room.level = lv
        room.damp = 0.42 + 0.12 * q
        let f = yaw / (2 * .pi) * 12
        func at(_ k: Float) -> Float { look[((Int((f + k).rounded()) % 12) + 12) % 12] }
        room.wall = SIMD4(at(3), at(-3), at(0), at(6))
    }

    // MARK: short sounds
    /// starts one of the stored sounds; level in dB(A) at one metre
    func play(
        _ s: Snd, _ sub: Int, _ p: V2?, _ dB: Float, echo: Float = 0.3, wall: Float = 0, cls: Int32 = 3, wait: Float = 0, rate: Float = 1,
        dull: Float = 20000, occ: Float? = nil, pressed hard: Bool = false, v: V2 = .zero, stun: Bool = false
    ) {
        let d = p.map { dist($0, ear) } ?? 1
        guard let c = a.bank.pick(s, sub, away: d) else { return }
        if record { notePick(c) }
        let L = (hard ? pressed(dB) : loud(dB)) * mx.volume.gain(s)
        if p != nil && L * Space.fall(d) < 0.00012 { return }
        if record {
            let q = 93 + 20 * log10f(L * (p == nil ? 1 : Space.fall(d)))
            var e = heard["\(s)"] ?? (0, 0)
            e.0 += 1
            e.1 = max(e.1, q)
            heard["\(s)"] = e
        }
        let vary = db(rng.r(-1.5, 1.5)), away = occ ?? p.map { hidden($0) } ?? 0, late = wait + (p == nil ? 0 : d / 343)
        func add(_ c: Snip) {
            let turn = c.sway < 0 ? SoundScene.sway(s) : c.sway
            mx.add(
                Hit(
                    clip: c.p, n: c.n, rate: c.rate * rate * rng.r(1 - turn, 1 + turn), gain: c.gain * L * vary, placed: p != nil,
                    p: p ?? .zero, occ: away, dull: dull, echo: echo, wall: wall, cls: cls, wait: late, level: L * vary, v: v,
                    life: cls > 2 && SoundScene.alive.contains(s), brief: SoundScene.abrupt.contains(s), lead: c.lead, stun: stun))
        }
        add(c)
        // a recording may be built from layers, each drawn on its own: soles and heels, sheet metal and glass
        if a.bank.isDeep(s, sub) { for k in 1..<SoundPack.layers { if let c = a.bank.pick(s, sub, layer: k, away: d) { add(c) } } }
        asked += 1
    }
    /// how much the pitch changes from one time to the next: things a little, voices less, bells and horns not at all
    private static func sway(_ s: Snd) -> Float {
        switch s {
        case .bell, .chime, .horn, .signal, .bikebell: return 0
        case .man, .woman, .laugh, .shout, .gasp, .scream, .pain, .effort, .breath, .order: return 0.015
        default: return 0.03
        }
    }
    /// what is close and alive, and comes forward (see `Balance`)
    private static let alive: Set<Snd> = [
        .step, .run, .splash, .cloth, .man, .woman, .laugh, .cup, .spoon, .glass, .cutlery, .chair, .coo, .wings, .chirp, .note, .shopdoor,
        .chime, .breath, .bikebell
    ]
    /// loud and short: the volume of the town does not follow them, whoever makes them
    private static let abrupt: Set<Snd> = [
        .horn, .crash, .shards, .debris, .scrape, .crunch, .body, .prop, .fall, .shot, .boom, .punch, .shout, .hole, .kerb,
        .impact, .flyby, .scream, .gasp, .pain, .order, .bikebell, .bikebrake
    ]
    /// for tests: which recording sounded when
    private(set) var picks: [(clip: UnsafePointer<Int16>, t: Float)] = []
    private func notePick(_ c: Snip) { picks.append((c.p, t)) }
    /// two bodies that meet; h: speed in metres a second. Twice the speed: about eight decibels more, longer and brighter.
    func crash(at p: V2, _ h: Float, glass: Bool = true, wall: Bool = false) {
        if h < 1.2 { return }
        let L = 84 + 26 * log10f(max(h, 1.5) / 4), k = h < 4.5 ? 0 : (h < 9 ? 1 : (h < 18 ? 2 : 3))
        play(.crash, k, p, min(L, 114), echo: 0.7, wall: 0.5, cls: 1, pressed: true)
        if wall {
            play(.crunch, 0, p, min(L, 114) - 6, cls: 1, wait: 0.01, pressed: true)
        } else if h > 5 {
            play(.scrape, 0, p, min(L, 114) - 13, cls: 1, wait: 0.03, pressed: true)
        }
        if h > 9 && glass { play(.shards, 0, p, min(L, 114) - 8, cls: 1, wait: 0.02, pressed: true) }
        if h > 6 { play(.debris, 0, p, L - 16, cls: 2, wait: rng.r(0.15, 0.4)) }
    }
    /// A pistol. From two streets away it is another sound, not a quieter one.
    func shot(at p: V2) {
        play(.shot, dist(p, ear) > 60 ? 1 : 0, p, 112, echo: 1, wall: 1, cls: 1, pressed: true, stun: true)
        play(.casing, 0, p, 58, cls: 3, wait: rng.r(0.45, 0.6))
        fightT = t
    }
    /// what a bullet hits: 0 stone, 1 glass, 2 sheet metal, 3 earth or wood
    func bullet(_ k: Int, at p: V2) { play(.impact, k, p, [Float(86), 84, 90, 74][k], echo: 0.6, wall: 0.3, cls: 1, pressed: true) }
    /// the trigger of an empty pistol
    func empty() { play(.empty, 0, front, 56, echo: 0.1, cls: 2) }
    /// a cry of pain or fear, in the right voice
    func cry(_ p: Ped) {
        let k = SoundScene.woman(p) ? 1 : 0, s: Snd = a.bank.isRecorded(.pain, k) ? .pain : .shout
        play(s, k, p.pos, 84, rate: SoundScene.voice(p).2)
    }
    /// Somebody is frightened, much: 0 to 1. Only with recordings, and never a whole street at once.
    func fright(_ p: Ped, _ much: Float) {
        if t < gaspT || dist(p.pos, ear) > 45 { return }
        let k = SoundScene.woman(p) ? 1 : 0
        gaspT = t + rng.r(0.12, 0.5)
        play(
            much > 0.6 && rng.chance(0.4) ? .scream : .gasp, k, p.pos, much > 0.6 ? 90 : 76, echo: 0.6, wait: rng.r(0, 0.15),
            rate: SoundScene.voice(p).2)
    }
    private var gaspT: Float = 0
    /// the last shot or blow; while there is a fight the volume holds still
    var fightT: Float = -99
    /// true while a scene of the story is told: the volume no longer follows the place
    var telling = false

    /// somebody falls to the ground
    func thud(at p: V2, _ h: Float) {
        let known = mx.bank?.pick(.thud, 0) != nil
        play(known ? .thud : .land, 0, p, 68 + 20 * log10f(max(h, 1.5) / 4), echo: 0.4, cls: 2, pressed: true)
    }
    func body(at p: V2, _ h: Float) { play(.body, 0, p, 80 + 20 * log10f(max(h, 2) / 6), cls: 1, pressed: true) }
    func knock(_ kind: Int, at p: V2, _ h: Float) {
        play(.prop, kind == 9 ? 2 : kind, p, 76 + 20 * log10f(max(h, 1) / 5), echo: 0.4, cls: 2, pressed: true)
    }
    func land(_ kind: Int, at p: V2, _ h: Float) {
        play(.fall, kind == 9 ? 2 : kind, p, 66 + 20 * log10f(max(h, 1) / 3), echo: 0.4, cls: 3)
    }
    func horn(at p: V2, own: Bool) {
        let v = own ? g.player.vehicle : g.vehicles.min { dist($0.pos, p) < dist($1.pos, p) }
        if let v, v.bike >= 0 { return }
        let k = v?.kind == .scooter ? 8 : (v?.kind == .bus ? 7 : (v?.id ?? 0) % 7)
        play(
            .horn, k * 2 + (own ? 1 : rng.i(2)), p, own ? 96 : 98, echo: 0.8, wall: 0.8, cls: own ? 2 : 3,
            rate: 1 + Float((v?.id ?? 0) % 9 - 4) * 0.006, pressed: true)
    }
    /// whoever was bumped into says a few words about it, in the voice they talk with
    func grumble(_ p: Ped) {
        let (s, k, pitch) = SoundScene.voice(p)
        play(s, k, p.pos, 72, echo: 0.35, rate: pitch)
        note("grumble")
    }
    /// somebody opens a shop door; some shops have a bell over it, always the same ones
    func enter(_ p: V2) {
        play(.shopdoor, 0, p, 61, echo: 0.4)
        if SoundScene.hash(p, 0) / 4 % 5 < 2 { play(.chime, 0, p, 57, echo: 0.4, dull: 9000) }
        shopT = max(shopT, rng.r(45, 140))
        note("door")
    }
    /// Use a fixed take so opening a door never advances the street sound sequence.
    func shopBell(_ s: ShopFloor) {
        let p = s.world(V2(s.x, s.plane))
        func strike(_ sound: Snd, _ level: Float) {
            guard let c = a.bank.all(sound).first else { return }
            let gain = loud(level)
            mx.add(
                Hit(
                    clip: c.p, n: c.n, rate: c.rate, gain: c.gain * gain, placed: true, p: p, echo: 0.4, level: gain, life: true,
                    lead: c.lead))
        }
        strike(.shopdoor, 61)
        if s.bell { strike(.chime, 57) }
    }

    /// a pigeon takes off
    func wings(_ p: V2) { play(.wings, 0, p, 63, cls: 3) }

    // MARK: vehicles
    private struct Drive {
        var gear = 0, rpm: Float = 800, load: Float = 0, shift: Float = 0, v0: Float = 0, stand: Float = 0, seen: Float = 0, on = false,
            fast = false, blink = false, road = true, y: Float = 0, airborne = false, slot = false, wail: Float = 0
    }
    private var drives: [Int: Drive] = [:]
    static func motor(_ v: Vehicle) -> Int {
        let k = v.kind.rawValue, h = (v.trim * 5 + v.color * 3) % 10
        if v.kind == .bus { return h % 3 == 0 ? 9 : 6 }
        return (v.kind == .hatch || v.kind == .sedan || v.kind == .taxi) && h < 2 ? 8 : k
    }
    /// a belt gearbox: the hand chooses the turns, the belt finds the ratio to the speed. Full gas holds the engine high while the scooter catches up, cruising it hums, with the gas closed it drops and holds back; below walking pace the clutch slips, then lets go
    static func belt(_ v: Float, _ th: Float) -> Float {
        if v < 0.6 && th < 0.1 { return 1800 }
        let bite = th > 0.1 ? 2900 + 2700 * min(1, th) : 1900
        return min(8300, clampf(mix(4100, 7700, min(1, th).squareRoot() * 0.35 + min(1, th) * 0.65), v * 255, max(v * 640, bite)))
    }
    private func shiftless(_ d: inout Drive, _ v: Float, _ th: Float, _ dt: Float) {
        let want = SoundScene.belt(v, th)
        d.rpm += (want - d.rpm) * (1 - expf(-dt / (want > d.rpm ? 0.15 : 0.26)))
    }
    /// what an automatic hand on the gear lever makes of speed and throttle
    private func turn(_ d: inout Drive, _ k: Int, _ v: Vehicle, _ dt: Float) {
        // rolling along takes work too
        let s = abs(v.speed), foot = max(0, v.speed < -0.5 ? -v.throttle : v.throttle),
            pull = max(foot, (v.throttle < -0.05 || k == 7 && v.manned && v.throttle < 0.02) && v.speed > 0 ? 0 : SoundScene.roll(s))
        d.load += (pull * (d.shift > 0 ? 0.1 : 1) - d.load) * (1 - expf(-dt / 0.12))
        if k > 7 {
            d.rpm = 0
            return
        }
        if k == 7 {
            shiftless(&d, s, pull, dt)
            return
        }
        let r = SoundScene.ratio[k], I = SoundScene.idle[k]
        d.gear = min(d.gear, r.count - 1)
        d.shift -= dt
        if d.shift <= -0.35 {
            let now = s * r[d.gear], up = mix(SoundScene.low[k], SoundScene.high[k], d.load * d.load)
            if now > up && d.gear < r.count - 1 {
                d.gear += 1
                d.shift = 0.22
            } else if d.gear > 0 && now < SoundScene.down[k] {
                d.gear -= 1
                d.shift = 0.12
            }
        }
        // the clutch slips when setting off
        let slip = I + (k == 6 ? 500 : 1100) * pull * smooth(7, 1, s), want = max(max(I, s * r[d.gear]), slip),
            tau: Float = d.shift > 0 ? 0.07 : 0.09, m = (k == 6 ? 3200 : 6200) * dt
        d.rpm += max(-m, min(m, (want - d.rpm) * (1 - expf(-dt / tau))))
    }
    /// loudness at one metre, roughly, to choose who is heard
    private func power(_ k: Int, _ d: Drive, _ s: Float) -> Float {
        let e = k > 7 ? 54 + 5 * d.load : Motor.all[k].l0 + Motor.all[k].lr * d.rpm / 6000 + Motor.all[k].ll * d.load,
            y = s < 0.3 ? 0 : 85.5 + 32 * log10f(s * 3.6 / 50) + (k == 6 || k == 9 ? 5 : (k == 7 ? -6 : (k == 3 ? 2 : 0)))
        return 10 * log10f(powf(10, e / 10) + powf(10, y / 10))
    }
    private var crowd = SIMD4<Float>(0, 0, 0, 0)
    private func traffic(_ dt: Float) -> Int {
        var list: [(Float, Int, Vehicle)] = [], n = 0
        crowd = .zero
        let stones = cobbles(ear), mine = g.player.vehicle
        for v in g.vehicles where v.awake && !v.dead && v.bike < 0 {
            let own = v === mine, dd = dist(v.pos, ear), s = len(v.vel)
            if dd > (v.siren ? 620 : 150) || !(own || v.driver != nil || v.siren || v.manned || s > 0.6) { continue }
            let k = SoundScene.motor(v)
            var d = drives[v.id] ?? Drive()
            let fresh = t - d.seen > 0.5
            if fresh {
                d = Drive()
                d.v0 = s
                d.gear = k < 7 ? min(SoundScene.ratio[k].count - 1, Int(s / 4)) : 0
                d.rpm = k < 8 ? max(SoundScene.idle[k], s * (k < 7 ? SoundScene.ratio[k][d.gear] : 420)) : 0
                d.y = v.y
                d.road = true
            }
            d.seen = t
            let runs = own && !(starting?.v === v) || v.driver != nil || v.manned || v.siren
            if runs {
                turn(&d, k, v, dt)
            } else {
                d.rpm = 0
                d.load = 0
            }
            events(v, k, &d, s, own, dd, dt, fresh)
            d.v0 = s
            d.wail = v.siren ? min(1, d.wail + dt / (dd > 60 ? 2.5 : 0.3)) : 0
            if v.siren { wails[v.id] = (v.pos, v.vel, SoundScene.reach(dd) * d.wail, t) }
            if own {
                emit(v, k, d, s, 0, true, stones, n)
                n += 1
                d.slot = true
            } else {
                let o = veil(v.id, v.pos),
                    q =
                        power(k, d, s) - 20 * log10f(max(1, min(dd, 25))) - 15 * log10f(max(1, dd / 25)) - 11 * o + (d.slot ? 3 : 0) - 26
                        * smooth(110, 150, dd) + (v.siren ? 60 : 0)
                if q > 22 { list.append((q, v.id, v)) } else { d.slot = false }
            }
            drives[v.id] = d
        }
        list.sort { $0.0 > $1.0 }
        for (i, e) in list.enumerated() {
            let v = e.2
            if i < 11 {
                drives[v.id]!.slot = true
                emit(v, SoundScene.motor(v), drives[v.id]!, len(v.vel), veil(v.id, v.pos), false, stones, n)
                n += 1
            } else {
                drives[v.id]!.slot = false
                let q = norm(v.pos - ear), f = Balance.far(dist(v.pos, ear)), p = powf(10, (e.0 - 93) / 10) * f * f,
                    w = SIMD4(max(0, -q.y), max(0, q.x), max(0, q.y), max(0, -q.x))
                crowd += w * w * p
            }
        }
        // a police car that has left the town takes its siren with it, it does not switch off
        for (id, w) in wails where w.t != t {
            let left = w.g - dt / 4
            if left <= 0 || n >= Mixer.slots {
                wails[id] = nil
                continue
            }
            wails[id] = (w.p + w.v * dt, w.v, left, t)
            if g.vehicles.contains(where: { $0.id == id }) {
                wails[id] = nil
                continue
            }
            mx.slot[n] = Emitter(
                id: Int32(truncatingIfNeeded: id * 4 + 1), kind: .car, p: w.p, v: w.v, gain: 0, occ: veil(id, w.p), motor: 5,
                horn: pressed(112) * left * left, tone: 580)
            n += 1
        }
        if drives.count > 160 {
            drives = drives.filter { t - $0.value.seen < 5 }
            veils = veils.filter { t - $0.value.t < 5 }
        }
        return n
    }
    /// how much of a siren is left at a distance: all of it up to 300 m, nothing from 600 m on
    static func reach(_ d: Float) -> Float { smooth(600, 300, d) }
    private var wails: [Int: (p: V2, v: V2, g: Float, t: Float)] = [:]
    private func emit(_ v: Vehicle, _ k: Int, _ d: Drive, _ s: Float, _ occ: Float, _ own: Bool, _ st: Float, _ n: Int) {
        mx.slot[n] = Emitter(
            id: Int32(truncatingIfNeeded: v.id * 4 + 1), kind: .car, own: own, p: v.pos, v: v.vel,
            gain: own ? 1 : smooth(150, 110, dist(v.pos, ear)), occ: v.siren ? occ * 0.5 : occ, motor: Int32(k), rpm: d.rpm, load: d.load,
            speed: v.airborne ? 0 : s, wet: g.wet * (d.road ? 1 : 0.5), stone: st, skid: s > 2 ? clampf(v.skid, 0, 1) : 0,
            horn: v.siren && !v.dead
                ? {
                    let q = SoundScene.reach(dist(v.pos, ear)) * d.wail
                    return pressed(112) * q * q
                }() : 0, tone: 580)
    }
    private static func bump(_ s: Float) -> Float { 20 * log10f(max(s, 1) / 8) }
    /// things that happen to a vehicle: air brakes, covers in the roadway, kerbs, the indicator
    private func events(_ v: Vehicle, _ k: Int, _ d: inout Drive, _ s: Float, _ own: Bool, _ dd: Float, _ dt: Float, _ fresh: Bool) {
        let big = v.kind == .bus
        if s < 0.35 {
            d.stand += dt
        } else {
            if d.stand > 1.5 && big && dd < 60 { play(.airbrake, 0, v.pos, 66, wait: 0) }
            d.stand = 0
        }
        if big && dd < 60 && d.stand > 0 && d.stand - dt <= 0 && d.fast {
            play(.airbrake, 0, v.pos, 74)
            d.fast = false
        }
        if s > 4 { d.fast = true }
        if (big || v.kind == .van || v.id % 9 == 0) && s < 3.2 && d.v0 >= 3.2 && v.throttle < 0.05 && dd < 45
            && rng.chance(big ? 0.55 : 0.3)
        {
            play(.squeal, 0, v.pos, big ? 68 : 62, cls: own ? 2 : 3)
        }
        if dd < 34 && s > 1.5 {
            let step = s * dt, ax = v.c.of.wheels[0].y, back = v.c.of.wheels.last!.y
            for c in near(.cover, v.pos, ax + v.hw + step + 0.5) {
                let q = c - v.pos, f = simd_dot(q, v.fwd), r = simd_dot(q, perp(v.fwd))
                if abs(abs(r) - abs(v.c.of.wheels[0].x)) < 0.42 {
                    for e in [ax, back] where f - e <= 0 && f - e > -step {
                        let hard = SoundScene.bump(s) + (big ? 6 : 0)
                        play(.hole, 0, c, 72 + hard, cls: own ? 2 : 3)
                        if own { play(.kerb, 0, v.pos, 60 + hard, cls: 2) }
                    }
                }
            }
            let on = g.city.roads.onRoad(v.pos + v.fwd * ax)
            if on != d.road && !fresh {
                play(.kerb, 0, v.pos + v.fwd * ax, 76 + SoundScene.bump(s), cls: own ? 2 : 3)
                play(.kerb, 1, v.pos + v.fwd * back, 74 + SoundScene.bump(s), cls: own ? 2 : 3, wait: v.spec.base / max(s, 2))
            }
            d.road = on
        }
        if own {
            if d.airborne && !v.airborne && !fresh {
                play(.kerb, 0, v.pos, 86, cls: 2)
                play(.debris, 0, v.pos, 62, cls: 2, wait: 0.03)
            }
            d.airborne = v.airborne
            let lit = v.blinking && (g.time * 1.45).truncatingRemainder(dividingBy: 1) < 0.5
            if lit != d.blink {
                d.blink = lit
                if v.kind != .scooter { play(lit ? .tick : .tock, 0, ear + headingVec(yaw) * 0.7, 46, echo: 0, cls: 2) }
            }
        }
    }
    private var cab: Float = 0, rode: Vehicle?
    /// every car door that moves in the picture, by car: whether its latch has clicked
    private var swings: [Int: (v: Vehicle, open: Bool, closes: Bool)] = [:]
    /// a car whose engine is about to be started: when the starter begins at the latest, or since when it turns
    private var starting: (v: Vehicle, t: Float, turns: Bool)?
    /// 0 car, 1 van or bus, 2 sports car
    private static func door(_ v: Vehicle) -> Int { v.kind == .van || v.kind == .bus ? 1 : (v.kind == .sport ? 2 : 0) }
    /// The doors of cars sound when they move: the latch as they open, the bang when they are shut. The starter follows the bang.
    private func doors(_ dt: Float) {
        let v = g.player.vehicle
        if v !== rode {
            let w = v ?? rode!, inside = v != nil, k = SoundScene.door(w), p = w.pos - perp(w.fwd) * w.hw,
                ran = drives[w.id].map { t - $0.seen < 0.5 && $0.rpm > 0 } ?? false,
                cold = inside && !ran && SoundScene.motor(w) < 8 && w.awake
            rode = v
            if w.kind == .scooter {
                if inside && w.bike < 0 { play(.starter, 0, w.pos, 62, cls: 2, wait: 0.25, rate: 1.25) }
            } else if g.doors.contains(where: { $0.v === w }) {
                starting = cold ? (w, t + 4, false) : nil
            } else {
                // there is no room for a door to move: it is heard all the same
                if w.kind == .bus {
                    play(.busdoor, 0, p, 70, cls: 2)
                } else {
                    play(.door, k * 2 + 1, p, 64, cls: 2)
                    play(.door, k * 2, p, 75, wall: 0.4, cls: 2, wait: 0.62)
                }
                if cold { play(.starter, 0, w.pos + w.fwd * 1.2, 66, cls: 2, wait: 1.0) }
            }
        }
        if !g.doors.isEmpty || !swings.isEmpty {
            var here = Set<Int>()
            for d in g.doors where dist(d.v.pos, ear) < 60 {
                here.insert(d.v.id)
                var s = swings[d.v.id] ?? (d.v, false, false)
                let bus = d.v.kind == .bus, p = V2(d.handle.x, d.handle.z), mine: Int32 = d.v === g.player.vehicle || d.v === rode ? 2 : 3
                if !s.open && d.a.x > 0.01 {
                    s.open = true
                    // the wings of a bus or a delivery van are heard where they are worked, see `Errands`
                    if d.wings == nil {
                        if bus { play(.busdoor, 0, p, 70, cls: mine) } else { play(.door, SoundScene.door(d.v) * 2 + 1, p, 64, cls: mine) }
                    }
                }
                if s.open && !s.closes && bus && d.want == 0 {
                    s.closes = true
                    play(.busdoor, 0, p, 68, cls: mine)
                }
                swings[d.v.id] = s
            }
            for (id, s) in swings where !here.contains(id) {
                swings[id] = nil
                if !s.open || s.v.dead || s.v.kind == .bus || dist(s.v.pos, ear) > 60 { continue }
                let side = sideOf(s.v)
                play(.door, SoundScene.door(s.v) * 2, s.v.pos + perp(s.v.fwd) * side, 75, wall: 0.4, cls: 2)
                note("bang")
                if let q = starting, q.v === s.v, !q.turns { starting!.t = t + 0.18 }
            }
        }
        guard let s = starting else { return }
        if s.v !== v || s.v.dead {
            starting = nil
        } else if s.turns {
            if t > s.t + 0.5 { starting = nil }
        } else if t >= s.t || abs(s.v.throttle) > 0.1 || abs(s.v.speed) > 1.5 {
            // whoever is in a hurry starts before the door is shut
            starting = (s.v, t, true)
            play(.starter, 0, s.v.pos + s.v.fwd * 1.2, 66, cls: 2)
            note("starter")
        }
    }
    /// the side of a car that is nearer to the ear, in metres from its middle
    private func sideOf(_ v: Vehicle) -> Float { simd_dot(ear - v.pos, perp(v.fwd)) > 0 ? v.hw : -v.hw }

    // MARK: one picture
    var cost: [Double] = [], trace: [(Float, Int)] = []
    var mxRoom: Room { room }
    func update(_ dt0: Float) {
        let t0 = g.testing ? clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) : 0
        defer {
            if g.testing {
                cost.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0) / 1e6)
                if let v = g.player.vehicle, let d = drives[v.id] { trace.append((d.rpm, d.gear)) }
            }
        }
        let dt = max(dt0, 1e-4), menu = g.mode == .menu, P = g.player, c = V2(g.camPos.x, g.camPos.z)
        t += dt
        rays = 6
        reelT -= dt
        // the ear: at the head, a third of the way to the camera, facing where the picture faces
        let head = P.vehicle?.pos ?? P.pos, want = menu ? c : head + (c - head) * (dist(c, head) > 14 ? 1 : 0.3), v = (want - ear) / dt
        if len(v) > 70 {
            if City.town != nil {
                trioT = 0
                sparrow.1 = 0
                song.2 = 0
            }
            vel = .zero
            bed.jump()
            (reelT, findT) = (0, 0)
            veils.removeAll()
            look = look.map { _ in 30 }
            for _ in 0..<5 { probe() }
        } else {
            vel += (v - vel) * (1 - expf(-dt / 0.05))
        }
        ear = menu || g.city.raycast(head, want) >= 1 ? want : head
        yaw = menu ? headingOf(norm(V2(g.scene.cam.look.x, g.scene.cam.look.z) - c)) : g.yaw
        front = (P.vehicle?.pos ?? P.pos) + headingVec(P.heading) * (P.vehicle == nil ? 0.6 : 1.6)
        probe()
        let f = mx.frame
        f.pointee.pause = false
        f.pointee.ear = ear
        f.pointee.vel = vel
        f.pointee.yaw = yaw
        f.pointee.room = room
        var n = 0
        if !menu {
            doors(dt)
            n = traffic(dt)
        }
        // inside the car
        let ride = P.vehicle.map { !$0.dead ? $0 : nil } ?? nil,
            tight: Float = ride == nil || ride!.kind == .scooter ? 0 : (g.camMode == 2 ? 0.85 : 0.55), s = ride.map { len($0.vel) } ?? 0
        cab = tight
        f.pointee.cabin = tight
        if !menu, let s = g.insideShop {
            let indoor = s.sound(room, -s.local(P.pos).y)
            f.pointee.room = indoor.room
            f.pointee.cabin = indoor.lowPass
        }
        f.pointee.focus = menu ? 0 : 1 - min(1, tight * 1.6)
        f.pointee.rush = s > 2 ? loud((ride!.kind == .scooter ? 66 : 57) + 60 * log10f(s / 22)) : 0
        f.pointee.radio = ride != nil ? 0.34 * 0.85 : 0
        f.pointee.mood = telling ? .story : (t - fightT < 8 ? .action : .town)
        n = nature(n, dt)
        n = farSiren(n)
        town(dt)
        place(dt)
        // the radio, if this station is a recording, or somebody speaks between two songs
        let tuned = Int(f.pointee.station) - 1
        f.pointee.feeds[Feeds.radio] =
            ride != nil && tuned >= 0
            ? breaks.feed(tuned, mx.streams, dt) ?? Feed(reel: reel("radio.\(tuned)"), turn: f.pointee.station, level: 1) : Feed()
        if !menu {
            feet(dt)
            cafe(dt)
            n = room(n)
            n = spots(n, dt)
        }
        f.pointee.slots = Int32(n)
        mx.commit()
    }

    // MARK: ground
    private var pave: [Int: Bool] = [:]
    func cobbles(_ p: V2) -> Float {
        if let b = g.nearBlocks.min(by: {
            simd_distance_squared(g.city.blocks[$0].center, p) < simd_distance_squared(g.city.blocks[$1].center, p)
        }) {
            return g.city.blocks[b].style == 2 ? 1 : 0
        }
        return 0
    }
    /// 0 stone slabs, 1 asphalt, 2 cobbles, 3 iron, 4 gravel, 5 grass, 6 boards, 7 the floor of a shop. y: how high the feet are, to tell a bridge from the bank below it
    func tread(_ p: V2, _ y: Float? = nil) -> Int {
        if g.life.roomAt(p) != nil { return 7 }
        if near(.grate, p, 0.75).count > 0 || near(.cover, p, 0.33).count > 0 { return 3 }
        // the surveyed ground knows its own paving
        if let t = City.town {
            if !near(.plate, p, 0.33).isEmpty { return 3 }
            if t.boards(p, y) { return 6 }
            switch t.what(p) {
            case .lawn, .hedge, .flowerBed: return 5
            case .sand, .cemetery: return 4
            case .sport: return 1
            case .setts: return 2
            case .stairs, .gardenSteps, .square, .yard, .quay: return 0
            default: return 1
            }
        }
        if g.city.roads.onRoad(p) { return cobbles(p) > 0 ? 2 : 1 }
        for b in g.nearBlocks where polyContains(g.city.blocks[b].curb, p) {
            if g.city.blocks[b].style == 2 { return 2 }
            if let q = pave[b] { return q ? 0 : 1 }
            let k = g.city.blocks[b].face, q = g.city.paving(k, g.city.sides(k).1) == .slabs
            pave[b] = q
            return q ? 0 : 1
        }
        return 5
    }
    private var feet: [ObjectIdentifier: (by: Int, n: Int)] = [:], air = false
    private var breaks = RadioBreak()
    private(set) var steps: [(t: Float, kind: Int, p: V2, own: Bool)] = [], left = false
    var asked = 0, record = false, heard: [String: (Int, Float)] = [:]
    /// One foot comes down. Running is another sound than walking, not a faster one; it begins where the figure begins to run.
    private func strike(_ p: V2, _ k: Int, _ shoe: Int, _ sp: Float, _ own: Bool, _ v: V2 = .zero) {
        let runs = sp > 2.6,
            L =
                [Float(52), 57, 62][shoe] + 20 * log10f(max(sp, 0.7) / 1.4) * 0.75 + [Float(0), -1, 1, 3, 1, -5, 3, -1][k]
                - (own ? (runs ? 7 : 2) : 0)
        play(
            runs ? .run : (own ? .walk : .step), runs || own ? k : k * 3 + shoe, p, min(L, own ? 66 : 70), echo: 0.45, cls: own ? 2 : 3,
            rate: 1 / (0.94 + 0.12 * rng.f()))
        if g.wet > 0.4 && k != 3 && k != 7 { play(.splash, 0, p, L - 3 + 4 * g.wet, cls: own ? 2 : 3, wait: 0.012) }
        if record { steps.append((t, k, p, own)) }
    }
    /// True if a foot of this figure has come down since the last picture. Asked are the legs that are drawn: who leads them changes with the distance.
    private func lands(_ f: Figure) -> Bool {
        let id = ObjectIdentifier(f), now = f.scan?.falls ?? (0, Int(floorf(f.phase / .pi))), old = feet[id]
        feet[id] = now
        guard let old, old.by == now.0 else { return false }
        return now.1 != old.n && abs(now.1 - old.n) < 3
    }
    private func feet(_ dt: Float) {
        let P = g.player
        if P.vehicle == nil && !P.gone {
            let sp = len(P.velocity), down = lands(P.fig)
            if !air && P.onGround && sp > 0.5 && down {
                left.toggle()
                strike(P.pos + perp(headingVec(P.heading)) * (left ? -0.1 : 0.1), tread(P.pos, P.y), 1, sp, true)
                play(.cloth, 0, P.pos, 34 + min(sp, 7) * 1.6, echo: 0, cls: 2, wait: 0.12)
            }
            if air && P.onGround {
                play(.land, 0, P.pos, 66, cls: 2)
                play(.step, tread(P.pos, P.y) * 3 + 1, P.pos, 62, cls: 2)
            }
            if !air && !P.onGround && P.vy > 3 { play(.scuff, 0, P.pos, 50, cls: 2) }
            air = !P.onGround
        }
        var near: [(Float, Ped)] = []
        for p in g.peds where !p.out && p.speed > 0.3 && (p.state == .walk || p.state == .flee || p.state == .fight) {
            let d = simd_distance_squared(p.pos, ear)
            if d < 324 { near.append((d, p)) }
        }
        if near.count > 12 {
            near.sort { $0.0 < $1.0 }
            near.removeLast(near.count - 12)
        }
        for (_, p) in near where lands(p.fig) { strike(p.pos, tread(p.pos, p.y), SoundScene.shoe(p), p.speed, false) }
        if feet.count > 90 { feet.removeAll() }
    }
    static func woman(_ p: Ped) -> Bool { Crowd.everyone.indices.contains(p.lookId) && Crowd.everyone[p.lookId].female }
    static func shoe(_ p: Ped) -> Int {
        let h = (p.lookId &* 31 &+ 7) % 10
        return p.role == .cop ? 1 : (woman(p) ? (h < 3 ? 2 : (h < 7 ? 1 : 0)) : (h < 5 ? 1 : 0))
    }

    // MARK: weather, trees, water
    private var trio: [V2] = [], trioT: Float = 0, drums: [(V2, Emitter.Kind, Float, Vehicle?)] = [], drains: [V2] = [], water: (V2, Float)?
    private(set) var shelter: Float = 0
    static func hash(_ p: V2, _ k: Int) -> Int32 {
        Int32(truncatingIfNeeded: (Int(p.x * 4) &* 73856093 ^ Int(p.y * 4) &* 19349663) & 0x3FFFFFF) * 4 + Int32(k)
    }
    /// the wind as the leaves in the picture feel it
    func gust(_ p: V2) -> Float { 0.55 + 0.45 * sinf(g.time * 0.7 + p.x * 0.05 + p.y * 0.04) }
    private func nature(_ n0: Int, _ dt: Float) -> Int {
        var n = n0
        let f = mx.frame, rain = g.rain, menu = g.mode == .menu
        trioT -= dt
        if trioT <= 0 {
            trioT = 0.5
            trio = Array(near(.tree, ear, 28).sorted { dist($0, ear) < dist($1, ear) }.prefix(3))
            water = river()
            drums = []
            drains = []
            shelter = 0
            if rain > 0.02 || g.wet > 0.05 {
                for o in g.props.values where o.prop.kind == 3 && !o.loose {
                    let d = dist(o.p, ear)
                    if d < 1.5 { shelter = 1 }
                    if d < 14 { drums.append((o.p, .drum, d, nil)) }
                }
                for v in g.vehicles where !v.dead && v.kind != .scooter {
                    let d = dist(v.pos, ear)
                    if d < 13 && v !== g.player.vehicle { drums.append((v.pos, .roof, d + 2, v)) }
                }
                if let q = trio.first { drums.append((q, .crown, dist(q, ear) + 1, nil)) }
                drums.sort { $0.2 < $1.2 }
                drums = Array(drums.prefix(4))
                var best: [(Float, V2)] = []
                for b in g.nearBlocks {
                    let c = g.city.blocks[b].curb
                    for i in c.indices {
                        let u = c[i], w = c[(i + 1) % c.count], L = dist(u, w)
                        if L < 14 { continue }
                        let d = norm(w - u), s = clampf(((simd_dot(ear - u, d)) / 16).rounded() * 16, 4, L - 4), q = u + d * s,
                            e = dist(q, ear)
                        if e < 22 { best.append((e, q)) }
                    }
                }
                best.sort { $0.0 < $1.0 }
                drains = best.prefix(2).map { $0.1 }
            }
        }
        // things that stay where they are are known by their place, a roof by its car: a name that changes on the way would start a new voice every few centimetres
        func put(_ p: V2, _ k: Emitter.Kind, _ L: Float, _ move: Float, on v: Vehicle? = nil, own: Bool = false) {
            if n >= Mixer.slots || L < 18 { return }
            let anchor = k == .river && City.town != nil ? V2((p.x / 3).rounded(), (p.y / 3).rounded()) * 3 : p
            mx.slot[n] = Emitter(
                id: v.map { Int32(truncatingIfNeeded: $0.id * 4 + 4) } ?? SoundScene.hash(anchor, 2), kind: k, own: own, p: p,
                v: v?.vel ?? .zero, gain: loud(L), move: move)
            n += 1
        }
        for p in trio {
            let w = gust(p)
            put(p, .leaves, 45 + 13 * w + 3 * open + (g.rain > 0.2 ? 2 : 0), w)
        }
        if rain > 0.02 {
            for (p, k, _, v) in drums where v == nil || !(v!.dead || v === g.player.vehicle) {
                put(v?.pos ?? p, k, (k == .drum ? 60 : (k == .roof ? 56 : 58)) + 14 * log10f(max(rain, 0.05)), rain, on: v)
            }
            // the own roof drums harder the faster it runs into the drops
            if let v = g.player.vehicle, v.kind != .scooter, !v.dead {
                let s = len(v.vel)
                put(v.pos, .roof, 56 + 14 * log10f(max(rain, 0.05)) + 5 * min(s / 22, 1.4), min(1, rain * (1 + s / 30)), on: v, own: true)
            }
        }
        if g.wet > 0.1 { for p in drains { put(p, .gutter, 40 + 14 * g.wet, g.wet) } }
        if let (p, L) = water {
            let r = reel("water.river")
            put(p, r < 0 ? .river : .reel, L, 0.5)
            if r >= 0 && n > n0 && mx.slot[n - 1].kind == .reel { (mx.slot[n - 1].key, mx.slot[n - 1].wide) = (r, 0.4) }
        }
        // under an awning it drums on the cloth
        let cloth = shelter > 0.5 ? reel("rain.awning") : -1, falling = cloth >= 0 ? cloth : reel("rain.street")
        let wide: Float = rain > 0.01 ? 39 + 15 * powf(rain, 0.6) : 0
        f.pointee.rain = rain > 0.01 ? loud(wide - 6 * shelter) : 0
        f.pointee.feeds[Feeds.rain] = Feed(reel: rain > 0.01 ? falling : -1, level: 1)
        f.pointee.drops = rain * 330 * (1 - 0.8 * shelter) * (cab > 0 ? 0.4 : 1)
        f.pointee.dropGain = loud(42 + 7 * rain)
        f.pointee.dropHard = 0.75 - 0.6 * g.wet
        f.pointee.wind = loud((menu ? 44 : 30) + 13 * open * gust(ear))
        return n
    }
    /// nearest edge of the Seine and how loud it laps
    func river() -> (V2, Float)? {
        if let town = City.town {
            return town.bank?.shore(ear).map { ($0, 50) }
        }
        let R = Roads.river
        var best: (Float, V2, Float) = (1e9, .zero, 0)
        for i in 0..<(R.count - 1) {
            let a = V2(R[i].0, R[i].1), b = V2(R[i + 1].0, R[i + 1].1), q = closestOnSeg(a, b, ear).0, k = dist(a, q) / max(dist(a, b), 1),
                w = mix(R[i].2, R[i + 1].2, k), d = dist(q, ear) - w
            if d < best.0 { best = (d, q, w) }
        }
        if best.0 > 45 { return nil }
        let e = norm(ear - best.1), p = best.1 + e * min(best.2, dist(ear, best.1))
        return (V2((p.x / 3).rounded() * 3, (p.y / 3).rounded() * 3), 50)
    }

    // MARK: the town far away
    private var sides = SIMD4<Float>(0, 0, 0, 0), dull = SIMD4<Float>(0.5, 0.5, 0.5, 0.5), sideT: Float = 0, sideAt = V2(1e6, 0),
        passes: [(Int, Float, Float, Float, Float)] = [], passT: Float = 2
    static let hours: [(Float, Float)] = [(0, -8), (2, -12), (4, -14), (6, -6), (8, 1), (12, 0), (18, 1.5), (21, -3), (23, -6), (24, -8)]
    static func hourly(_ h: Float) -> Float {
        for i in 1..<hours.count where h <= hours[i].0 {
            let a = hours[i - 1], b = hours[i]
            return mix(a.1, b.1, (h - a.0) / (b.0 - a.0))
        }
        return -8
    }
    /// how much traffic there is towards north, east, south and west, from the roads of the town within 300 m
    static let here: Float = 0.3  // the cars of this very street sound one by one already
    private func roads() {
        var e = SIMD4<Float>(0, 0, 0, 0), m = SIMD4<Float>(0, 0, 0, 0)
        let R = g.city.roads, here = R.nearestEdge(ear)?.0 ?? -1
        for (i, x) in R.edges.enumerated() {
            let a = R.nodes[x.a].p, b = R.nodes[x.b].p, q = closestOnSeg(a, b, ear).0, d = dist(q, ear)
            if d > 300 { continue }
            let along = min(dist(a, b), 160) / 100,
                w = [Float(0.05), 0.25, 1, 2, 1.2][x.cls] * along / max(d, 18) * (i == here || d < 26 ? SoundScene.here : 0.13),
                n = d > 1 ? (mix2(a, b, 0.5) - ear) : (b - ear), u = norm(n),
                s = SIMD4(max(0, -u.y), max(0, u.x), max(0, u.y), max(0, -u.x))
            let z = s * s * w
            e += z
            m += z * min(d / 140, 1)
        }
        sides = e
        for i in 0..<4 { dull[i] = e[i] > 1e-6 ? 0.25 + 0.75 * m[i] / e[i] : 0.8 }
    }
    private func town(_ dt: Float) {
        let f = mx.frame, menu = g.mode == .menu
        sideT -= dt
        if sideT <= 0 && dist(ear, sideAt) > 6 {
            sideT = 0.5
            sideAt = ear
            roads()
        }
        let hour = SoundScene.hourly(g.sky.hour), night = g.sky.night, k = powf(10, (hour + 52.8 - 93) / 10) * 8.5,
            base = powf(10, (31 + hour * 0.5 - 93) / 10)
        var P = SIMD4<Float>(repeating: base) + sides * k * (menu ? 0.4 : 1) + crowd
        // single vehicles far off swell and fade
        passT -= dt
        if passT <= 0 {
            passT = mix(rng.r(3, 8), rng.r(9, 26), night)
            let tot = sides.sum()
            var u = rng.f() * tot, i = 0
            while i < 3 && u > sides[i] {
                u -= sides[i]
                i += 1
            }
            passes.append((i, t + 9, rng.r(9, 16), rng.r(40, 150), rng.r(1.5, 6)))
        }
        passes.removeAll { t > $0.1 + 9 }
        for q in passes {
            let x = (t - q.1) * q.2 / q.3
            P[q.0] += (sides[q.0] * k + base) * q.4 * (1 / (1 + x * x) - 0.12)
        }
        for i in 0..<4 {
            f.pointee.bed[i] = max(P[i], 1e-9).squareRoot()
            f.pointee.far[i] = dull[i]
        }
        level = 93 + 10 * log10f(P.sum())
        if !menu {
            birds(dt)
            extras(dt)
        }
    }
    /// loudness of the far town at the ear in dB(A)
    private(set) var level: Float = 50

    // MARK: birds
    private(set) var sparrow: (V2, Int, Float) = (.zero, 0, 3)
    private var cooT: Float = 5, song: (V2, Float, Int) = (.zero, 6, 0)
    private func birds(_ dt: Float) {
        let h = g.sky.hour, dry = g.rain < 0.5
        if h > 6 && h < 21 && dry {
            sparrow.2 -= dt
            if sparrow.2 <= 0 {
                if sparrow.1 > 0 {
                    // the recording of a whole flock sounds from its tree instead, see `spots`
                    if reel("birds.sparrows") < 0 {
                        play(
                            .chirp, 0, sparrow.0 + V2(rng.r(-0.6, 0.6), rng.r(-0.6, 0.6)), 64 + rng.r(-4, 3), echo: 0.4,
                            rate: rng.r(0.93, 1.07)
                        )
                    }
                    sparrow.1 -= 1
                    sparrow.2 = rng.r(0.22, 0.75)
                } else {
                    let l = near(.tree, ear, 32)
                    if l.isEmpty {
                        sparrow.2 = 4
                    } else {
                        sparrow.0 = l[rng.i(l.count)] + V2(rng.r(-1.5, 1.5), rng.r(-1.5, 1.5))
                        sparrow.1 = 4 + rng.i(14)
                        sparrow.2 = rng.r(2.5, 11)
                    }
                }
            }
            cooT -= dt
            if cooT <= 0 {
                cooT = rng.r(9, 24)
                play(.coo, 0, ear + headingVec(rng.r(0, 6.28)) * rng.r(8, 20), 58, echo: 0.6, occ: 0)
            }
        }
        if ((h > 4.5 && h < 7.5) || (h > 19.5 && h < 21.5)) && dry {
            song.1 -= dt
            if song.1 <= 0 {
                if song.2 == 0 {
                    let l = near(.tree, ear, 60)
                    song.0 = l.isEmpty ? ear + V2(18, 9) : l[rng.i(l.count)]
                    song.2 = 4 + rng.i(5)
                }
                // a recording is a whole verse; the bird listens before it sings the next
                let verse = mx.bank?.isRecorded(.note) == true, last = song.2 == 1 && !verse
                play(.note, last ? 1 : 0, song.0, last ? 64 : 74, echo: 0.7, occ: 0, pressed: false)
                song.2 -= 1
                song.1 = verse ? rng.r(2.8, 6.5) : (song.2 == 0 ? rng.r(2.2, 5) : rng.r(0.16, 0.42))
            }
        }
    }

    // MARK: people who talk
    /// One table, a pair on the pavement, or somebody walking along with a telephone in the ear: who speaks, until when, and when a cup is put down next.
    struct Table { var who: [Ped], next: Float, turn = 0, cup: Float, solo: Bool }
    private(set) var tables: [Table] = [], tableT: Float = 0, hall: (V2, Float)?, brew: Float = 30, inside: Float = 3
    private(set) var spoken = 0, clinks = 0
    /// everybody keeps the same voice, at a pitch of their own
    static func voice(_ p: Ped) -> (Snd, Int, Float) {
        let k = abs(p.lookId)
        return (woman(p) ? .woman : .man, k % Voices.speakers, 0.95 + Float((k &* 37 &+ 11) % 21) * 0.005)
    }
    /// one walker in three has company at the other end of the line
    static func chats(_ p: Ped) -> Bool { p.role == .civ && (abs(p.lookId) &* 13 &+ 5) % 9 < 3 }
    private func cafe(_ dt: Float) {
        tableT -= dt
        if tableT <= 0 {
            tableT = 1
            seats()
        }
        for i in tables.indices {
            let T = tables[i]
            if t >= T.next && !T.solo {
                let p = T.who[T.turn % T.who.count], (s, k, pitch) = SoundScene.voice(p)
                if rng.chance(0.035) && T.who.count > 1 {
                    play(.laugh, s == .woman ? 1 : 0, p.pos, 70, echo: 0.35, rate: pitch)
                    tables[i].next = t + rng.r(1.4, 2.4)
                } else if let c = a.bank.pick(s, k) {
                    let secs = Float(c.n) / c.rate / SR / pitch,
                        L = loud(62 + clampf((level - 44) * 0.6, 0, 8) + rng.r(-2, 2)) * mx.volume.voices
                    if record { notePick(c) }
                    mx.add(
                        Hit(
                            clip: c.p, n: c.n, rate: c.rate * pitch, gain: c.gain * L, placed: true, p: p.pos,
                            occ: hidden(p.pos), echo: 0.3, cls: 3, level: L, v: p.state == .walk ? headingVec(p.heading) * p.speed : .zero,
                            life: true, lead: c.lead))
                    spoken += 1
                    asked += 1
                    tables[i].next =
                        t + secs
                        + (T.who.count == 1
                            ? (rng.chance(0.4) ? rng.r(0.2, 0.8) : rng.r(1.5, 6)) : (rng.chance(0.3) ? rng.r(0.8, 2.6) : rng.r(0.15, 0.7)))
                } else {
                    tables[i].next = t + 1
                }
                tables[i].turn = T.turn + (rng.chance(0.62) ? 1 : 0)
            }
            if t >= T.cup {
                let p = T.who[rng.i(T.who.count)]
                if p.fig.scene == "sit" {
                    let q = p.pos + headingVec(p.heading) * 0.45, r = rng.f()
                    let (s, L): (Snd, Float) =
                        r < 0.44
                        ? (.cup, 69) : (r < 0.60 ? (.spoon, 61) : (r < 0.74 ? (.glass, 67) : (r < 0.94 ? (.cutlery, 66) : (.chair, 68))))
                    play(s, 0, q, L + rng.r(-4, 3), echo: 0.35, rate: rng.r(0.95, 1.05))
                    clinks += 1
                }
                tables[i].cup = t + rng.r(4, 17)
            }
        }
        // the room behind the terrace: crockery, a machine that hisses
        if let (p, k) = hall {
            inside -= dt
            if inside <= 0 {
                inside = rng.r(1.2, 4.5) / k
                play([Snd.cup, .cup, .cutlery, .glass][rng.i(4)], 0, p + V2(rng.r(-2.5, 2.5), rng.r(-2.5, 2.5)), 66, echo: 0.5, dull: 6000)
            }
            brew -= dt
            if brew <= 0 {
                brew = rng.r(35, 90)
                if g.sky.hour > 7 && g.sky.hour < 19.5 { play(.steam, 0, p, 65, echo: 0.4, dull: 7000) }
            }
        }
    }
    /// the many voices in there: one long bed that never repeats while you stand there, instead of a few phrases again and again
    private func room(_ n: Int) -> Int {
        guard let (p, k) = hall, n < Mixer.slots else { return n }
        let who = SoundScene.hash(p, 0) / 4 & 0xFFFFF, r = reel("cafe.inside", Int(who))
        mx.slot[n] = Emitter(
            id: 7 + 4 * who, kind: r < 0 ? .murmur : .reel, p: p, gain: loud(70 + 10 * log10f(k)), key: r,
            group: .voices, wide: 0.2, dull: r < 0 ? 20000 : 4000)
        return n + 1
    }
    /// who sits or stands together out here; people behind a shop window are part of the bed of voices in there, not heard one by one
    private func seats() {
        let near = g.peds.filter { !$0.out && $0.state == .stand && $0.fig.scene != nil && !g.indoors($0.spot) && dist($0.pos, ear) < 34 }
        var left = near, out: [Table] = []
        func keep(_ l: [Ped], _ solo: Bool) {
            let p = l[0], old = tables.first { o in o.who.contains { $0 === p } }
            out.append(
                Table(who: l, next: old?.next ?? t + rng.r(0, 2.5), turn: old?.turn ?? 0, cup: old?.cup ?? t + rng.r(0.5, 9), solo: solo))
        }
        while let p = left.popLast() {
            var l = [p]
            if p.fig.scene != "phone" {
                for q in left where dist(q.pos, p.pos) < 1.9 && q.fig.scene != "phone" { l.append(q) }
                left.removeAll { q in l.contains { $0 === q } }
            }
            keep(l, l.count == 1 && p.fig.scene != "phone")
        }
        for p in g.peds where !p.out && p.state == .walk && p.speed > 0.3 && SoundScene.chats(p) && dist(p.pos, ear) < 26 {
            keep([p], false)
        }
        tables = out
        let sit = near.filter { $0.fig.scene == "sit" }
        if sit.count < 2 {
            hall = nil
            terrace = nil
            return
        }
        let c = sit.reduce(V2(0, 0)) { $0 + $1.pos } / Float(sit.count)
        terrace = (c, sit.count)
        var best: (Float, V2)?
        for x in -1...1 {
            for y in -1...1 {
                for s in g.city.shopGrid[City.key(c, 40) + x * 20000 + y] ?? [] {
                    let p = V2(s.p.x, s.p.z), d = dist(p, c)
                    if d < best?.0 ?? 14 { best = (d, p) }
                }
            }
        }
        hall = best.map { ($0.1, min(1.6, Float(sit.count) / 5)) }
    }

    // MARK: now and then
    private var lights: [Int: Int] = [:], shopT: Float = 30, shutT: Float = 9, wail: (p: V2, v: V2, from: Float, end: Float, tone: Float)?,
        wailT: Float = 150, lastHour: Float = -1, tap: Float = 0
    private static let churches: [V2] = [V2(-30, -22), V2(-125, -955), V2(-683, -40), V2(-501, -530)]
    private(set) var log: [(Float, String)] = []
    func note(_ s: String) { if record { log.append((t, s)) } }
    func bells(_ h: Float) {
        defer { lastHour = h }
        let step = h - lastHour
        guard lastHour >= 0, step > 0, step < 0.1, floorf(h) != floorf(lastHour), Int(h) >= 8, Int(h) <= 21 else { return }
        let n = (Int(h) + 11) % 12 + 1
        if City.town != nil {
            for tower in Monument.bells {
                let d = max(dist(tower.at, ear), 12)
                guard d < 1100 else { continue }
                // play adds the travel time. Keep the true source as the listener moves between strokes.
                let level = clampf(self.level, 50, 60) + (tower.heavy ? 3 : 0) - 15 * log10f(max(1, d / 200))
                let gain = level - 20 * log10f(Space.fall(d))
                let echo: Float = (tower.heavy ? 0.7 : 0.5) * sqrtf(min(1, 70 / d))
                for i in 0..<n {
                    play(
                        .bell, tower.heavy ? 1 : 0, tower.at, gain, echo: echo, cls: 2, wait: Float(i) * (tower.heavy ? 2.1 : 1.9),
                        dull: 1600 + 60000 / d, occ: 0)
                }
                note("bell \(n)")
            }
        } else if let c = SoundScene.churches.min(by: { dist($0, ear) < dist($1, ear) }), dist(c, ear) < 1100 {
            let d = max(dist(c, ear), 12), q = ear + norm(c - ear) * min(d, 70),
                L = level - clampf(d / 160, 3, 8) - 20 * log10f(Space.fall(min(d, 70)))
            for i in 0..<n {
                play(.bell, 0, q, L, echo: 0.5, cls: 2, wait: Float(i) * 1.9 + d / 343, rate: 1, dull: 1600 + 60000 / d, occ: 0)
            }
            note("bell \(n)")
        }
    }
    private func extras(_ dt: Float) {
        let h = g.sky.hour
        // the boxes at the crossings click when the light changes; a soft knock while the green man shows
        for (k, n) in g.signalNodes {
            _ = n
            let s = g.city.signals[k], d = dist(s.p, ear)
            if d > 26 {
                lights[k] = nil
                continue
            }
            let st = g.lightState(s.node, s.edge)
            if let o = lights[k], o != st {
                play(.relay, 0, s.p, 50)
                note("relay")
            }
            lights[k] = st
        }
        tap += dt
        if tap >= 0.5 {
            tap -= 0.5
            for (k, _) in g.walkNodes {
                let w = g.city.walks[k], p = V2(w.p.x, w.p.z)
                if dist(p, ear) < 9 && g.green(w.node, w.edge) { play(.knock, 0, p, 50, echo: 0.1) }
            }
        }
        shopT -= dt
        if shopT <= 0 {
            shopT = rng.r(45, 140)
            if h > 9.5 && h < 19.5 {
                let l = shops(30, idle: g.life.on)
                if !l.isEmpty {
                    let p = l[rng.i(l.count)]
                    play(.shopdoor, 0, p, 61, echo: 0.4)
                    if rng.chance(0.4) { play(.chime, 0, p, 57, echo: 0.4, dull: 9000) }
                    note("shop door")
                }
            }
        }
        shutT -= dt
        if shutT <= 0 {
            shutT = rng.r(9, 24)
            if (h > 8.5 && h < 10) || (h > 19 && h < 20.5) {
                let l = shops(60)
                if !l.isEmpty {
                    play(.shutter, 0, l[rng.i(l.count)], 74, echo: 0.8, wall: 0.4)
                    note("shutter")
                }
            }
        }
        bells(h)
        // a siren far away, going somewhere else
        if wail == nil {
            wailT -= dt
            if wailT <= 0 {
                wailT = rng.r(240, 420)
                if g.heat <= 0 {
                    let u = headingVec(rng.r(0, 6.28)), p = ear + u * rng.r(280, 420)
                    wail = (
                        p, perp(u) * rng.r(11, 15) * (rng.chance(0.5) ? 1 : -1) - u * 4, t, t + rng.r(24, 36), rng.chance(0.5) ? 488 : 651
                    )
                    note("siren")
                }
            }
        } else if let w = wail {
            if t > w.end || g.heat > 0 { wail = nil } else { wail!.p += w.v * dt }
        }
    }
    private func shops(_ r: Float, idle: Bool = false) -> [V2] {
        var l: [V2] = []
        let k = City.key(ear, 40)
        for x in -2...2 {
            for y in -2...2 {
                for s in g.city.shopGrid[k + x * 20000 + y] ?? [] where !idle || !s.door {
                    let p = V2(s.p.x, s.p.z)
                    if dist(p, ear) < r { l.append(p) }
                }
            }
        }
        return l
    }
    /// the far siren, if there is one now
    func farSiren(_ n: Int) -> Int {
        guard let w = wail, n < Mixer.slots else { return n }
        let left = w.end - t, e = min(1, min(left / 7, (t - w.from) / 6))
        mx.slot[n] = Emitter(
            id: 3, kind: .siren, p: w.p, v: w.v,
            gain: loud(min(level, 58) - 9 - 20 * log10f(Space.fall(min(dist(w.p, ear), 330)))) * 2.4 * max(0, e), occ: 0.75, tone: w.tone)
        return n + 1
    }
}

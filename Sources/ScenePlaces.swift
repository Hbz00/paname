import Foundation
import simd

/// Sounds that belong to a spot in the street: fountains, metro stairs, cafés, church bells before mass, a burning car, a car alarm, the wheel of a bicycle.
/// Each takes its recording from the pack; most have a sound made in code as well, the others are silent without one.
struct SpotSource {
    enum Kind { case jet, fountain, metro }
    var kind: Kind, p: V2
    /// reel; the sound of the bank without it; dB(A) at one metre; how large it is, in metres; how far it is heard
    func rule(_ hour: Float) -> (reel: String, sound: Int?, dB: Float, size: Float, reach: Float) {
        switch kind {
        case .jet: return ("water.jet", Bank.key(.water, 0), 66, 3, 45)
        case .fountain: return ("water.fountain", Bank.key(.water, 1), 76, 7, 90)
        // when the last train has gone the gates are shut, and only the air of the tunnels comes up
        case .metro: return (hour > 1.3 && hour < 5.5 ? "metro.grating" : "metro.entrance", nil, 60, 1.5, 22)
        }
    }
}

extension SoundScene {
    /// number of a long recording, or -1
    func reel(_ name: String) -> Int32 { mx.streams?.pack.reel(name) ?? -1 }
    /// one of several recordings with this name, always the same for the same `who`
    func reel(_ name: String, _ who: Int) -> Int32 { mx.streams?.pack.reel(name, who) ?? -1 }

    // MARK: the hum of the town
    /// what the ear knows about the place it is in
    func spot() -> CityBed.Spot {
        var s = CityBed.Spot()
        s.open = open
        s.width = width
        if let t = City.town {
            switch t.what(ear) {
            case .lawn, .sand, .hedge, .flowerBed, .gardenSteps, .sport, .cemetery: s.ground = .garden
            case .yard: s.ground = .yard
            case .square: s.ground = .square
            case .quay: s.ground = .quay
            default: break
            }
            if let q = t.bank?.shore(ear) { s.river = dist(q, ear) }
        } else {
            if tread(ear) == 5 { s.ground = .garden }
            if let q = river() { s.river = dist(q.0, ear) }
        }
        if let (i, q, _) = g.city.roads.nearestEdge(ear) {
            let e = g.city.roads.edges[i]
            (s.road, s.wide, s.away) = (e.cls, e.w, dist(q, ear))
        } else {
            (s.road, s.away) = (0, 200)
        }
        return s
    }
    func place(_ dt: Float) {
        if reelT <= 0 {
            reelT = 0.5
            here = spot()
        }
        let f = mx.frame, l = bed.step(here, hour: g.sky.hour, dt) { reel($0, $1) }
        f.pointee.feeds[Feeds.town] = l.0
        f.pointee.feeds[Feeds.town + 1] = l.1
    }

    // MARK: spots
    private func find() {
        sources = []
        func add(_ k: SpotSource.Kind, _ p: V2) {
            let s = SpotSource(kind: k, p: p)
            if dist(p, ear) < s.rule(g.sky.hour).reach { sources.append(s) }
        }
        for s in City.town?.sets ?? [] where s.kind != .rider { add(.fountain, s.p + headingVec(s.h) * (s.kind == .wall ? 4 : 0)) }
        for p in near(.pool, ear, 60) { add(.jet, p) }
        for p in near(.mouth, ear, 25) { add(.metro, p) }
        sources.sort { dist($0.p, ear) < dist($1.p, ear) }
        sources = Array(sources.prefix(4))
    }
    func spots(_ n0: Int, _ dt: Float) -> Int {
        var n = n0
        findT -= dt
        if findT <= 0 {
            findT = 0.7
            find()
        }
        /// key: of the bank or of the reel
        func put(
            _ id: Int32, _ p: V2, _ gain: Float, reel r: Int32 = -1, sound: Int? = nil, v: V2 = .zero, group: Group = .surroundings,
            pace: Float = 1, wide: Float = 0, dull: Float = 20000
        ) {
            guard n < Mixer.slots, gain > 1e-5, r >= 0 || sound != nil else { return }
            mx.slot[n] = Emitter(
                id: id, kind: r >= 0 ? .reel : .loop, p: p, v: v, gain: gain, occ: veil(Int(id), p), key: r >= 0 ? r : Int32(sound!),
                group: group,
                pace: pace, wide: wide, dull: dull)
            n += 1
        }
        for s in sources {
            // a large basin is heard from its nearest edge, and from half round when one stands at it
            let R = s.rule(g.sky.hour), d = dist(s.p, ear), q = s.p + norm(ear - s.p) * min(R.size, d * 0.9)
            put(
                SoundScene.hash(s.p, 2), q, loud(R.dB) * smooth(R.reach, R.reach * 0.7, d), reel: reel(R.reel), sound: R.sound,
                wide: 0.6 * smooth(R.size * 3, R.size, d))
        }
        // the many voices of a terrace, all round for whoever sits in it
        if let (p, people) = terrace, people > 3 {
            let d = dist(p, ear), who = SoundScene.hash(V2((p.x / 6).rounded(), (p.y / 6).rounded()), 2)
            var voices = g.sky.hour > 18 || g.sky.hour < 5 ? reel("cafe.terrace.evening", Int(who / 4)) : -1
            if voices < 0 { voices = reel("cafe.terrace", Int(who / 4)) }
            put(
                who, p, loud(58 + 10 * log10f(Float(people) / 4)), reel: voices, group: .voices, wide: 0.8 * smooth(8, 2, d))
        }
        // sparrows quarrel in a tree for a while, then they are quiet
        flock += ((sparrow.1 > 0 ? 1 : 0) - flock) * min(1, dt * 1.5)
        if flock > 0.01 { put(-970, sparrow.0, loud(63) * flock, reel: reel("birds.sparrows"), group: .surroundings) }
        // a thunderstorm somewhere over the town, as long as it pours
        if g.rain > 0.75 {
            stormT -= dt
            let r = reel("thunder", storms)
            if r >= 0, stormT < 0 {
                let long = Float(mx.streams!.pack.index.reels[Int(r)].frames) / SR
                if -stormT < long {
                    let p = ear + headingVec(Float(storms) * 2.4) * 60
                    put(-980, p, loud(62 + Float(storms % 3) * 4 - 20 * log10f(Space.fall(60))), reel: r, wide: 0.85, dull: 3500)
                } else {
                    storms += 1
                    stormT = rng.r(50, 150)
                }
            }
        }
        // ringing before mass, ten minutes ahead of the hour
        let h = g.sky.hour
        for (i, tower) in (City.town == nil ? [] : Monument.bells).enumerated() {
            let r = reel(tower.heavy ? "bells.heavy" : "bells.light")
            if r < 0 { continue }
            if pealT[i] == nil, let last = pealH, [Float(8.83), 18.33].contains(where: { last < $0 && h >= $0 && h - last < 0.1 }) {
                pealT[i] = t
            }
            guard let from = pealT[i] else { continue }
            let k = mx.streams!.pack.index.reels[Int(r)], d = max(dist(tower.at, ear), 12)
            if t - from > Float(k.frames) / SR || d > 1100 {
                pealT[i] = nil
                continue
            }
            let want = clampf(level, 48, 58) + 2 - 15 * log10f(max(1, d / 200))
            put(-990 - Int32(i), tower.at, loud(want - 20 * log10f(Space.fall(d))), reel: r, dull: 1600 + 60000 / d)
        }
        pealH = h
        // cars that burn: flames for as long as the picture shows them
        var fires = 0
        for v in g.vehicles where fires < 3 && (v.burning > 0 || v.health <= 0 && !v.dead) && dist(v.pos, ear) < 80 {
            let left = v.dead ? smooth(14, 8, v.burning) : 1
            if left <= 0 { continue }
            put(-1000 - Int32(truncatingIfNeeded: v.id * 4), v.pos, loud(78) * left, sound: Bank.key(.fire, 0), wide: 0)
            fires += 1
        }
        alarms.removeAll { t > $0.end || $0.v.dead }
        for a in alarms {
            put(
                -1001 - Int32(truncatingIfNeeded: a.v.id * 4), a.v.pos, pressed(a.v === g.player.vehicle ? 92 : 102),
                sound: Bank.key(.alarm, 0),
                v: a.v.vel, group: .vehicles)
        }
        // a bicycle that rolls without pedalling
        var wheels = 0
        for r in g.life.riders.all where r.v.bike >= 0 {
            let old = cranks[r.v.id]
            cranks[r.v.id] = r.crank
            let s = abs(r.v.speed)
            if wheels > 3 || s < 1.2 || old != r.crank || dist(r.v.pos, ear) > 22 { continue }
            // a wheel of 2.1 m with 27 pawls; the recording has thirty clicks a second
            put(
                -1002 - Int32(truncatingIfNeeded: r.v.id * 4), r.v.pos, loud(51 + 4 * smooth(2, 7, s)), sound: Bank.key(.freewheel, 0),
                v: r.v.vel,
                group: .vehicles, pace: clampf(s / 2.1 * 27 / 30, 0.4, 2.4))
            wheels += 1
        }
        if cranks.count > 60 { cranks.removeAll() }
        return n
    }
    /// The alarm of a car, for half a minute or until it is out of hearing.
    func alarm(_ v: Vehicle, _ secs: Float = 28) {
        alarms.removeAll { $0.v === v }
        alarms.append((v, t + secs))
        note("alarm")
    }
}

extension Town {
    /// The Pont des Arts and other foot bridges of iron have boards. y: how high the feet are; the bank below is stone.
    func boards(_ p: V2, _ y: Float?) -> Bool {
        guard let b = bridges.first(where: { $0.iron && $0.holds(p) }) else { return false }
        let q = p - b.a, s = simd_dot(q, b.d)
        return s > 0 && s < b.long && abs(simd_dot(q, perp(b.d))) < b.half + 0.3 && y.map { abs($0 - b.deck(s)) < 1.5 } ?? true
    }
}

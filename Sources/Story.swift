import Foundation
import simd

/// The chapters of "The Bill", in the order in which they are written down. Which ones are open: see `needs`.
enum Chapter: String, Codable, CaseIterable {
    case service, payer, race, parked, debt, closing, bill

    /// what has to be done before somebody offers this one
    var needs: [Chapter] {
        switch self {
        case .service: return []
        case .payer, .parked: return [.service]
        case .race: return [.payer]
        case .debt: return [.payer, .race, .parked]
        case .closing: return [.debt]
        case .bill: return [.closing]
        }
    }
    /// how much of the bistro's debt it pays off
    var pays: Int {
        switch self {
        case .payer, .race: return 15_000
        case .parked: return 20_000
        default: return 0
        }
    }
}

/// How far the player has come, saved with the rest of the progress
struct StoryState: Codable {
    enum Ending: String, Codable { case bistro, money }
    static let owed = 50_000
    var done: [Chapter] = [], ending: Ending?
    /// chapters of somebody's own version that this one does not have. They stay in the saved game.
    var others: [String] = []
    var debt: Int { StoryState.owed - done.reduce(0) { $0 + $1.pays } }
    var open: [Chapter] { Chapter.allCases.filter { c in !done.contains(c) && c.needs.allSatisfy(done.contains) } }
    /// the Baron has the bistro: from the day she wants to pay until she brings him the bill
    var taken: Bool { done.contains(.debt) && ending != .bistro }
}

extension StoryState {
    /// A chapter that is missing here must not cost the player the rest of the story.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let names =
            (try c.decodeIfPresent([String].self, forKey: .done) ?? []) + (try c.decodeIfPresent([String].self, forKey: .others) ?? [])
        for n in names {
            if let known = Chapter(rawValue: n) {
                if !done.contains(known) { done.append(known) }
            } else if !others.contains(n) {
                others.append(n)
            }
        }
        ending = try c.decodeIfPresent(String.self, forKey: .ending).flatMap(Ending.init)
    }
}

/// Runs the story in the real town. The steps of a mission are played by `Missions`; this knows who offers what where, who stands there, and what is saved.
final class Story {
    enum Who: Int { case zelie, gustave, vesper, baron, stranger }
    unowned let g: Game, town: Town, jobs: TownJobs
    let places: Places
    var state = StoryState()
    /// the chapter being played, and the one that went wrong last
    private(set) var now: Chapter?, again: Chapter?, againT: Float = 0
    /// what E and J do at this step, for as long as it runs
    var offer: (text: String, use: () -> Void)?, other: (() -> Void)?
    /// what she carries for the story
    var load: Parcel?
    private var people: [Who: Ped] = [:], signs: [Node] = [], look: Float = 0, called = false, played: Float = 0
    var M: Missions { g.missions }

    struct Places {
        let bistro: TownDoor, gallery: TownDoor, baron: TownDoor, garage: TownDoor, first: TownDoor, second: TownDoor
        let senate = V2(1366, 740), tower = V2(318, 1392), neuf = V2(1700, -146)
    }

    init?(_ g: Game, _ t: Town, _ jobs: TownJobs) {
        let d = jobs.district
        func door(_ address: String, _ p: V2) -> TownDoor? {
            d.doors.first { $0.address == address } ?? d.doors.min { dist($0.p, p) < dist($1.p, p) }
        }
        guard t.file.wholeSixth, let bistro = d.counters.first(where: { $0.1 == .meal })?.0, let garage = d.garage,
            let gallery = door("30 Rue de Seine", V2(1331, 75)), let baron = door("36 Rue Guynemer", V2(996, 1159)),
            let first = door("14 Rue de Buci", V2(1366, 255)), let second = door("88 Rue de Rennes", V2(820, 649))
        else { return nil }
        self.g = g
        town = t
        self.jobs = jobs
        places = Places(bistro: bistro, gallery: gallery, baron: baron, garage: garage, first: first, second: second)
        hang("LE ZINC DORÉ", bistro, V3(0.17, 0.031, 0.022), 2.86)
        hang("GALERIE VESPER", gallery, V3(0.045, 0.03, 0.06), 2.86)
    }

    // MARK: who offers what

    /// who offers a chapter, and beside which door
    func giver(_ c: Chapter) -> (Who, TownDoor) {
        switch c {
        case .service, .debt: return (.gustave, places.bistro)
        case .payer, .race: return (.baron, places.baron)
        case .parked: return (.vesper, places.gallery)
        case .closing, .bill: return (.gustave, places.garage)
        }
    }
    /// where the giver waits: beside the door, on the pavement
    func post(_ d: TownDoor) -> V2 {
        for side: Float in [1, -1] {
            for far: Float in [1.9, 1.5, 1.2] {
                let p = d.stand + perp(d.out) * side * far + d.out * 0.1
                if g.city.resolve(p, 0.35) == nil, town.what(p) != .house { return p }
            }
        }
        return d.stand + d.out * 0.8
    }
    static func talk(_ w: Who) -> String {
        switch w {
        case .gustave: return L("Parler à Tonton Gustave", "Talk to Uncle Gustave")
        case .vesper: return L("Parler à Madame Vesper", "Talk to Madame Vesper")
        case .baron: return L("Parler au Baron", "Talk to the Baron")
        default: return L("Parler", "Talk")
        }
    }
    /// the road in front of the garage, where a car for it is left
    var ramp: V2 { g.city.roads.nearestEdge(places.garage.stand)?.1 ?? places.garage.stand }

    /// the marks on both maps
    var marks: [V2] { givers.map(\.1) }
    /// who is waiting with something to do, and where
    var givers: [(Who, V2)] {
        guard now == nil && jobs.current == nil else { return [] }
        return state.open.map { (giver($0).0, giver($0).1.stand) }
    }
    /// the nearest one, for whoever has only just begun
    var nearest: (Chapter, TownDoor)? {
        state.open.map { ($0, giver($0).1) }.min { dist($0.1.p, g.player.pos) < dist($1.1.p, g.player.pos) }
    }

    // MARK: every picture

    func update(_ dt: Float, _ hits: Set<String>) {
        guard !g.player.gone else { return }
        M.talk(dt, hits)
        played += dt
        if played > 7 && !g.testing && Game.saveOverride == nil { ring() }
        if now != nil {
            if hits.contains("job"), let f = other {
                other = nil
                f()
            }
            M.play(dt)
        } else if let c = again {
            againT -= dt
            if againT <= 0 { again = nil } else if hits.contains("job") { retry(c) }
        }
        look -= dt
        if look <= 0 {
            look = 0.25
            attend()
        }
        for (_, q) in people where q.state == .stand {
            let d = g.player.pos - q.pos
            if len(d) < 12 { q.heading += clampf(wrapPi(headingOf(d) - q.heading), -dt * 4, dt * 4) }
        }
    }

    /// People stand at their places only while the player is near enough to see them.
    private func attend() {
        let p = g.player.pos
        // the bistro's sign is the first three nodes; it comes down when the Baron takes the place
        for (i, n) in signs.enumerated() { n.isHidden = dist(p, V2(n.simdPosition.x, n.simdPosition.z)) > 70 || state.taken && i < 3 }
        var wanted: [Who: V2] = [:]
        if now == nil {
            for c in state.open {
                let (w, d) = giver(c), at = post(d)
                if dist(at, p) < 65 && wanted[w].map({ dist($0, p) > dist(at, p) }) ?? true { wanted[w] = at }
            }
            if state.ending == .bistro, dist(places.bistro.p, p) < 65 { wanted[.gustave] = post(places.bistro) }
        }
        for (w, q) in people {
            if !q.removed, let at = wanted[w], dist(at, q.pos) < 6 {
                // somebody ran into them or worse: they get up, brush the dust off and wait on
                if q.state == .fight || q.state == .flee { stand(q) }
                q.hp = 1000
                continue
            }
            if !q.removed && now != nil && M.actors.contains(where: { $0 === q }) { continue }
            if !q.removed && dist(q.pos, p) < 70 && now != nil { continue }
            if !q.removed { g.removePed(q) }
            people[w] = nil
        }
        for (w, at) in wanted where people[w] == nil { people[w] = bring(w, at) }
    }

    /// one of the four, waiting at a place
    @discardableResult func bring(_ w: Who, _ at: V2) -> Ped {
        if let q = people[w], !q.removed, dist(q.pos, at) < 5 { return q }
        if let q = people[w], !q.removed { g.removePed(q) }
        let q: Ped
        switch w {
        case .baron: q = g.spawnPed(.boss, at, headingOf(g.player.pos - at))
        case .vesper: q = g.spawnPed(.friend, at, headingOf(g.player.pos - at), look: Missions.vesper)
        default: q = g.spawnPed(.friend, at, headingOf(g.player.pos - at), look: Missions.gustave)
        }
        stand(q)
        people[w] = q
        return q
    }
    /// where somebody waits for her, who is there from the moment she could see them
    func meet(_ w: Who, _ at: V2) -> V2 { dist(g.player.pos, at) < 60 ? bring(w, at).pos : at }
    func stand(_ q: Ped) {
        q.mission = true
        q.state = .stand
        q.speed = 0
        q.hp = max(q.hp, 1000)
        q.y = town.stand(q.pos, City.ground(q.pos))
    }
    func forget(_ w: Who) {
        if let q = people.removeValue(forKey: w), !q.removed { g.removePed(q) }
    }

    /// What E offers here; nil leaves the word to the deliveries. The same call with `pressed` does it.
    func prompt(pressed: Bool) -> String? {
        let p = g.player
        guard !p.gone else { return nil }
        if now != nil {
            guard let o = offer else { return nil }
            if pressed {
                offer = nil
                other = nil
                o.use()
            }
            return o.text
        }
        guard p.vehicle == nil, jobs.current == nil else { return nil }
        for c in state.open {
            let (w, d) = giver(c)
            guard let q = people[w], q.state == .stand, dist(q.pos, p.pos) < 2.4, dist(q.pos, d.stand) < 6,
                // right in front of the door it is the counter's turn
                !jobs.district.counters.contains(where: { jobs.open($0.1) && dist($0.0.stand, p.pos) < dist(q.pos, p.pos) })
            else { continue }
            if g.heat > 0 { return L("Semez d’abord la police", "Lose the police first") }
            if pressed { start(c) }
            return "\(jobs.use) " + Story.talk(w)
        }
        return nil
    }

    /// one line at the top of the screen: what to do now, or that one may try again
    var objective: String {
        func clock(_ s: Int) -> String { String(format: " · %d:%02d", s / 60, s % 60) }
        if now != nil {
            guard M.active, M.step < M.steps.count else { return "" }
            let s = M.steps[M.step].text()
            return M.clock.map { s + clock(Int($0)) } ?? s
        }
        if again != nil { return L("\(more) Recommencer la mission", "\(more) Try the mission again") + clock(Int(againT.rounded(.up))) }
        return ""
    }
    private var more: String { g.input.controller ? "↑" : "J" }

    // MARK: beginning and end

    func start(_ c: Chapter) {
        if jobs.current != nil { jobs.cancel() }
        again = nil
        now = c
        offer = nil
        other = nil
        jobs.progress.welcome.stage = 5
        jobs.welcome = ""
        M.waypoint = nil
        M.route = []
        if g.player.weapon != .fists { g.setWeapon(.fists) }
        M.start(mission(c))
    }

    /// The chapter card shows the person who gives the job. Return false if it cannot open yet.
    func card(_ m: Missions.Mission) -> Bool {
        guard let c = now else { return false }
        // two lines as equal as the words allow
        let words = m.title.split(whereSeparator: { $0 == " " || $0 == "\u{a0}" }).map(String.init)
        let cuts = (1..<max(2, words.count)).map { [words.prefix($0).joined(separator: " "), words.dropFirst($0).joined(separator: " ")] }
        let lines = cuts.min { abs($0[0].count - $0[1].count) < abs($1[0].count - $1[1].count) }!.filter { !$0.isEmpty }
        var small: String?
        // what the French say
        if !french {
            french = true
            small = "« " + m.title + " »"
            french = false
        }
        let n = (Chapter.allCases.firstIndex(of: c) ?? 0) + 1
        return g.card.show(
            g, lines, small: small, chapter: L("Chapitre \(n)", "Chapter \(n)"), note: m.sub() + ".", giver: people[giver(c).0])
    }
    /// called by Missions when the last step is done
    func finished() {
        guard let c = now else { return }
        state.done.append(c)
        over()
        g.save(automatic: true)
    }
    /// called by Missions when a step has failed, and when she wakes up somewhere else
    func failed() {
        guard let c = now else { return }
        over()
        again = c
        againT = 45
    }
    private func over() {
        now = nil
        offer = nil
        other = nil
        load = nil
        jobs.carry()
        quiet = 1
    }
    /// how much of the usual traffic is on the streets
    var quiet: Float = 1

    /// back to whoever gave the mission, and straight into it
    private func retry(_ c: Chapter) {
        if g.player.vehicle != nil { g.exitCar(force: true) }
        let d = giver(c).1, at = d.stand + d.out * 1.3
        town.arrive(at)
        g.player.pos = at
        g.player.heading = headingOf(-d.out)
        g.yaw = g.player.heading
        g.player.hp = 100
        g.heat = 0
        g.unseen = 0
        g.rest()
        g.scene.cut = true
        g.popT = 0
        look = 0
        attend()
        start(c)
    }

    func reset(_ saved: StoryState?) {
        if now != nil { M.clean() }
        over()
        again = nil
        state = saved ?? StoryState()
        for w in people.keys { forget(w) }
        called = false
        played = 0
    }

    /// 15 000 € or €15,000
    static func euros(_ n: Int) -> String {
        var s = String(abs(n)), i = s.count - 3
        while i > 0 {
            s.insert(french ? "\u{a0}" : ",", at: s.index(s.startIndex, offsetBy: i))
            i -= 3
        }
        return french ? s + "\u{a0}€" : "€" + s
    }

    // MARK: signs

    /// a plate that stands out from the wall beside a door, readable from both sides
    private func hang(_ text: String, _ d: TownDoor, _ ground: V3, _ up: Float) {
        let m = Mesh(), gold = V3(0.74, 0.55, 0.22), side = perp(d.out), at = d.p + side * 1.35
        let wide: Float = 0.44
        m.bx(-wide, wide, -0.19, 0.19, -0.014, 0.014, .iron, gold)
        for s: Float in [-1, 1] { m.box(V3(0, 0, s * 0.012), V3(wide * 2 - 0.04, 0.34, 0.008), .iron, ground) }
        m.text(text, "Didot-Bold", V3(0, 0, 0.018), cap: 0.11, maxW: wide * 2 - 0.12, .iron, gold, l: 2)
        let plate = m.geo()
        let y = d.y + up
        for s: Float in [-1, 1] {
            let n = Node(geometry: plate)
            n.simdPosition = v3(at + d.out * 0.58 + side * s * 0.014, y)
            n.simdOrientation = simd_quatf(angle: headingOf(side * s), axis: V3(0, 1, 0))
            n.castsShadow = s > 0
            n.isHidden = true
            signs.append(n)
            g.scene.rootNode.addChildNode(n)
        }
        let arm = Mesh()
        arm.bx(-0.013, 0.013, 0.20, 0.226, 0, 1.04, .iron, V3(0.05, 0.05, 0.055))
        let n = Node(geometry: arm.geo())
        n.simdPosition = v3(at, y)
        n.simdOrientation = simd_quatf(angle: headingOf(d.out), axis: V3(0, 1, 0))
        n.isHidden = true
        signs.append(n)
        g.scene.rootNode.addChildNode(n)
    }

    /// Gustave rings when the game is new, so that nobody has to look for the beginning.
    func ring() {
        guard !called, now == nil, state.done.isEmpty else { return }
        called = true
        M.say([
            (
                1,
                L(
                    "Zélie ? Passe au Zinc Doré. Rue Saint-André-des-Arts. C’est urgent.",
                    "Zélie? Come to the Zinc Doré. Rue Saint-André-des-Arts. It’s urgent.")
            ),
            (0, L("Urgent comme une fuite, ou urgent comme un banquier ?", "Urgent like a leak, or urgent like a banker?")),
            (1, L("Comme un banquier.", "Like a banker."))
        ])
    }
}

// MARK: building blocks for the missions of the town

extension Story {
    typealias Step = Missions.Step
    typealias Line = (Int, String)

    /// goes on as soon as E is pressed within reach of a place, on foot
    func hand(
        _ text: @escaping @autoclosure () -> String, _ verb: @escaping @autoclosure () -> String, _ at: @escaping () -> V2,
        reach: Float = 2.3,
        pace: Float? = nil, then: @escaping () -> Void = {}
    ) -> Step {
        var done = false
        return Step(
            text: text,
            enter: { [unowned self] in
                done = false
                M.target = at()
                M.radius = reach
                if let k = pace { M.clock = ceil(M.pathLen(g.player.pos, at()) / k) + 35 }
            },
            tick: { [unowned self] _ in
                if done {
                    then()
                    return .done
                }
                let p = at()
                M.target = p
                let near = g.player.vehicle == nil && dist(g.player.pos, p) < reach && g.player.downT <= 0
                offer = near ? (jobs.use + " " + verb(), { done = true }) : nil
                return .run
            })
    }

    /// a meal for somebody behind a door, who opens once she stands there
    func serve(_ text: @escaping @autoclosure () -> String, _ d: TownDoor, _ who: Who = .stranger, _ words: @escaping () -> [Line]) -> Step
    {
        var s = hand(text(), L("Livrer · ", "Deliver · ") + d.address, { d.stand + d.out * 0.9 }, pace: 6.5) { [unowned self] in
            say(words())
            g.audio.oneShot(.cash, vol: 0.35)
        }
        let enter = s.enter, tick = s.tick
        var host: Ped?
        s.enter = { [unowned self] in
            load = .meal
            jobs.carry()
            enter()
        }
        s.tick = { [unowned self] dt in
            if host == nil && dist(g.player.pos, d.stand) < 30 {
                if who == .stranger {
                    let q = g.spawnPed(.civ, d.p + d.out * 0.45, headingOf(d.out), who: d.number % g.looks.count)
                    stand(q)
                    q.hp = 100
                    M.actors.append(q)
                    host = q
                } else {
                    host = bring(who, d.p + d.out * 0.45)
                }
            }
            return tick(dt)
        }
        return s
    }

    /// two ways to go on: E takes the first, J the second
    func choose(
        _ text: @escaping @autoclosure () -> String, _ a: @escaping @autoclosure () -> String, _ b: @escaping @autoclosure () -> String,
        then: @escaping (Bool) -> Void
    ) -> Step {
        var first: Bool?
        return Step(
            text: text,
            enter: { [unowned self] in
                first = nil
                M.target = nil
            },
            tick: { [unowned self] _ in
                if let f = first {
                    offer = nil
                    other = nil
                    then(f)
                    return .done
                }
                let j = g.input.controller ? "↑" : "J"
                offer = ("\(jobs.use) \(a())    \(j) \(b())", { first = true })
                other = { first = false }
                return .run
            })
    }

    /// whoever is after her in a car gives up when they have not been near for a while
    func shake(_ text: @escaping @autoclosure () -> String, _ cars: @escaping () -> [Vehicle], keep: (() -> Vehicle?)? = nil) -> Step {
        var far: Float = 0
        return Step(
            text: text,
            enter: { [unowned self] in M.target = nil },
            tick: { [unowned self] dt in
                if let c = keep?(), c.dead { return .fail(L("La voiture est détruite.", "The car is wrecked.")) }
                let p = g.player.pos, after = cars().filter { !$0.dead && $0.driver != nil }
                for v in after {
                    v.driver!.goal = p
                    v.driver!.limit = clampf(12 + dist(v.pos, p) * 0.12, 13, 23)
                }
                let near = after.map { dist($0.pos, p) }.min() ?? 999
                far = near > 110 ? far + dt : 0
                if after.isEmpty || far > 3 {
                    for v in after {
                        v.driver!.mode = .cruise
                        v.mission = false
                        v.driver!.path = []
                        v.driver!.edge = -1
                    }
                    return .done
                }
                return .run
            })
    }

    /// a car of the story at the kerb: in the parking place nearest to `p`, or beside the lane where there is none
    func park(_ kind: Kind, _ colour: Int, _ p: V2, within: Float = 70) -> Vehicle {
        let two = kind == .scooter
        let i = g.city.slots.indices.filter { dist(g.city.slots[$0].p, p) < within && (g.city.slots[$0].kind == 3) == two }
            .min { dist(g.city.slots[$0].p, p) < dist(g.city.slots[$1].p, p) }
        if let i {
            let s = g.city.slots[i]
            return M.car(kind, colour, s.p, s.h)
        }
        let s = g.roadSpot(p)
        return M.car(kind, colour, s.0 + perp(headingVec(s.1)) * (two ? 2.2 : 1.5), s.1)
    }

    /// somebody who comes after her in a car
    func chaser(_ kind: Kind, _ colour: Int, _ p: V2) -> Vehicle {
        let s = g.roadSpot(p), v = M.car(kind, colour, s.0, s.1)
        v.driver = Driver(.chase, seed: v.id)
        v.driver!.limit = 15
        v.driver!.goal = g.player.pos
        return v
    }

    func say(_ l: [Line]) { M.say(l) }

    /// moves the clock on to an hour of the evening, unless it is already later
    func dusk(_ hour: Float) {
        guard g.sky.hour > 5 && g.sky.hour < hour else { return }
        g.sky.hour = hour
        g.sky.stale = true
    }
}

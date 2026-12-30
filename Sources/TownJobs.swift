import Foundation
import simd

extension Parcel {
    var title: String {
        switch self {
        case .letters: return L("Courrier · à pied ou à deux roues", "Letters · on foot or on two wheels")
        case .cake: return L("Gâteau fragile", "Fragile cake")
        case .meal: return L("Repas chaud", "Hot meal")
        case .crate: return L("Caisse · voiture requise", "Crate · car required")
        }
    }
}

final class Delivery {
    let kind: Parcel, stops: [TownDoor]
    var index = 0, knocks = 0, fell = false
    var cooldown: Float = 0, left: Float = 0, limit: Float = 0, metres: Float = 0
    var trees = [[Int]]()
    var cargoFrom: V2?, unloaded: V2?
    var door: TownDoor { stops[index] }
    var pay: Int {
        let base = [24, 19, 16, 30][kind.rawValue] + Int(metres / 16)
        return kind == .cake ? max(0, base - knocks * max(5, base / 4)) : base
    }
    var tip: Int {
        let full = max(4, pay / 4)
        if kind == .crate {
            guard left > 0 else { return 0 }
            // A sturdy crate can take a knock. A late arrival still earns a smaller tip.
            return full / (1 + knocks) / (left >= limit * 0.25 ? 1 : 2)
        }
        return knocks == 0 && left > limit * 0.25 ? full : 0
    }

    init(_ kind: Parcel, _ stops: [TownDoor]) {
        self.kind = kind
        self.stops = stops
    }
}

final class TownJobs {
    let district: TownRounds
    unowned let town: Town
    unowned let g: Game
    var progress = TownProgress()
    var current: Delivery?
    var line = "", welcome = ""
    var use: String { g.input.controller ? "Y" : "E" }
    private let worker = DispatchQueue(label: "Paname.coursier", qos: .userInitiated)
    private var waypoint: V2?
    private var routedFrom: V2?, driving = false, revision = 0
    var focus = 0, watched: Float = 0
    var repair: (Vehicle, Int, Float)?
    var quote: (V2, Int)?
    var parcel: Node?, wrapping = [Parcel: Geo](), selection = 0
    var posts = [Int]()
    var greetings = [Int: Float]()
    var nearby = Set<Int>()
    private let lights: Set<V2>
    var staff: [Int: Ped] = [:]
    var firstCounter: V2?
    weak var repaired: Vehicle?
    var signs = [Node]()
    private var checkPeople: Float = 0

    init(_ g: Game, _ t: Town, _ district: TownRounds) {
        self.g = g
        town = t
        self.district = district
        lights = Set(t.file.nodes.filter(\.lights).map { TownMend.m($0.p) })
        prepare()
    }

    func reset(_ saved: TownProgress?) {
        end("")
        repair = nil
        repaired = nil
        firstCounter = nil
        selection = 0
        quote = nil
        line = ""
        welcome = ""
        watched = 0
        focus = 0
        progress = saved ?? TownProgress()
        if saved == nil { progress.welcome.stage = 5 }
    }

    func start(_ counter: TownDoor, _ kind: Parcel) {
        let used = Set(progress.recent.joined())
        var choices = district.doors.filter { !used.contains($0.address) && dist($0.stand, counter.stand) > 70 }
        var stops = [TownDoor](), p = counter.stand
        var rng = RNG(UInt64(progress.completed) &+ UInt64(used.count) * 23 &+ UInt64(counter.p.x.bitPattern))
        for _ in 0..<(kind == .letters ? 3 : 1) {
            guard !choices.isEmpty else { return }
            choices.sort { dist($0.p, p) < dist($1.p, p) }
            let d = choices.remove(at: rng.i(min(choices.count, kind == .crate ? 18 : 6)))
            stops.append(d)
            p = d.stand
        }
        progress.recent = Array(progress.recent.suffix(5)) + [stops.map(\.address)]
        progress.welcome.stage = 5
        welcome = ""
        firstCounter = nil
        let job = Delivery(kind, stops)
        current = job
        waypoint = g.missions.waypoint
        target()
        if g.player.weapon != .fists { g.setWeapon(.fists) }
        carry()
        let paths = district.paths, graph = town.graph, lights = lights
        // Distance includes one-way detours for the van and every crossing on a letter round.
        worker.async { [weak self, g] in
            var stops = job.stops.count + 1
            var trees = [[Int]](), length: Float = 0, from = counter.stand
            for d in job.stops {
                guard let i = paths.nearest(d.stand) else { break }
                let tree = paths.tree(i)
                let road = kind == .crate ? TownGraph.Finder(graph).way(from, d.stand) : paths.way(from, d.stand, tree)
                guard let road else { break }
                for (a, b) in zip(road, road.dropFirst()) { length += dist(a, b) }
                if kind == .crate {
                    // Several surveyed nodes can share the same traffic light.
                    var last: V2?
                    for p in road where lights.contains(p) {
                        if last.map({ dist($0, p) > 20 }) ?? true { stops += 1 }
                        last = p
                    }
                }
                trees.append(tree)
                from = d.stand
            }
            let result = (trees, length, stops)
            g.later {
                guard let self, self.current === job else { return }
                guard result.0.count == job.stops.count else { return self.cancel() }
                job.trees = result.0
                job.metres = result.1
                if kind == .crate {
                    let budget = job.metres * 3.6 / 22 + 25 * Float(result.2)
                    job.limit = ceil(budget / 0.75)
                } else {
                    let speed: Float = [2.5, 1.75, 4.2][kind.rawValue]
                    job.limit = ceil(job.metres / speed) + [60, 35, 23][kind.rawValue]
                }
                job.left = job.limit
                self.navigate()
            }
        }
    }

    func target() {
        revision += 1
        routedFrom = nil
        g.missions.waypoint = current?.door.stand ?? waypoint
        g.missions.route = []
        g.missions.routeT = 0
        g.missions.nowhere = false
        checkPeople = 0
    }

    func navigate() {
        guard let job = current, !job.trees.isEmpty else { return }
        let car = g.player.vehicle != nil, p = g.player.vehicle?.pos ?? g.player.pos
        if let from = routedFrom, driving == car && dist(from, p) < 8 { return }
        if driving != car { g.missions.route = [] }
        driving = car
        routedFrom = p
        revision += 1
        let id = revision, dest = job.door.stand, tree = job.trees[job.index], paths = district.paths, graph = town.graph
        worker.async { [weak self, g] in
            let path = car ? TownGraph.Finder(graph).way(p, dest) : paths.way(p, dest, tree)
            let route = TownLead.thin(TownLead.thin(path ?? [], 0.45), to: 190)
            g.later {
                guard self?.revision == id else { return }
                g.missions.route = route
                g.missions.nowhere = path == nil
            }
        }
    }

    func handOver(_ job: Delivery) {
        if job.trees.isEmpty { return }
        if job.kind == .crate && (job.unloaded.map { dist($0, job.door.p) > 38 } ?? true) {
            g.hud.toast(
                L("Transportez la caisse en voiture et garez-vous près de la porte.", "Drive the crate here and park near the door."))
            return
        }
        if job.index + 1 < job.stops.count {
            job.index += 1
            target()
            g.audio.oneShot(.ding, vol: 0.35)
            return
        }
        let bonus = job.tip, amount = job.pay + bonus
        g.player.money += amount
        progress.completed += 1
        let tip = bonus > 0 ? L("dont \(bonus) € de pourboire", "including a €\(bonus) tip") : L("Merci !", "Thank you!")
        end(L("Livré · \(amount) € · ", "Delivered · €\(amount) · ") + tip)
        g.audio.oneShot(.cash, vol: 0.6)
        checkpoint()
    }

    var slowestSave = 0.0, snapshots = 0
    func checkpoint() {
        let start = Town.clock
        defer {
            slowestSave = max(slowestSave, (Town.clock - start) * 1000)
            snapshots += 1
        }
        g.save(automatic: true)
    }

    func cancel() { end(L("Livraison annulée.", "Delivery cancelled.")) }

    func end(_ note: String) {
        guard current != nil else { return }
        current = nil
        carry()
        target()
        line = ""
        if !note.isEmpty { g.hud.toast(note) }
    }

    func bump() {
        guard let job = current, job.cooldown <= 0 else { return }
        job.knocks += 1
        job.cooldown = 1
        if job.kind == .cake { g.hud.toast(L("Gâteau abîmé · paiement \(job.pay) €", "Cake damaged · you’ll earn €\(job.pay)")) }
    }

    private func advance(_ job: Delivery, _ dt: Float) {
        if job.limit > 0 {
            job.left -= dt
            if job.left <= 0 { return end(L("Temps écoulé. Livraison annulée.", "Time’s up. Delivery cancelled.")) }
        }
        let p = g.player
        job.cooldown -= dt
        let down = p.downT > 0 || p.tumble != nil || p.vehicle?.fallen == true
        if down && !job.fell { bump() }
        job.fell = down
        if let v = p.vehicle {
            if job.kind == .letters && v.kind != .scooter && v.bike < 0 {
                return end(
                    L(
                        "Livraison annulée. Le courrier se livre à pied ou à deux roues.",
                        "Delivery cancelled. Take letters on foot or on two wheels."))
            }
            if job.kind == .crate {
                if v.kind == .scooter || v.kind == .bus || v.bike >= 0 { return cancel() }
                if job.cargoFrom == nil { job.cargoFrom = v.pos }
                if dist(job.cargoFrom!, v.pos) > 25 { job.unloaded = v.pos }
            }
        } else {
            job.cargoFrom = nil
        }
        carry()
    }

    func update(_ dt: Float, _ hits: Set<String>) {
        guard !g.player.gone else { return }
        let p = g.player
        if let job = current {
            advance(job, dt)
        }
        tend(dt)
        checkPeople -= dt
        if checkPeople <= 0 {
            checkPeople = 0.2
            attend()
        }
        if !progress.welcome.finished {
            let nearest = district.counters.filter { open($0.1) }.min { dist($0.0.stand, p.pos) < dist($1.0.stand, p.pos) }?.0
            let begins = g.story.flatMap { $0.state.done.isEmpty ? $0.nearest?.1 : nil }
            welcome = progress.welcome.step(g, dt, hits.contains("job"), begins ?? nearest, g.input.controller, story: begins != nil)
            firstCounter = progress.welcome.stage == 4 && begins == nil ? nearest?.stand : nil
            if progress.welcome.finished { checkpoint() }
        }
        discover(dt)
        if hits.contains("job"), p.vehicle == nil, cafe() != nil {
            let jobs = current == nil && district.counters.contains { open($0.1) && close($0.0) }
            selection = selection >= 3 ? (jobs ? 0 : 1) : (jobs ? selection + 1 : max(2, selection + 1))
        }
        service(dt)
        line = prompt()
        if line.isEmpty { line = notice() }
        if line.isEmpty { line = welcome }
    }
}

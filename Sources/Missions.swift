import Foundation
import simd

var french = (Locale.preferredLanguages.first ?? "en").hasPrefix("fr")
func L(_ f: String, _ e: String) -> String { french ? f : e }

final class Missions {
    enum Res { case run, done, fail(String) }
    struct Step {
        var text: () -> String
        var enter: () -> Void = {}
        var tick: (Float) -> Res
    }
    struct Mission {
        // The player can change language while a mission is paused.
        var name: () -> String
        var title: String { name() }
        var sub: () -> String
        var giver: Int
        var at: V2
        var reward: Int
        var intro: () -> [(Int, String)]
        var steps: () -> [Step]
        var win: () -> [(Int, String)] = { [] }
    }
    static let bistro = V2(-95, 135)
    static let names = ["Zélie", "Tonton Gustave", "Madame Vesper", "Le Baron", "…"]
    static let gustave: Look = {
        var l = Look()
        l.top = V3(0.10, 0.20, 0.42)
        l.legs = V3(0.10, 0.18, 0.36)
        l.hair = V3(0.62, 0.60, 0.57)
        l.hat = 1
        l.build = 1.2
        l.person = "m14"
        l.who = Crowd.gustave
        return l
    }()
    static let vesper: Look = {
        var l = Look()
        l.top = V3(0.28, 0.08, 0.32)
        l.legs = V3(0.06, 0.05, 0.07)
        l.coat = true
        l.hair = V3(0.72, 0.70, 0.68)
        l.scarf = V3(0.85, 0.80, 0.68)
        l.build = 0.92
        l.person = "f14"
        l.who = Crowd.vesper
        return l
    }()
    unowned let g: Game
    var list: [Mission] = [], index = 0
    var current: Mission? = nil, steps: [Step] = [], step = 0, side = false
    var lines: [(Int, String)] = [], lineT: Float = 0
    var target: V2? = nil, radius: Float = 3, clock: Float? = nil, noHeat = false, freeze = false, place = "", count: Float = 0
    var cars: [Vehicle] = [], actors: [Ped] = [], item: Node? = nil
    var giver: Ped? = nil, waypoint: V2? = nil, route: [V2] = [], routeT: Float = 0, nowhere = false,
        cooldown: Float = 0, jobs = 0
    var bistro = V2(0, 0), garage = V2(0, 0), shop = V2(0, 0)
    var lastFail = ""
    var active: Bool { current != nil }
    var objective: String {
        active && step < steps.count
            ? steps[step].text()
            : (index < list.count
                ? L("Rejoignez ", "Meet ") + Missions.names[max(1, list[index].giver)]
                    + L(" à son triangle sur la carte", " at the triangle on the map") : "")
    }
    /// in the real town: where the mission leads, or the player's own mark
    var goal: V2? { target ?? waypoint }
    /// the place the way was last looked for: something that moves is not looked for anew at every metre
    var asked: V2?
    var gps: V2? { target ?? waypoint ?? (active || index >= list.count ? nil : list[index].at) }

    init(_ game: Game) {
        g = game
        bistro = g.walkSpot(Missions.bistro)
        garage = g.walkSpot(V2(420, 40))
        shop = g.walkSpot(V2(-290, -480))
        if City.town == nil { write() }  // the real town has its own story, see Story
    }

    // MARK: building blocks
    func pathLen(_ a: V2, _ b: V2) -> Float {
        let r = g.city.roads.route(a, b)
        var s: Float = 0
        for i in 1..<max(1, r.count) { s += dist(r[i - 1], r[i]) }
        return max(s, dist(a, b))
    }
    func go(
        _ t: @escaping @autoclosure () -> String, _ p: V2, r: Float = 4, foot: Bool = false, car: (() -> Vehicle?)? = nil,
        pace: Float? = nil, then: @escaping () -> Void = {}
    ) -> Step {
        Step(
            text: t,
            enter: { [unowned self] in
                target = p
                radius = r
                if let k = pace { clock = pathLen(g.player.pos, p) / k + 14 }
            },
            tick: { [unowned self] _ in
                let P = g.player
                if let c = car?() {
                    if c.dead { return .fail(L("La voiture est détruite.", "The car is wrecked.")) }
                    target = P.vehicle === c ? p : c.pos
                    if P.vehicle !== c { return .run }
                }
                if foot && P.vehicle != nil { return .run }
                if dist(P.pos, p) < r + (P.vehicle == nil ? 0 : 3) && len(P.velocity) < (foot ? 99 : 7) {
                    then()
                    return .done
                }
                return .run
            })
    }
    func board(_ t: @escaping @autoclosure () -> String, _ v: @escaping () -> Vehicle?, then: @escaping () -> Void = {}) -> Step {
        Step(
            text: t, enter: { [unowned self] in radius = 2.6 },
            tick: { [unowned self] _ in
                guard let c = v() else { return .fail("") }
                if c.dead { return .fail(L("Le véhicule est détruit.", "The vehicle is wrecked.")) }
                target = c.pos
                if g.player.vehicle === c {
                    then()
                    return .done
                }
                return .run
            })
    }
    func lose() -> Step {
        Step(
            text: { L("Semez la police", "Lose the police") }, enter: { [unowned self] in target = nil },
            tick: { [unowned self] _ in g.heat <= 0 ? .done : .run })
    }
    func beat(_ t: @escaping @autoclosure () -> String, _ setup: @escaping () -> Void) -> Step {
        Step(
            text: t, enter: setup,
            tick: { [unowned self] _ in
                let left = actors.filter { $0.role != .friend && $0.hp > 0 }
                target = left.first?.pos
                radius = 1
                return left.isEmpty ? .done : .run
            })
    }
    func car(_ k: Kind, _ c: Int, _ p: V2, _ h: Float) -> Vehicle {
        g.vehicles.removeAll { v in
            if v !== g.player.vehicle && !v.mission && dist(v.pos, p) < 6.5 {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        let v = g.spawnCar(k, c, p, h)
        v.mission = true
        cars.append(v)
        return v
    }
    func thug(_ p: V2, armed: Bool, role: Ped.Role = .goon) {
        let q = g.spawnPed(role, p, headingOf(g.player.pos - p))
        q.mission = true
        q.pos = g.city.resolve(p, 0.4)?.0 ?? p
        if armed { g.arm(q) }
        actors.append(q)
    }
    func say(_ l: [(Int, String)]) {
        lines = l
        lineT = 0
    }

    // MARK: flow
    func start(_ m: Mission, side s: Bool = false) {
        current = m
        side = s
        noHeat = false
        clock = nil
        count = 0
        place = ""
        step = 0
        steps = m.steps()  // steps may switch the police off, so build them last
        if !s {
            say(m.intro())
            // before the first step moves anybody
            if !(g.story?.card(m) ?? false) { g.hud.banner(m.title, m.sub(), 3.2) }
            g.audio.music.sting("mission")
        }
        steps[0].enter()
    }
    func finish() {
        guard let m = current else { return }
        g.player.money += m.reward
        g.stats.kills += 0
        if !g.audio.music.sting("done") { g.audio.oneShot(.win) }
        let l = m.win()
        if !l.isEmpty { say(l) }
        let paid = g.story?.now?.pays ?? 0, left = (g.story?.state.debt ?? 0) - paid
        let gain =
            paid > 0
            ? L("ardoise −\(Story.euros(paid)) · reste \(Story.euros(left))", "debt −\(Story.euros(paid)) · \(Story.euros(left)) left")
            : (m.reward > 0 ? L("+\(m.reward) €", "+€\(m.reward)") : "")
        g.hud.banner(
            side ? L("LIVRÉ !", "DELIVERED!") : L("MISSION RÉUSSIE", "MISSION COMPLETE"),
            m.title + (gain.isEmpty ? "" : "  ·  " + gain), 4)
        if !side {
            index += 1
            g.player.hp = 100
        } else {
            jobs += 1
        }
        clean()
        cooldown = 3
        if let s = g.story { return s.finished() }
        g.save()
    }
    func fail(_ why: String) {
        if !active { return }
        lastFail = why
        if !g.player.gone {
            g.hud.banner(L("MISSION ÉCHOUÉE", "MISSION FAILED"), why, 3.6, style: .failed)
            if !g.audio.music.sting("failed") { g.audio.oneShot(.fail) }
        }
        clean()
        cooldown = 4
        lines = []
        g.story?.failed()
    }
    func clean() {
        for v in cars {
            v.mission = false
            if v.driver?.mode == .race || v.driver?.mode == .flee {
                v.driver!.mode = .flee
                v.driver!.limit = 14
            }
        }
        for a in actors {
            a.mission = false
            if a.role == .goon || a.role == .boss {
                a.timer = 20
                if a.hp > 0 { a.out = true }
            } else if a.role == .civ, a.state == .stand, !a.removed {
                // whoever took a meal goes in again
                g.removePed(a)
            }
        }
        cars = []
        actors = []
        item?.removeFromParentNode()
        item = nil
        current = nil
        steps = []
        target = nil
        clock = nil
        noHeat = false
        freeze = false
        place = ""
    }
    func reset() {
        clean()
        index = 0
        lines = []
        waypoint = nil
    }
    func exploded(_ v: Vehicle) {}

    /// what is being said, line by line
    func talk(_ dt: Float, _ hits: Set<String>) {
        if let l = lines.first {
            lineT += dt
            if lineT > 1.5 + Float(l.1.count) * 0.05 || (hits.contains("return") && lineT > 0.25) {
                lines.removeFirst()
                lineT = 0
            }
        }
    }
    /// the step of the running mission
    func play(_ dt: Float) {
        if let c = clock {
            clock = c - dt
            if c - dt <= 0 {
                clock = nil
                fail(L("Trop tard : c’est froid.", "Too late: it's cold."))
            }
        }
        if active, step < steps.count {
            switch steps[step].tick(dt) {
            case .run: break
            case .fail(let w): fail(w)
            case .done:
                g.audio.oneShot(.ding, vol: 0.8)
                step += 1
                clock = nil
                if step >= steps.count {
                    finish()
                } else {
                    target = nil
                    steps[step].enter()
                }
            }
        }
    }

    func update(_ dt: Float, _ hits: Set<String>) {
        cooldown -= dt
        talk(dt, hits)
        play(dt)
        if !active, index < list.count {
            let m = list[index]
            if giver == nil && dist(m.at, g.player.pos) < 85 && m.giver > 0 {
                let l: Look = m.giver == 1 ? Missions.gustave : Missions.vesper
                let q = g.spawnPed(.friend, m.at + V2(0.9, 0.6), 0, look: l)
                q.mission = true
                q.state = .stand
                q.pos = g.city.resolve(q.pos, 0.4)?.0 ?? q.pos
                giver = q
            }
            if cooldown < 0, g.mode == .play, dist(m.at, g.player.pos) < (g.player.vehicle == nil ? 2.4 : 5.5), len(g.player.velocity) < 8 {
                if g.heat > 0 {
                    g.hud.toast(L("Semez d’abord la police.", "Lose the police first."))
                    cooldown = 4
                } else {
                    start(m)
                }
            }
        }
        if let q = giver {
            if q.removed {
                giver = nil
            } else {
                if dist(q.pos, g.player.pos) < 14 { q.heading += wrapPi(headingOf(g.player.pos - q.pos) - q.heading) * min(1, dt * 5) }
                if dist(q.pos, g.player.pos) > 100 || (active && dist(q.pos, g.player.pos) > 45)
                    || (!active && index < list.count && dist(q.pos, list[index].at) > 8 && dist(q.pos, g.player.pos) > 30)
                {
                    q.mission = false
                    g.removePed(q)
                    g.peds.removeAll { $0 === q }
                    giver = nil
                }
            }
        }
        navigate(dt)
    }

    // MARK: courier jobs
    func quickJob() {
        if active || g.mode != .play { return }
        if g.heat > 0 {
            g.hud.toast(L("Semez d’abord la police.", "Lose the police first."))
            return
        }
        var p = bistro
        for _ in 0..<40 {
            let b = g.city.blocks[g.rng.i(g.city.blocks.count)]
            if b.loop.isEmpty { continue }
            let q = b.loop[0], d = dist(q, g.player.pos)
            if d > 320 && d < 850 {
                p = q
                break
            }
        }
        let d = pathLen(g.player.pos, p), pay = Int(40 + d * 0.16)
        let what = [
            L("une soupe à l’oignon", "onion soup"), L("douze huîtres", "a dozen oysters"), L("un canelé tiède", "a warm canelé"),
            L("la blanquette du jour", "today's veal stew"), L("un plateau de fromages", "a cheese board"),
            L("un vol-au-vent", "a vol-au-vent")
        ][g.rng.i(6)]
        start(
            Mission(
                name: { L("Livraison", "Delivery") }, sub: { "" }, giver: 0, at: p, reward: pay, intro: { [] },
                steps: { [unowned self] in [go(L("Livrez \(what)", "Deliver \(what)"), p, r: 3.5, pace: 9.5)] }), side: true)
        g.hud.toast(L("Livraison acceptée · \(what)  ·  \(pay) €", "Delivery accepted · \(what)  ·  €\(pay)"))
    }

    // MARK: story
    func write() {
        let R = g.city.roads
        let drops = [g.walkSpot(V2(-330, 60)), g.walkSpot(V2(-10, 205)), g.walkSpot(V2(170, -140))]
        // 1 — deliveries
        list.append(
            Mission(
                name: { "SERVICE COMPRIS" }, sub: { L("Trois plats, un scooter", "Three dishes, one scooter") }, giver: 1, at: bistro,
                reward: 150,
                intro: {
                    [
                        (
                            1,
                            L(
                                "Zélie ! Le Baron a racheté toutes nos dettes. Il veut le Zinc Doré.",
                                "Zélie! The Baron bought up all our debts. He wants the Zinc Doré.")
                        ),
                        (
                            0,
                            L(
                                "Il aura un café, et tiède. Qu’est-ce qu’on a en commande ?",
                                "He can have a coffee, and a lukewarm one. What's on the order pad?")
                        ),
                        (
                            1,
                            L(
                                "Trois plats chauds. Prends la Moustique, et ne renverse rien.",
                                "Three hot dishes. Take the Moustique, and don't spill anything.")
                        )
                    ]
                },
                steps: { [unowned self] in
                    let s = g.roadSpot(bistro)
                    let v = car(.scooter, 3, s.0 + perp(headingVec(s.1)) * 1.6, s.1)
                    return [
                        board(L("Montez sur le scooter", "Get on the scooter"), { v }),
                        go(L("Livrez le bœuf bourguignon à Saint-Germain", "Take the beef stew to Saint-Germain"), drops[0], pace: 7),
                        go(L("Livrez le soufflé au Quartier Latin", "Take the soufflé to the Latin Quarter"), drops[1], pace: 7),
                        go(L("Livrez l’île flottante dans le Marais", "Take the floating island to the Marais"), drops[2], pace: 7)
                    ]
                },
                win: {
                    [
                        (4, L("Encore chaud ! Vous direz merci à la cuisine.", "Still hot! Thank the kitchen for me.")),
                        (0, L("Je suis aussi la cuisine.", "I'm also the kitchen."))
                    ]
                }))
        // 2 — the car
        list.append(
            Mission(
                name: { "CARTE GRISE" }, sub: { L("Une voiture mal garée", "A badly parked car") }, giver: 1, at: garage, reward: 400,
                intro: {
                    [
                        (
                            1,
                            L(
                                "Le Baron laisse sa Fronde GT près de l’Opéra, clés dessus.",
                                "The Baron leaves his Fronde GT near the Opéra, keys in it.")
                        ),
                        (0, L("Par arrogance ?", "Out of arrogance?")),
                        (1, L("Par habitude. Personne n’ose. Toi, si.", "Out of habit. Nobody dares. You do."))
                    ]
                },
                steps: { [unowned self] in
                    let s = g.roadSpot(V2(-250, -600))
                    let v = car(.sport, 3, s.0 + perp(headingVec(s.1)) * 1.4, s.1)
                    let home = g.garages[0]
                    return [
                        board(
                            L("Volez la Fronde GT du Baron", "Steal the Baron's Fronde GT"), { v },
                            then: { [unowned self] in
                                g.heat = 30
                                g.unseen = 0
                                g.audio.scene?.alarm(v)
                                say([(0, L("Elle démarre au quart de tour. L’alarme aussi.", "She starts first time. So does the alarm."))])
                            }),
                        lose(),
                        go(L("Ramenez la Fronde au garage de Gustave", "Bring the Fronde to Gustave's garage"), home, r: 5, car: { v })
                    ]
                },
                win: {
                    [
                        (
                            1,
                            L(
                                "Quelle ligne… Une couche de peinture et elle n’a jamais existé.",
                                "What lines… One coat of paint and she never existed.")
                        )
                    ]
                }))
        // 3 — the race
        let startLine = V2(-880, -530), cps = [V2(-540, -392), V2(-335, -540), V2(255, -405), V2(362, -8)].map { g.roadSpot($0).0 }
        list.append(
            Mission(
                name: { "TOUR DE MANÈGE" }, sub: { L("De l’Étoile à la Bastille", "From the Étoile to the Bastille") }, giver: 1,
                at: g.walkSpot(V2(-900, -555)), reward: 600,
                intro: {
                    [
                        (
                            1,
                            L(
                                "Les chauffeurs du Baron courent ce soir. La mise : mille balles.",
                                "The Baron's drivers are racing tonight. A thousand on the table.")
                        ),
                        (0, L("Et si je gagne ?", "And if I win?")),
                        (1, L("On rembourse le boucher. Et on les humilie.", "We pay the butcher. And we embarrass them."))
                    ]
                },
                steps: { [unowned self] in
                    let e = R.nearestEdge(startLine)!, ed = R.edges[e.0], a = R.nodes[ed.a].p, b = R.nodes[ed.b].p
                    let d = simd_dot(b - a, cps[0] - a) > 0 ? norm(b - a) : norm(a - b), h = headingOf(d), o = perp(d), c0 = e.1
                    g.vehicles.removeAll { v in
                        if v !== g.player.vehicle && dist(v.pos, c0) < 70 && v.driver != nil {
                            v.node.removeFromParentNode()
                            return true
                        }
                        return false
                    }
                    let mine = car(.sport, 5, c0 + o * 6.1, h),
                        rivals = [
                            car(.sport, 1, c0 + o * 2.4, h), car(.sedan, 1, c0 + o * 9.7, h), car(.sport, 8, c0 + o * 2.4 - d * 8, h)
                        ]
                    var cp = 0, rc = [0, 0, 0], fin = 0
                    let line: [V2] = {
                        var out: [V2] = [c0 + d * 20]
                        for k in cps {
                            let r = R.route(out.last!, k)
                            out += r.count > 2 ? Array(r.dropFirst().dropLast()) : []
                            out.append(k)
                        }
                        return out
                    }()
                    return [
                        board(
                            L("Montez dans la Fronde verte", "Get in the green Fronde"), { mine },
                            then: { [unowned self] in
                                noHeat = true
                                freeze = true
                                count = 3.99
                                lines = []
                            }),
                        Step(
                            text: { L("Préparez-vous…", "Get ready…") },
                            enter: { [unowned self] in
                                target = cps[0]
                                radius = 9
                            },
                            tick: { [unowned self] dt in
                                let o = Int(count)
                                count -= dt
                                if Int(count) != o || o == 3 && count + dt == 3.99 { g.audio.oneShot(.tick) }
                                if count <= 1 {
                                    count = 0
                                    freeze = false
                                    g.audio.oneShot(.horn, vol: 0.8)
                                    g.hud.banner(L("PARTEZ !", "GO!"), "", 1.2)
                                    for (i, v) in rivals.enumerated() {
                                        v.driver = Driver(.race, seed: v.id)
                                        v.driver!.limit = 26
                                        v.driver!.follow(line.map { $0 + V2(Float(i - 1) * 1.2, Float(i - 1) * 1.2) })
                                    }
                                    return .done
                                }
                                return .run
                            }),
                        Step(
                            text: { L("Passez les points de contrôle", "Hit the checkpoints") },
                            enter: { [unowned self] in
                                target = cps[0]
                                radius = 9
                            },
                            tick: { [unowned self] _ in
                                let P = g.player
                                target = cps[min(cp, cps.count - 1)]
                                if mine.dead && P.vehicle == nil { return .fail(L("Votre voiture est détruite.", "Your car is wrecked.")) }
                                // metres still to drive
                                func left(_ p: V2, _ k: Int) -> Float {
                                    if k >= cps.count { return -1 }
                                    var d = dist(p, cps[k])
                                    for j in k..<(cps.count - 1) { d += dist(cps[j], cps[j + 1]) }
                                    return d
                                }
                                let me = left(P.pos, cp)
                                var pos = 1
                                for (i, v) in rivals.enumerated() {
                                    if rc[i] < cps.count, dist(v.pos, cps[rc[i]]) < (rc[i] == cps.count - 1 ? 15 : 26) {
                                        rc[i] += 1
                                        if rc[i] == cps.count {
                                            fin += 1
                                            v.driver?.limit = 9
                                            v.driver?.mode = .flee
                                        }
                                    }
                                    let l = left(v.pos, rc[i])
                                    if l < me { pos += 1 }
                                    if rc[i] < cps.count {
                                        v.driver?.limit =
                                            l < me ? clampf(25.5 - (me - l) * 0.05, 16, 25.5) : clampf(25.5 + (l - me) * 0.03, 25.5, 34)
                                    }
                                }
                                place = "\(pos)/4"
                                if dist(P.pos, cps[cp]) < 15 && P.vehicle != nil {
                                    cp += 1
                                    g.audio.oneShot(.ding)
                                    if cp == cps.count {
                                        return fin == 0
                                            ? .done : .fail(L("Vous finissez \(fin + 1)e.", "You finished in place \(fin + 1)."))
                                    }
                                }
                                return .run
                            })
                    ]
                },
                win: { [(0, L("Vous direz au Baron que le service était rapide.", "Tell the Baron the service was quick."))] }))
        // 4 — the van
        list.append(
            Mission(
                name: { "FUMÉE NOIRE" }, sub: { L("Le fourgon du Baron", "The Baron's van") }, giver: 1, at: bistro, reward: 700,
                intro: {
                    [
                        (
                            1,
                            L(
                                "Son fourgon ramasse l’argent des bistrots, autour de la gare du Nord.",
                                "His van collects money from the bistros, around the Gare du Nord.")
                        ),
                        (0, L("Plus de fourgon, plus de collecte.", "No van, no collection.")),
                        (
                            1,
                            L(
                                "Tiens. C’était à ton grand-père. Ne le dis pas à ta mère.",
                                "Here. It was your grandfather's. Don't tell your mother.")
                        )
                    ]
                },
                steps: { [unowned self] in
                    g.player.hasPistol = true
                    g.player.ammo += 36
                    if g.player.vehicle == nil { g.setWeapon(.pistol) }
                    let s = g.roadSpot(V2(60, -690))
                    let v = car(.van, 1, s.0, s.1)
                    v.driver = Driver(.cruise, seed: v.id)
                    if let e = R.nearestEdge(s.0) { v.driver!.start(g.city, e.0, to: R.edges[e.0].b, lane: 0) }
                    return [
                        Step(
                            text: { L("Trouvez le fourgon noir", "Find the black van") },
                            tick: { [unowned self] _ in
                                target = v.pos
                                radius = 3
                                if v.dead { return .done }
                                return dist(v.pos, g.player.pos) < 45 ? .done : .run
                            }),
                        Step(
                            text: { L("Détruisez le fourgon", "Destroy the van") },
                            enter: {
                                self.say([
                                    (0, L("Bonsoir messieurs. Contrôle technique.", "Evening, gentlemen. Roadworthiness inspection."))
                                ])
                            },
                            tick: { [unowned self] _ in
                                target = v.dead ? nil : v.pos
                                if v.health < 92 && v.driver?.mode == .cruise { v.driver!.mode = .flee }
                                if v.driver?.mode == .flee { v.driver!.limit = clampf(21 - (dist(v.pos, g.player.pos) - 30) * 0.08, 7, 19) }
                                return v.dead ? .done : .run
                            }),
                        lose()
                    ]
                },
                win: { [(1, L("On voyait la fumée depuis la cuisine. Joli.", "We could see the smoke from the kitchen. Nice."))] }))
        // 5 — the painting
        // made once: the store for shapes never shrinks, and she may have to try more than once
        let canvas = { () -> Geo? in
            let mm = Mesh()
            mm.box(V3(0, 0, 0), V3(0.95, 1.2, 0.07), .gold, V3(1, 0.75, 0.32))
            mm.box(V3(0, 0, 0), V3(0.78, 1.02, 0.09), .plain, V3(0.10, 0.12, 0.14))
            mm.box(V3(0, -0.22, 0), V3(0.5, 0.5, 0.1), .plain, V3(0.33, 0.10, 0.30))
            mm.lathe(V3(0, 0.05, 0), [V2(0.01, 0), V2(0.16, 0.12), V2(0.17, 0.26), V2(0.01, 0.38)], 10, .plain, V3(0.86, 0.68, 0.55))
            mm.beam(V3(-0.3, -1.3, -0.1), V3(0, 0.7, -0.05), 0.05, .plain, V3(0.35, 0.22, 0.12))
            mm.beam(V3(0.3, -1.3, -0.1), V3(0, 0.7, -0.05), 0.05, .plain, V3(0.35, 0.22, 0.12))
            return mm.geo()
        }()
        let art = g.city.resolve(V2(-222, -266), 1.2)?.0 ?? V2(-222, -266)
        list.append(
            Mission(
                name: { "VERNISSAGE" }, sub: { L("Un tableau à décrocher", "A painting to take down") }, giver: 2, at: shop, reward: 900,
                intro: {
                    [
                        (
                            2,
                            L(
                                "Le Baron expose ce soir au Louvre un portrait volé. Le mien.",
                                "Tonight at the Louvre the Baron is showing a stolen portrait. Mine.")
                        ),
                        (0, L("Il est ressemblant ?", "Is it a good likeness?")),
                        (
                            2,
                            L(
                                "Hélas. Rapportez-le, et je vous dirai où il cache l’acte du bistro.",
                                "Alas. Bring it back and I'll tell you where he hides the bistro's deed.")
                        )
                    ]
                },
                steps: { [unowned self] in
                    let n = Node(geometry: canvas)
                    n.simdPosition = v3(art, City.ground(art) + 1.45)
                    g.scene.rootNode.addChildNode(n)
                    item = n
                    var up = false
                    return [
                        Step(
                            text: { L("Prenez le tableau dans la cour du Louvre", "Take the painting from the Louvre courtyard") },
                            enter: { [unowned self] in
                                target = art
                                radius = 1.4
                            },
                            tick: { [unowned self] _ in
                                if !up && dist(g.player.pos, art) < 34 {
                                    up = true
                                    for k in 0..<3 { thug(art + headingVec(Float(k) * 2.1 + 0.4) * 4, armed: false) }
                                    say([(3, L("Mademoiselle, on ne touche pas aux œuvres.", "Mademoiselle, one does not touch the art."))])
                                }
                                if dist(g.player.pos, art) < 1.8 && g.player.vehicle == nil {
                                    item?.removeFromParentNode()
                                    item = nil
                                    g.heat = max(g.heat, 50)
                                    g.unseen = 0
                                    g.audio.oneShot(.cash)
                                    return .done
                                }
                                return .run
                            }),
                        lose(), go(L("Rapportez le tableau à Madame Vesper", "Bring the painting to Madame Vesper"), shop, r: 3)
                    ]
                },
                win: {
                    [
                        (
                            2,
                            L(
                                "Quelle mine affreuse. J’adore. L’acte est sous la tour Eiffel, avec lui.",
                                "What a dreadful face. I love it. The deed is under the Eiffel Tower, with him.")
                        )
                    ]
                }))
        // 6 — finale
        let ground = g.city.resolve(V2(-958, -88), 1)?.0 ?? V2(-958, -88)
        list.append(
            Mission(
                name: { "L’ADDITION" }, sub: { L("Le Baron passe à la caisse", "The Baron settles up") }, giver: 1, at: bistro,
                reward: 2500,
                intro: {
                    [
                        (
                            1,
                            L(
                                "Il t’attend au pied de la tour Eiffel. Avec du monde.",
                                "He's waiting at the foot of the Eiffel Tower. With company.")
                        ),
                        (0, L("Garde le four chaud.", "Keep the oven hot.")),
                        (
                            1,
                            L(
                                "Prends des munitions. On ne sait jamais.",
                                "Take some bullets. You never know.")
                        )
                    ]
                },
                steps: { [unowned self] in
                    g.player.hasPistol = true
                    g.player.ammo += 48
                    noHeat = true
                    var getaway: Vehicle!
                    return [
                        go(
                            L("Rejoignez la tour Eiffel", "Get to the Eiffel Tower"), ground, r: 24,
                            then: { [unowned self] in
                                say([
                                    (
                                        3,
                                        L(
                                            "La serveuse ! Vous m’apportez les clés du bistro ?",
                                            "The waitress! Have you brought me the keys to the bistro?")
                                    ), (0, L("Je vous apporte l’addition.", "I've brought you the bill."))
                                ])
                            }),
                        beat(
                            L("Neutralisez les hommes du Baron", "Take out the Baron's men"),
                            { [unowned self] in
                                for k in 0..<6 { thug(ground + headingVec(Float(k) * 1.05) * (9 + Float(k % 3) * 3), armed: k % 2 == 0) }
                            }),
                        Step(
                            text: { L("Percutez la voiture du Baron", "Ram the Baron's car") },
                            enter: { [unowned self] in
                                let s = g.roadSpot(ground + V2(60, 40))
                                getaway = car(.sedan, 1, s.0, s.1)
                                getaway.driver = Driver(.flee, seed: getaway.id)
                                getaway.driver!.limit = 17
                                if let e = R.nearestEdge(s.0) { getaway.driver!.start(g.city, e.0, to: R.edges[e.0].b, lane: 0) }
                                let q = g.roadSpot(ground + V2(30, 60))
                                _ = car(.sport, 5, q.0, q.1)
                                say([
                                    (3, L("Chauffeur ! Démarrez ! DÉMARREZ !", "Driver! Go! GO!")),
                                    (0, L("La Fronde verte fera l’affaire.", "That green Fronde will do nicely."))
                                ])
                            },
                            tick: { [unowned self] _ in
                                target = getaway.pos
                                radius = 3
                                getaway.driver?.limit = clampf(20 - (dist(getaway.pos, g.player.pos) - 30) * 0.08, 7, 19)
                                if getaway.health < 40 || getaway.dead { return .done }
                                return .run
                            }),
                        beat(
                            L("Réglez vos comptes avec le Baron", "Settle the score with the Baron"),
                            { [unowned self] in
                                getaway.driver = nil
                                getaway.throttle = 0
                                getaway.health = max(getaway.health, 36)
                                thug(getaway.pos - perp(getaway.fwd) * 2.4, armed: false, role: .boss)
                                say([
                                    (
                                        3,
                                        L(
                                            "Ma voiture ! Vous savez ce que coûte cette voiture ?",
                                            "My car! Do you know what that car costs?")
                                    ), (0, L("Je vous fais la note.", "I'll put it on your tab."))
                                ])
                            }),
                        go(L("Rapportez l’acte au Zinc Doré", "Bring the deed home to the Zinc Doré"), bistro, r: 3.5)
                    ]
                },
                win: {
                    [
                        (1, L("C’est signé. Le Zinc Doré est à nous.", "It's signed. The Zinc Doré is ours.")),
                        (0, L("Alors on ouvre. Table pour deux ?", "Then we open. Table for two?")),
                        (1, L("Paris est à toi, Zélie. Et la vaisselle aussi.", "Paris is yours, Zélie. So are the dishes."))
                    ]
                }))
    }
}

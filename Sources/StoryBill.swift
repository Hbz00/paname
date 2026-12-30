import Foundation
import simd

/// "The Bill": the Baron has bought up the debts of Gustave's bistro, the Zinc Doré. Zélie works them off, and then brings him the bill.
extension Story {
    func mission(_ c: Chapter) -> Missions.Mission {
        let (who, d) = giver(c)
        func make(
            _ title: @autoclosure @escaping () -> String, _ sub: String, _ reward: Int, _ intro: [Line], _ steps: @escaping () -> [Step],
            _ win: @escaping () -> [Line] = { [] }
        ) -> Missions.Mission {
            .init(name: title, sub: { sub }, giver: who.rawValue, at: d.stand, reward: reward, intro: { intro }, steps: steps, win: win)
        }
        switch c {
        case .service:
            return make(
                L("SERVICE COMPRIS", "SERVICE INCLUDED"), L("Trois repas, un scooter", "Three meals, one scooter"), 60,
                [
                    (
                        1,
                        L(
                            "Le Baron a racheté l’ardoise du Zinc. Cinquante mille euros.",
                            "The Baron has bought up the bistro’s debts. Fifty thousand euros.")
                    ),
                    (0, L("Et dans la caisse ?", "And in the till?")),
                    (
                        1,
                        L(
                            "Trois commandes. Prends le scooter, et ne laisse rien refroidir.",
                            "Three orders. Take the scooter, and don’t let anything go cold.")
                    )
                ], { [unowned self] in service() })
        case .payer:
            return make(
                L("MAUVAIS PAYEUR", "LATE PAYER"), L("Une berline à reprendre", "A saloon to take back"), 0,
                (state.done.contains(.parked)
                    ? [
                        (
                            3,
                            L(
                                "On m’a volé ma Fronde. Devant le Sénat. Vous n’avez rien vu ?",
                                "Somebody stole my Fronde. Outside the Senate. You didn’t see anything?")
                        ),
                        (0, L("Elle était de quelle couleur ?", "What colour was it?"))
                    ] : [])
                    + [
                        (
                            3,
                            L(
                                "Monsieur Lenoir me doit un an de loyer. Sa berline dort rue de Tournon.",
                                "Mr Lenoir owes me a year’s rent. His saloon sleeps on Rue de Tournon.")
                        ),
                        (0, L("Et si monsieur Lenoir n’est pas d’accord ?", "And if Mr Lenoir doesn’t agree?")),
                        (3, L("Il ne sera pas d’accord.", "He won’t."))
                    ], payer,
                {
                    [
                        (
                            3,
                            L(
                                "Quinze mille de moins. Vous voyez, la finance, c’est simple.",
                                "Fifteen thousand less. You see, finance is simple.")
                        )
                    ]
                })
        case .race:
            return make(
                L("TOUR DE JARDIN", "ROUND THE GARDEN"), L("Le Luxembourg, la nuit", "The Luxembourg, by night"), 0,
                [
                    (
                        3,
                        L(
                            "Ce soir on tourne autour du Luxembourg. Un seul tour. J’ai misé sur vous.",
                            "Tonight they race round the Luxembourg. A single lap. My money is on you.")
                    ),
                    (0, L("Et si je perds ?", "And if I lose?")),
                    (3, L("Ne perdez pas.", "Don’t."))
                ], race,
                {
                    [
                        (
                            3,
                            L(
                                "Encore quinze mille d’effacés. Je m’attache à vous, c’est fâcheux.",
                                "Another fifteen thousand gone. I’m growing fond of you, which is unfortunate.")
                        )
                    ]
                })
        case .parked:
            return make(
                L("MAL GARÉE", "BADLY PARKED"), L("La Fronde du Baron", "The Baron’s Fronde"), 0,
                [
                    (
                        2,
                        L(
                            "Le Baron laisse sa Fronde près du Sénat. Personne n’ose la verbaliser.",
                            "The Baron leaves his Fronde near the Senate. Nobody dares to ticket it.")
                    ),
                    (0, L("Et vous, vous aimeriez qu’elle disparaisse.", "And you would like it to disappear.")),
                    (
                        2,
                        L(
                            "Vingt mille euros, comptant. Moi, je ne prends pas d’intérêts.",
                            "Twenty thousand euros, cash. I don’t charge interest.")
                    )
                ], parked,
                {
                    [
                        (
                            2,
                            L(
                                "Vingt mille. Vous avez du goût, Zélie. Nous nous reverrons.",
                                "Twenty thousand. You have taste, Zélie. We’ll meet again.")
                        )
                    ]
                })
        case .debt:
            return make(
                L("L’ARDOISE", "THE SLATE"), L("Cinquante mille, comptés deux fois", "Fifty thousand, counted twice"), 0,
                [
                    (1, L("Tout y est. Cinquante mille. J’ai compté deux fois.", "It’s all there. Fifty thousand. I counted twice.")),
                    (0, L("Je les lui porte, et on n’en parle plus.", "I’ll take it to him, and that’s the end of it.")),
                    (1, L("Avec lui, on en parle toujours.", "With him, it never is."))
                ], debt)
        case .closing:
            return make(
                L("HEURE DE FERMETURE", "CLOSING TIME"), L("Le fourgon du soir", "The evening van"), 0,
                [
                    (
                        2,
                        L(
                            "Chaque soir, un fourgon ramasse l’argent du Baron. Cent cinquante mille.",
                            "Every evening a van collects the Baron’s money. A hundred and fifty thousand.")
                    ),
                    (1, L("Il rentre par les quais, ou par le boulevard Raspail.", "It goes home by the river, or by Boulevard Raspail.")),
                    (0, L("Alors il ne rentrera pas.", "Then it isn’t going home."))
                ], closing,
                {
                    [
                        (
                            2,
                            L(
                                "Je garde l’argent au frais jusqu’à demain. Dormez bien.",
                                "I’ll keep the money somewhere cool until tomorrow. Sleep well.")
                        ),
                        (1, L("Joli sourire. Ça ne me dit rien de bon.", "Lovely smile. I don’t like it one bit."))
                    ]
                })
        case .bill:
            return make(
                L("L’ADDITION", "THE BILL"), L("Au pied de la tour Montparnasse", "At the foot of the Montparnasse tower"), 0,
                [
                    (
                        1,
                        L(
                            "Vesper nous a vendus. Le plan, l’argent, tout. Elle est avec lui.",
                            "Vesper sold us out. The plan, the money, everything. She’s with him.")
                    ),
                    (0, L("Où ça ?", "Where?")),
                    (
                        1,
                        L(
                            "Au pied de la tour Montparnasse. Avec du monde. Prends des munitions.",
                            "At the foot of the Montparnasse tower. With company. Take some bullets.")
                    )
                ], bill)
        }
    }

    // MARK: 1, three hot meals

    private func service() -> [Step] {
        let v = park(.scooter, 3, places.bistro.stand, within: 45)
        return [
            M.board(L("Montez sur le scooter de Gustave", "Get on Gustave’s scooter"), { v }),
            serve(L("Livrez la blanquette · ", "Deliver the veal stew · ") + self.places.first.address, places.first) {
                [
                    (4, L("Encore chaude ! Vous avez volé ?", "Still hot! Did you fly?")),
                    (0, L("Le scooter, non. Le temps, un peu.", "The scooter, no. A little time, yes."))
                ]
            },
            serve(L("Livrez le soufflé · ", "Deliver the soufflé · ") + self.places.second.address, places.second) {
                [(4, L("Il tient encore debout ! C’est de la sorcellerie.", "It’s still standing! That’s witchcraft."))]
            },
            serve(L("Livrez le dernier repas · ", "Deliver the last meal · ") + self.places.baron.address, places.baron, .baron) {
                [
                    (
                        3,
                        L(
                            "Chaud. De l’autre bout du quartier. Vous conduisez comme une voleuse.",
                            "Hot. From the far end of the quarter. You drive like a thief.")
                    ),
                    (0, L("Je conduis comme quelqu’un qui n’a pas eu de pourboire.", "I drive like someone who hasn’t been tipped.")),
                    (
                        3,
                        L(
                            "L’ardoise de votre oncle, c’est moi. Travaillez pour moi et je l’efface.",
                            "Your uncle’s debt belongs to me. Work for me and I’ll wipe it clean.")
                    ),
                    (0, L("Sinon ?", "Or else?")),
                    (
                        3,
                        L(
                            "Sinon je fais du Zinc Doré un parking. Revenez me voir.",
                            "Or else the Zinc Doré becomes a car park. Come and see me.")
                    ),
                    (
                        2,
                        L(
                            "Zélie ? Le Baron m’a pris quelque chose, à moi aussi. 30, rue de Seine.",
                            "Zélie? The Baron took something from me as well. 30, Rue de Seine.")
                    )
                ]
            }
        ]
    }

    // MARK: 2, the jobs of the two bosses

    private func payer() -> [Step] {
        let v = park(.sedan, 1, V2(1366, 700)), home = places.garage
        var after: [Vehicle] = []
        return [
            M.board(L("Reprenez la berline de monsieur Lenoir · Rue de Tournon", "Take back Mr Lenoir’s saloon · Rue de Tournon"), { v }) {
                [unowned self] in
                say([
                    (4, L("Hé ! Ma voiture ! Gérard, démarre !", "Hey! My car! Gérard, start the engine!")),
                    (0, L("Bonjour monsieur Lenoir. C’est pour le loyer.", "Morning, Mr Lenoir. It’s about the rent."))
                ])
                after = [chaser(.hatch, 5, v.pos - v.fwd * 45)]
            },
            shake(L("Semez monsieur Lenoir", "Shake off Mr Lenoir"), { after }, keep: { v }),
            M.go(
                L("Garez la berline devant le garage · ", "Park the saloon outside the garage · ") + home.street, ramp,
                r: 9, car: { v })
        ]
    }

    private func parked() -> [Step] {
        let v = park(.sport, 1, places.senate, within: 110), home = places.garage
        return [
            M.board(L("Volez la Fronde du Baron · près du Sénat", "Steal the Baron’s Fronde · near the Senate"), { v }) { [unowned self] in
                g.heat = max(g.heat, 34)
                g.unseen = 0
                g.audio.scene?.alarm(v)
                say([(0, L("Elle démarre au quart de tour. L’alarme aussi.", "She starts first time. So does the alarm."))])
            },
            M.lose(),
            M.go(
                L("Garez la Fronde devant le garage · ", "Park the Fronde outside the garage · ") + home.street, ramp,
                r: 9, car: { v })
        ]
    }

    /// the corners of the garden: Guynemer, Vaugirard, Médicis, Saint-Michel, Auguste-Comte
    static let lap = [
        V2(1020, 847), V2(1312, 768), V2(1531, 877), V2(1584, 1100), V2(1532, 1241), V2(1437, 1339), V2(1240, 1319), V2(1000, 1219)
    ]
    func lapLine() -> [V2] {
        let start = g.city.roads.nearestEdge(places.baron.stand)!.1
        return [start] + streets([start] + Story.lap + [start]) + [start]
    }

    /// down the middle of the roadway from place to place. Nobody minds the one-way signs tonight.
    func streets(_ stops: [V2]) -> [V2] {
        let R = g.city.roads
        var out: [V2] = [], at: Int?
        var next: [Int: [Int]] = [:]
        let lo = stops.reduce(stops[0]) { simd_min($0, $1) } - 260, hi = stops.reduce(stops[0]) { simd_max($0, $1) } + 260
        for (i, e) in R.edges.enumerated() where !e.dead {
            let p = R.nodes[e.a].p
            if p.x < lo.x || p.y < lo.y || p.x > hi.x || p.y > hi.y { continue }
            next[e.a, default: []].append(i)
            next[e.b, default: []].append(i)
        }
        for (from, to) in zip(stops, stops.dropFirst()) {
            guard let s = R.nearestEdge(from), let t = R.nearestEdge(to) else { continue }
            var far: [Int: Float] = [:], came: [Int: Int] = [:], open = Set<Int>()
            for n in at.map({ [$0] }) ?? [R.edges[s.0].a, R.edges[s.0].b] {
                far[n] = dist(R.nodes[n].p, from)
                open.insert(n)
            }
            let ends = [R.edges[t.0].a, R.edges[t.0].b]
            while let n = open.min(by: { far[$0]! < far[$1]! }), !ends.contains(n) {
                open.remove(n)
                for e in next[n] ?? [] {
                    let m = R.other(e, n), d = far[n]! + R.edgeLen(e)
                    if d < far[m] ?? .infinity {
                        far[m] = d
                        came[m] = e
                        open.insert(m)
                    }
                }
            }
            guard var n = open.filter(ends.contains).min(by: { far[$0]! < far[$1]! }) else { continue }
            // on past the place itself, so that the next stretch goes the same way
            var way: [(Int, Int)] = []
            let last = R.other(t.0, n)
            way.append((t.0, n))
            while let e = came[n] {
                n = R.other(e, n)
                way.append((e, n))
            }
            at = last
            for (e, n) in way.reversed() {
                let a = R.nodes[n].p, b = R.nodes[R.other(e, n)].p, L = dist(a, b), d = norm(b - a)
                let mid = perp(d) * (R.edges[e].a == n ? R.edges[e].shift : -R.edges[e].shift)
                out += (L > 16 ? [6, L - 6] : [L / 2]).map { a + d * $0 + mid }
            }
        }
        return out
    }

    private func race() -> [Step] {
        dusk(23)
        let line = lapLine(), a = line[0], ahead = line.first { dist($0, a) > 25 } ?? V2(1010, 1042), d = norm(ahead - a), o = perp(d)
        var far: [Float] = [0]
        for i in 1..<line.count { far.append(far[i - 1] + dist(line[i - 1], line[i])) }
        quiet = 0.1
        g.vehicles.removeAll { v in
            guard v !== g.player.vehicle, v.driver?.mode == .cruise else { return false }
            v.node.removeFromParentNode()
            return true
        }
        let h = headingOf(d), mine = M.car(.sport, 5, a + d * 2 + o * 1.9, h)
        let rivals = [(Kind.sport, 3, V2(2, -1.9)), (.sedan, 1, V2(-5, 1.9)), (.hatch, 4, V2(-5, -1.9))].map {
            M.car($0.0, $0.1, a + d * $0.2.x + o * $0.2.y, h)
        }
        for v in rivals { v.locked = true }  // somebody sits in them
        /// metres driven along the lap, looked for near the last place so that no corner can be cut
        var at = [Float](repeating: 0, count: 4), over = 0
        func along(_ p: V2, _ last: Float) -> Float {
            var best = last, bd: Float = 26
            for i in 1..<line.count where far[i] > last - 20 && far[i - 1] < last + 90 {
                let (q, _) = closestOnSeg(line[i - 1], line[i], p), e = dist(q, p)
                if e < bd {
                    bd = e
                    best = far[i - 1] + dist(line[i - 1], q)
                }
            }
            return best
        }
        let whole = far.last!
        func spot(_ m: Float) -> (V2, V2) {
            let i = min(line.count - 1, max(1, far.firstIndex { $0 >= m } ?? line.count - 1)), d = norm(line[i] - line[i - 1])
            return (line[i - 1] + d * (m - far[i - 1]), d)
        }
        // a rival that got caught where nobody looks goes on a little further along, as police cars do
        let jams = rivals.map { _ in Pursuit() }
        func free(_ i: Int) {
            let v = rivals[i]
            guard jams[i].stalled(v.pos, g.time, visible: g.patrolSeen(v.pos, v.fwd)) else { return }
            for m in stride(from: at[i + 1] + 8, to: min(at[i + 1] + 60, whole - 30), by: 4) {
                let (p, d) = spot(m)
                if g.city.resolve(p, 1.3) != nil || g.patrolSeen(p, d) || g.vehicles.contains(where: { $0 !== v && dist($0.pos, p) < 6 }) {
                    continue
                }
                v.pos = p
                v.heading = headingOf(d)
                v.land(g.city, g.wet)
                v.vel = d * 8
                v.old = v.c
                v.driver!.follow([p] + line[(far.firstIndex { $0 > m + 4 } ?? line.count - 1)...])
                at[i + 1] = m
                return
            }
        }
        return [
            M.board(L("Montez dans la Fronde", "Get in the Fronde"), { mine }) { [unowned self] in
                M.noHeat = true
                M.freeze = true
                M.count = 3.99
            },
            Step(
                text: { L("Préparez-vous…", "Get ready…") },
                tick: { [unowned self] dt in
                    let o = Int(M.count)
                    M.count -= dt
                    if Int(M.count) != o { g.audio.oneShot(.tick) }
                    guard M.count <= 1 else { return .run }
                    M.count = 0
                    M.freeze = false
                    g.audio.oneShot(.horn, vol: 0.8)
                    g.hud.banner(L("PARTEZ !", "GO!"), "", 1.2)
                    for v in rivals {
                        v.driver = Driver(.race, seed: v.id)
                        v.driver!.limit = 17
                        v.driver!.follow(line)
                    }
                    return .done
                }),
            Step(
                text: { L("Faites le tour du Luxembourg", "Once round the Luxembourg") },
                tick: { [unowned self] _ in
                    if mine.dead { return .fail(L("Votre voiture est détruite.", "Your car is wrecked.")) }
                    let p = g.player.pos
                    if g.player.vehicle != nil { at[0] = along(p, at[0]) }
                    if dist(p, mine.pos) > 220 { return .fail(L("Vous avez quitté la course.", "You left the race.")) }
                    var place = 1
                    for (i, v) in rivals.enumerated() where at[i + 1] < whole {
                        at[i + 1] = along(v.pos, at[i + 1])
                        if v.driver != nil { free(i) }
                        // whoever leads takes it easier, whoever is behind does not give up
                        let lead = at[i + 1] - at[0]
                        v.driver?.limit = clampf(16.5 - lead * 0.03 + Float(i) * 0.4, 11, 21)
                        if at[i + 1] > whole - 8 || v.driver?.done == true {
                            at[i + 1] = whole
                            over += 1
                            v.driver = nil
                            v.throttle = 0
                            v.hand = true
                        }
                    }
                    for x in at.dropFirst() where x > at[0] { place += 1 }
                    M.place = "\(place)/4   \(Int(at[0] / whole * 100)) %"
                    // the map shows the way a little ahead
                    let next =
                        line.indices.first { far[$0] > at[0] + 60 && ($0 == line.count - 1 || far[$0] > at[0] + 110) } ?? line.count - 1
                    M.target = line[next]
                    if at[0] < whole - 12 {
                        return over == 0 ? .run : .fail(L("Un autre a passé la ligne avant vous.", "Somebody else crossed the line first."))
                    }
                    return over == 0 ? .done : .fail(L("Vous finissez \(over + 1)e.", "You finished in place \(over + 1)."))
                })
        ]
    }

    // MARK: 3, the debt

    private func debt() -> [Step] {
        let d = places.baron, shed = places.garage
        var after: [Vehicle] = []
        return [
            Step(
                text: { L("Portez l’argent au Baron · ", "Take the money to the Baron · ") + d.address },
                enter: { [unowned self] in M.target = d.stand },
                tick: { [unowned self] _ in dist(g.player.pos, d.stand) < 45 ? .done : .run }),
            hand(L("Payez le Baron", "Pay the Baron"), L("Payer 50 000 €", "Pay €50,000"), { [unowned self] in meet(.baron, post(d)) }) {
                [unowned self] in
                say([
                    (3, L("Cinquante mille. Et les intérêts ?", "Fifty thousand. And the interest?")),
                    (0, L("Quels intérêts ?", "What interest?")),
                    (
                        3,
                        L(
                            "Cinquante mille de plus. Le Zinc Doré est à moi depuis ce matin.",
                            "Another fifty thousand. The Zinc Doré has been mine since this morning.")
                    ),
                    (3, L("Messieurs, raccompagnez mademoiselle.", "Gentlemen, see the young lady out."))
                ])
            },
            Step(
                text: { L("Écoutez le Baron", "Hear the Baron out") }, enter: { [unowned self] in M.target = nil },
                tick: { [unowned self] _ in M.lines.count > 1 ? .run : .done }),
            Step(
                text: { L("Fuyez en voiture", "Get away in a car") },
                enter: { [unowned self] in
                    for k in 0..<3 { M.thug(d.stand + d.out * 3 + perp(d.out) * (Float(k) * 3 + 6), armed: false) }
                },
                tick: { [unowned self] _ in
                    let near = M.actors.contains { $0.role == .goon && $0.hp > 0 }
                    guard g.player.vehicle != nil || !near || dist(g.player.pos, d.stand) > 60 else { return .run }
                    after = [chaser(.sedan, 1, g.player.pos - headingVec(g.player.heading) * 55)]
                    return .done
                }),
            shake(L("Semez les hommes du Baron", "Shake off the Baron’s men"), { after }),
            Step(
                text: { L("Retrouvez Gustave au garage · ", "Meet Gustave at the garage · ") + shed.street },
                enter: { [unowned self] in M.target = shed.stand },
                tick: { [unowned self] _ in dist(g.player.pos, shed.stand) < 35 ? .done : .run }),
            hand(
                L("Parlez à Gustave", "Talk to Gustave"), Story.talk(.gustave),
                { [unowned self] in meet(.gustave, post(shed)) }
            ) { [unowned self] in
                g.player.hasPistol = true
                g.player.ammo += 36
                say([
                    (
                        1,
                        L(
                            "Ils ont changé les serrures. Quarante ans de service, et une pancarte.",
                            "They changed the locks. Forty years of service, and a cardboard sign.")
                    ),
                    (0, L("Il lui faut une addition.", "He needs to see the bill.")),
                    (
                        1,
                        L(
                            "Tiens. C’était à ton grand-père. Ne le dis pas à ta mère.",
                            "Here. It was your grandfather’s. Don’t tell your mother.")
                    )
                ])
            }
        ]
    }

    // MARK: 4, the van

    /// where the van comes from and goes to: along the river, or down the boulevard
    static let ways = [
        [V2(1838, 239), V2(1616, 25), V2(1426, -147), V2(1290, -160)], [V2(631, 670), V2(687, 935), V2(738, 1224), V2(782, 1539)]
    ]

    private func closing() -> [Step] {
        dusk(21.5)
        g.player.hasPistol = true
        g.player.ammo = max(g.player.ammo, 36)
        var river = true, van: Vehicle!, stood: Float = 0, line: [V2] = [], crew = 0
        func way() -> [V2] { Story.ways[river ? 0 : 1] }
        return [
            choose(
                L("Où attendre le fourgon ?", "Where will you wait for the van?"),
                L("Les quais, larges et surveillés", "The river: wide, and watched"),
                L("Raspail, étroit et gardé", "Raspail: narrow, and guarded")
            ) { river = $0 },
            Step(
                text: {
                    river
                        ? L("Attendez le fourgon · Quai des Grands-Augustins", "Wait for the van · Quai des Grands-Augustins")
                        : L("Attendez le fourgon · Boulevard Raspail", "Wait for the van · Boulevard Raspail")
                },
                enter: { [unowned self] in
                    M.target = g.roadSpot(way()[1]).0
                    crew = river ? 2 : 3
                },
                tick: { [unowned self] _ in
                    guard dist(g.player.pos, M.target!) < 40 else { return .run }
                    let R = g.city.roads
                    line = [g.roadSpot(way()[0]).0]
                    for k in way().dropFirst() { line += R.route(line.last!, g.roadSpot(k).0).dropFirst() }
                    van = M.car(.van, 1, line[0], headingOf(line.dropFirst().first { dist($0, line[0]) > 6 }! - line[0]))
                    van.driver = Driver(.race, seed: van.id)
                    van.driver!.limit = 8
                    van.driver!.follow(line)
                    say([(0, L("Le voilà. Noir, blindé, ponctuel.", "Here it comes. Black, armoured, on time."))])
                    return .done
                }),
            Step(
                text: { L("Arrêtez le fourgon : bloquez-le ou percutez-le", "Stop the van: block it or ram it") },
                tick: { [unowned self] dt in
                    M.target = van.pos
                    let away = dist(van.pos, g.player.pos)
                    if van.driver?.done == true || away > 420 { return .fail(L("Le fourgon est rentré.", "The van got home.")) }
                    if van.health < 96 { van.driver?.limit = 13 }
                    stood = abs(van.speed) < 1 && away < 25 ? stood + dt : 0
                    guard van.dead || van.health < 62 || stood > 2.5 else { return .run }
                    van.driver = nil
                    van.throttle = 0
                    van.hand = true
                    for k in 0..<crew {
                        M.thug(van.pos + perp(van.fwd) * (k % 2 == 0 ? 2.4 : -2.4) - van.fwd * Float(k) * 1.4, armed: k < 2)
                    }
                    if g.player.vehicle == nil { g.setWeapon(.pistol) }
                    return .done
                }),
            M.beat(L("Neutralisez les convoyeurs", "Take out the guards"), {}),
            hand(
                L("Videz le fourgon", "Empty the van"), L("Prendre les sacs", "Take the bags"), { van.pos - van.fwd * (van.hl + 0.9) },
                reach: 2.6
            ) { [unowned self] in
                g.heat = max(g.heat, river ? 74 : 48)
                g.unseen = 0
                g.audio.oneShot(.cash, vol: 0.8)
                say([(0, L("Cent cinquante mille. Et la sirène est offerte.", "A hundred and fifty thousand. The siren is on the house."))])
            },
            M.lose(),
            Step(
                text: { [unowned self] in L("Rapportez l’argent au garage · ", "Bring the money to the garage · ") + places.garage.street },
                enter: { [unowned self] in M.target = places.garage.stand },
                tick: { [unowned self] _ in dist(g.player.pos, places.garage.stand) < 35 ? .done : .run }),
            hand(
                L("Donnez les sacs à Madame Vesper", "Hand the bags to Madame Vesper"), L("Donner les sacs", "Hand over the bags"),
                { [unowned self] in meet(.vesper, post(places.garage)) })
        ]
    }

    // MARK: 5, the bill

    private func bill() -> [Step] {
        dusk(23)
        let tower = places.tower, neuf = g.roadSpot(places.neuf).0
        var car: Vehicle!, lost: Float = 0, still: Float = 0, off = false
        return [
            Step(
                text: { L("Allez au pied de la tour Montparnasse", "Go to the foot of the Montparnasse tower") },
                enter: { [unowned self] in
                    M.target = g.roadSpot(tower).0
                    g.player.hasPistol = true
                    g.player.ammo = max(g.player.ammo, 48)
                },
                tick: { [unowned self] _ in
                    guard dist(g.player.pos, tower) < 38 else { return .run }
                    M.noHeat = true
                    quiet = 0.4
                    return .done
                }),
            M.beat(L("Neutralisez les hommes du Baron", "Take out the Baron’s men")) { [unowned self] in
                for k in 0..<3 { M.thug(g.walkSpot(tower + headingVec(Float(k) * 2.1) * 15), armed: k == 0) }
                say([
                    (2, L("Rien de personnel, Zélie. L’art coûte cher.", "Nothing personal, Zélie. Art is expensive.")),
                    (
                        3,
                        L("La serveuse ! Vous m’apportez les clés du bistro ?", "The waitress! Have you brought me the keys to the bistro?")
                    ),
                    (0, L("Je vous apporte l’addition.", "I’ve brought you the bill."))
                ])
            },
            M.beat(L("D’autres arrivent", "There are more of them")) { [unowned self] in
                for k in 0..<3 { M.thug(g.walkSpot(tower + headingVec(Float(k) * 2.1 + 1) * 19), armed: k < 2) }
            },
            Step(
                text: { L("Rattrapez le Baron", "Catch the Baron") },
                enter: { [unowned self] in
                    let s = g.roadSpot(tower + V2(90, -110))
                    car = M.car(.sedan, 1, s.0, s.1)
                    car.driver = Driver(.race, seed: car.id)
                    car.driver!.limit = 10
                    off = g.city.roads.route(s.0, neuf).count > 3
                    if off { car.driver!.lanes(g.city, s.0, neuf) }
                    let q = g.roadSpot(g.player.pos)
                    _ = M.car(.sport, 5, q.0 + perp(headingVec(q.1)) * 1.6, q.1)
                    say([
                        (3, L("Chauffeur ! Démarrez ! DÉMARREZ !", "Driver! Go! GO!")),
                        (0, L("La Fronde verte fera l’affaire.", "That green Fronde will do nicely."))
                    ])
                },
                tick: { [unowned self] dt in
                    M.target = car.pos
                    // so long a way is looked for in the background: he starts once it is there
                    if !off {
                        off = g.city.roads.route(car.pos, neuf).count > 3
                        if off { car.driver!.lanes(g.city, car.pos, neuf) }
                        return .run
                    }
                    let away = dist(car.pos, g.player.pos)
                    lost = away > 380 ? lost + dt : 0
                    if lost > 14 { return .fail(L("Le Baron s’est échappé.", "The Baron got away.")) }
                    car.driver?.limit = clampf(19 - (away - 40) * 0.05, 8, 20)
                    still = abs(car.speed) < 0.8 && away < 30 ? still + dt : 0
                    guard car.driver?.done == true || car.dead || car.health < 35 || still > 5 else { return .run }
                    guard away < 60 else { return .run }
                    car.driver = nil
                    car.throttle = 0
                    car.hand = true
                    return .done
                }),
            hand(
                L("Présentez l’addition au Baron", "Present the Baron with his bill"), L("Présenter l’addition", "Present the bill"),
                { [unowned self] in
                    let p = car.pos + perp(car.fwd) * (car.hw + 1.1)
                    return meet(.baron, g.city.resolve(p, 0.4)?.0 ?? p)
                }
            ) { [unowned self] in
                say([
                    (3, L("Ma voiture… Vous savez ce que coûte cette voiture ?", "My car… Do you know what that car costs?")),
                    (
                        0,
                        L(
                            "Je vous fais la note. Le bistro, ou les sacs. Vous gardez l’autre.",
                            "I’ll put it on your tab. The bistro, or the bags. You keep the other.")
                    )
                ])
            },
            choose(
                L("Que prenez-vous ?", "What do you take?"), L("Le Zinc Doré", "The Zinc Doré"), L("Les 150 000 €", "The €150,000")
            ) { [unowned self] bistro in
                state.ending = bistro ? .bistro : .money
                if !bistro { g.player.money += 150_000 }
                say(
                    bistro
                        ? [
                            (
                                3,
                                L(
                                    "Une gargote contre cent cinquante mille. Vous êtes folle.",
                                    "A greasy spoon for a hundred and fifty thousand. You’re mad.")
                            ),
                            (0, L("Non. J’ai des clients.", "No. I have customers."))
                        ]
                        : [
                            (3, L("Vous voyez. Nous nous ressemblons.", "You see. We are alike.")),
                            (0, L("Ne me le dites pas deux fois.", "Don’t say that twice."))
                        ])
            },
            Step(
                text: { [unowned self] in L("Rejoignez Gustave au Zinc Doré · ", "Join Gustave at the Zinc Doré · ") + places.bistro.street
                },
                enter: { [unowned self] in M.target = places.bistro.stand },
                tick: { [unowned self] _ in dist(g.player.pos, places.bistro.stand) < 35 ? .done : .run }),
            hand(
                L("Parlez à Gustave", "Talk to Gustave"), Story.talk(.gustave),
                { [unowned self] in
                    meet(.gustave, post(places.bistro))
                }
            ) { [unowned self] in
                say(
                    state.ending == .bistro
                        ? [
                            (1, L("Les clés… Tu les as eues comment ?", "The keys… How did you get them?")),
                            (0, L("Service compris. On ouvre ?", "Service included. Shall we open?")),
                            (1, L("Paris est à toi, Zélie. Et la vaisselle aussi.", "Paris is yours, Zélie. So are the dishes."))
                        ]
                        : [
                            (
                                1,
                                L(
                                    "Cent cinquante mille. On aurait pu en racheter trois, des bistrots.",
                                    "A hundred and fifty thousand. We could have bought three bistros.")
                            ),
                            (0, L("On en trouvera un autre.", "We’ll find another one.")),
                            (1, L("Toi, oui.", "You will."))
                        ])
            }
        ]
    }
}

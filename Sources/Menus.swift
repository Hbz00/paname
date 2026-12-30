import SpriteKit

/// The title and pause menu keep the same shortcuts as the game.
struct Menu {
    enum Item { case go, settings, finds, free, controls, credits, fresh }
    enum Page { case list, controls, finds, credits }
    var at = 0, page = Page.list
    private var mode: Game.Mode?

    static func items(_ g: Game) -> [Item] {
        guard g.mode == .paused else { return [.go, .settings, .controls, .credits] }
        var items: [Item] = [.go, .settings]
        if g.errands != nil { items.append(.finds) }
        if City.town != nil { items.append(.free) }
        return items + [.controls, .credits, .fresh]
    }
    static func name(_ i: Item, _ g: Game) -> String {
        switch i {
        case .go: return g.mode == .paused ? L("Reprendre", "Resume") : g.reopening ? L("Continuer", "Continue") : L("Jouer", "Play")
        case .settings: return L("Réglages", "Settings")
        case .finds: return L("Découvertes", "Discoveries")
        case .free: return L("Me dégager", "Free me")
        case .controls: return L("Commandes", "Controls")
        case .credits: return L("Crédits", "Credits")
        case .fresh: return L("Nouvelle partie", "New game")
        }
    }
    /// what the rest of the game is told; a move of the pointer is nobody else's business
    mutating func handle(_ hits: Set<String>, _ g: Game) -> Set<String> {
        let items = Menu.items(g)
        if mode != g.mode {
            mode = g.mode
            at = 0
            page = .list
        }
        if hits.isEmpty { return hits }
        if page != .list {
            if !hits.isDisjoint(with: ["esc", "return", "job", "left"]) { page = .list }
            return ["cancel"]
        }
        if hits.contains("up") || hits.contains("down") {
            at = (at + (hits.contains("down") ? 1 : items.count - 1)) % items.count
            return ["cancel"]
        }
        if hits.contains("job"), items.contains(.finds) {
            page = .finds
            return ["cancel"]
        }
        guard hits.contains("return") else { return hits }
        switch items[min(at, items.count - 1)] {
        case .go: return ["return"]
        case .settings:
            g.page.open = true
            g.page.row = .quality
            return ["cancel"]
        case .finds: page = .finds
        case .controls: page = .controls
        case .credits: page = .credits
        case .free: return ["free"]
        case .fresh: return ["n"]
        }
        return ["cancel"]
    }
}

/// Both the pointer and the mouse use these same row rectangles.
struct MenuList {
    let size: CGSize, margin: CGFloat, paused: Bool, names: [String], step: CGFloat, top: CGFloat
    init(size window: CGSize, paused: Bool, names: [String]) {
        self.paused = paused
        self.names = names
        margin = min(window.width * 0.05, 154)
        let h = paused ? window.height : min(560, window.height * 0.49)
        size = CGSize(width: margin + 569, height: h)
        top = paused ? 328 : 105
        step = min(paused ? 109 : 92, (h - top - (paused ? 222 : 42)) / CGFloat(names.count))
    }

    func row(_ i: Int) -> CGRect {
        CGRect(x: margin, y: top + step * CGFloat(i), width: 513, height: step - 6)
    }

    func selected(_ i: Int) -> Strip {
        let r = row(i)
        return Strip(
            pieces: [
                .init(
                    things: [.arrow(27, 42), .text(names[i], 47)], paper: Paper.rose, ink: Paper.ink,
                    left: 34, right: 20, gap: 33, least: r.width)
            ], height: r.height)
    }

    func draw(_ c: CGContext, _ heading: String, _ caption: String, _ facts: [(String, String)], _ version: String) {
        if paused {
            Cut.word(heading, 132, .large).draw(c, margin, 76, Paper.rose)
            Paper.text(caption, c, margin, 284, 39, Paper.ink, wide: 550)
            Paper.text(version, c, margin, size.height - 22, 19, Paper.quiet)
        } else {
            Paper.text(heading, c, margin, 68, 36, Paper.ink)
        }
        for (i, name) in names.enumerated() {
            let r = row(i)
            Paper.text(name, c, r.minX + 94, r.midY + 15, 45, Paper.ink)
        }
        // The six counters stay on the same sheet as the list, leaving the whole street to its right.
        for (i, pair) in facts.enumerated() {
            let x = margin + CGFloat(i % 2) * 304, y = size.height - 154 + CGFloat(i / 2) * 46
            let number = Paper.line(pair.1, Paper.bold(23), Paper.ink)
            let right = x + 268 - Paper.width(number)
            Paper.text(pair.0, c, x, y, 23, Paper.quiet, wide: right - x - 14)
            Paper.put(number, c, right, y)
        }
    }
}

extension HUD {
    func buildMenus() {
        addChild(menuN)
        menuN.zPosition = 50
        menuN.addChild(veil)
        menuN.addChild(bigMap)
        menuN.addChild(desk)
        bigMap.zPosition = 1
        desk.zPosition = 2
        for s in [sheet, choice, slogan, note, report, edition] {
            s.zPosition = CGFloat(desk.children.count + 1)
            desk.addChild(s)
        }
        desk.addChild(options)
        options.zPosition = 40
        bigMap.addChild(bigSprite)
        if let t = City.town, t.rim != nil { townMap = TownMap(t, self) }
        bigSprite.addChild(bigRoute)
        bigRoute.zPosition = 1
        bigMe.zPosition = 6
        bigMap.addChild(bigMe)
        bigMark.zPosition = 6
        bigMark.isHidden = true
        bigMap.addChild(bigMark)
        bigNote.zPosition = 7
        bigMap.addChild(bigNote)
    }
    func layoutMenus() {
        desk.setScale(K)
        desk.position = CGPoint(x: 0, y: size.height)
        veil.size = size
        veil.position = CGPoint(x: size.width / 2, y: size.height / 2)
        bigNote.setScale(K)
        bigScale = min(size.height * 0.92 / HUD.mh, size.width * 0.94 / HUD.mw)
        bigMap.position = CGPoint(x: size.width / 2, y: size.height / 2)
        bigSprite.setScale(bigScale)
        menuKey = ""
        lastSettings = nil
    }

    func menus(_ g: Game) {
        let map = g.mode == .map, list = !g.page.open && g.menu.page == .list
        options.isHidden = !g.page.open
        bigMap.isHidden = !map
        desk.isHidden = map
        veil.isHidden = list && !map
        veil.color = map ? NSColor(Paper.white) : NSColor(Paper.shade)
        if map {
            if let townMap { townMap.update(self, g) } else { oldMap(g) }
            return
        }
        if list {
            listPage(g)
        } else {
            buttons = []
            for s in [choice, slogan, edition, note, report] { s.show(nil) { Strip(pieces: []) } }
            if g.page.open {
                sheet.show(nil) { Strip(pieces: []) }
                if lastSettings != g.settings || lastRow != g.page.row || lastFrench != french { drawSettings(g) }
            } else {
                leaf(g)
            }
        }
        // The list and its selection must arrive together, including after a mouse click.
        for s in [sheet, choice, slogan, edition, note, report] { s.move(0, room) }
    }

    private func listPage(_ g: Game) {
        let pause = g.mode == .paused, w = room.width, h = room.height
        let names = Menu.items(g).map { Menu.name($0, g) }
        let index = min(g.menu.at, names.count - 1)
        let caption: String
        if let mission = g.missions.current {
            let title = mission.title
            caption = title.prefix(1) + title.dropFirst().lowercased()
        } else {
            caption = g.area.isEmpty ? g.street : g.area
        }
        let page = MenuList(size: room, paused: pause, names: names)
        let heading = pause ? L("Pause", "Paused") : L("Un jeu de Whoever.", "A game by Whoever.")
        let records = pause ? records(g) : []
        let version = Game.version.trimmingCharacters(in: .whitespaces)
        let key = "list \(room) \(heading) \(caption) \(names) \(records)"
        sheet.paint(key, page.size) { c in page.draw(c, heading, caption, records, version) }
        sheet.place = CGPoint(x: 0, y: h - page.size.height)
        buttons = names.indices.map { page.row($0).offsetBy(dx: 0, dy: sheet.place.y) }
        choice.show("choice \(names[index]) \(page.step)") { page.selected(index) }
        choice.place = buttons[index].origin

        edition.show(pause || version.isEmpty ? nil : version) {
            Strip(
                pieces: [.init(things: [.text(version, 19)], paper: Paper.white, ink: Paper.quiet, left: 16, right: 14)], height: 36,
                straight: .right)
        }
        let right = w - page.margin
        edition.place = CGPoint(x: right - edition.width, y: h - 76)
        slogan.show(pause ? nil : "slogan \(french)") {
            Strip(
                pieces: [
                    .init(
                        things: [.text(L("Si tu sais y jouer, tu sais le changer.", "If you can play it, you can change it."), 33)],
                        paper: Paper.white, ink: Paper.ink, left: 28, right: 28)
                ], height: 68, straight: .right)
        }
        slogan.place = CGPoint(x: right - slogan.width, y: h - 148)

        // Reserve the space above the credit for recovery, confirmations and the Finder report.
        var said = pause ? g.freeIssue?.message ?? g.saving.warning : g.saving.title
        if pause && g.saving.confirming {
            said = L("Encore N dans les 5 secondes pour remplacer votre partie.", "Press N again within 5 seconds to replace your game.")
        }
        let free = right - page.size.width - page.size.height * Paper.angle - 64
        note.show(said.map { "note \($0) \(free)" }) {
            Strip(
                pieces: [.init(things: [.text(Paper.proper(said ?? "", french: french), 27)], paper: Paper.white, ink: Paper.ink)],
                height: 60, straight: .right
            ).fitted(free)
        }
        let baseline = pause ? h - 52 : slogan.place.y - 24
        note.place = CGPoint(x: right - note.width, y: baseline - note.strip.height)
        report.show(!pause && g.page.previousReport != nil ? "report \(french)" : nil) {
            let words = Startup.showReport.components(separatedBy: "   ")
            return Strip(
                pieces: [
                    .init(things: [.text(Startup.unexpected, 23)], paper: Paper.white, ink: Paper.ink),
                    .init(things: [.cut(words[0], 20)], paper: Paper.rose, ink: Paper.ink),
                    .init(things: [.text(words.last ?? "", 23)], paper: Paper.white, ink: Paper.ink)
                ], height: 48, straight: .right)
        }
        report.place = CGPoint(x: right - report.width, y: (note.on ? note.place.y - 4 : baseline) - 48)
    }

    private func records(_ g: Game) -> [(String, String)] {
        var all: [(String, String)] = []
        if let j = g.errands {
            if let s = g.story {
                all.append((L("Histoire", "Story"), "\(s.state.done.count)/\(Chapter.allCases.count)"))
                if !s.state.done.contains(.debt) { all.append((L("Ardoise", "Debt"), Story.euros(s.state.debt))) }
            }
            all.append((L("Livraisons", "Deliveries"), "\(j.progress.completed)"))
            all.append((L("Découvertes", "Discoveries"), "\(j.progress.found.count)/\(j.district.finds.count)"))
        } else {
            all.append((L("Histoire", "Story"), "\(min(g.missions.index, g.missions.list.count))/\(g.missions.list.count)"))
            all.append((L("Escargots dorés", "Golden snails"), "\(g.snails.count)/\(g.snailPos.count)"))
            all.append((L("Livraisons", "Deliveries"), "\(g.missions.jobs)"))
        }
        all.append((L("Véhicules volés", "Vehicles stolen"), "\(g.stats.stolen)"))
        all.append(
            (
                L("Distance", "Distance"),
                String(format: "%.1f km", g.stats.km).replacingOccurrences(of: ".", with: french ? "," : ".")
            ))
        return all
    }

    /// The heading, the index and the way back are all on the same sheet.
    private func leaf(_ g: Game) {
        let page = g.menu.page, h = room.height, x = room.width * 0.05
        let w = min(1820, room.width - 2 * x - h * Paper.angle)
        let size = CGSize(width: w, height: h)
        var key = "page \(page) \(french) \(size)"
        if page == .finds, let jobs = g.errands { key += " \(jobs.progress.found.sorted())" }
        sheet.place = CGPoint(x: (room.width - w - h * Paper.angle) / 2, y: 0)
        sheet.paint(key, size) { [self] c in
            let left: CGFloat = 76, wide = w - left * 2
            let head: String
            switch page {
            case .controls:
                head = L("Commandes", "Controls")
                let all = controls(g), half = (all.count + 1) / 2, col = (wide + 48) / 2
                for (i, (key, what)) in all.enumerated() {
                    let x = left + CGFloat(i / half) * col, y = 290 + CGFloat(i % half) * 89
                    Cut.word(key, 24).draw(c, x, y - 23, Paper.ink)
                    let lines = Paper.wrap(what, Paper.plain(29), wide: col - 284)
                    for (j, line) in lines.enumerated() {
                        Paper.text(line, c, x + 233, y + CGFloat(j) * 33, 29, Paper.ink, wide: col - 275)
                    }
                }
            case .credits:
                head = L("Crédits", "Credits")
                let copy = credits(), width = min(1300, wide)
                Paper.text(copy[0], c, left, 296, 44, Paper.ink, bold: true)
                var y: CGFloat = 392
                for s in copy.dropFirst() {
                    for line in Paper.wrap(s, Paper.plain(30), wide: width) {
                        Paper.text(line, c, left, y, 30, Paper.ink)
                        y += 41
                    }
                    y += 28
                }
            case .finds:
                guard let jobs = g.errands else { return }
                head = L("Découvertes", "Discoveries")
                let all = jobs.district.finds, rows = max(1, (all.count + 2) / 3), col = (wide + 42) / 3
                let step = min(64, 710 / CGFloat(rows))
                let count = Cut.word("\(jobs.progress.found.count)/\(all.count)", 52)
                count.draw(c, left + wide - count.width, 128, Paper.ink)
                for (i, f) in all.enumerated() {
                    let got = jobs.progress.found.contains(f.id), x = left + CGFloat(i / rows) * col
                    let y = 282 + CGFloat(i % rows) * step
                    if got { MapPin.find.draw(c, CGPoint(x: x + 7, y: y - 9), Paper.fold) }
                    Paper.text(
                        got ? f.name : f.street, c, x + 26, y, min(26, step * 0.76),
                        got ? Paper.ink : Paper.quiet, bold: got, wide: col - 60)
                }
            case .list: return
            }
            Cut.word(head, 96, .large).draw(c, left, 84, Paper.rose)
            Paper.text(L("Échap  Retour", "Esc  Back"), c, left, h - 62, 26, Paper.ink, bold: true)
        }
    }

    private func controls(_ g: Game) -> [(String, String)] {
        let town = City.town != nil
        return [
            (L("ZQSD / ↑ ↓ ← →", "WASD / ↑ ↓ ← →"), L("Marcher, conduire", "Walk, drive")),
            (
                L("Souris", "Mouse"),
                L("Regarder · clic gauche : attaquer · clic droit : viser", "Look · left-click: attack · right-click: aim")
            ),
            (L("Maj", "Shift"), L("Courir", "Sprint")),
            (L("Espace", "Space"), L("Sauter, frein à main", "Jump, handbrake")),
            (
                "E",
                town ? L("Monter, descendre, livrer, parler", "Get in, get out, deliver, talk") : L("Monter, descendre", "Get in, get out")
            ),
            g.errands != nil ? ("J", L("Prendre une livraison, passer, découvertes", "Take a delivery job, skip, discoveries")) : ("", ""),
            ("1 / 2", L("Poings, pistolet", "Fists, pistol")),
            ("H / R / C", L("Klaxon, radio, caméra", "Horn, radio, camera")),
            ("M", L("Carte et repère", "Map and waypoint")),
            ("S", L("Réglages, depuis ce menu", "Settings, from this menu")),
            town ? ("F", L("Me dégager, depuis la pause", "Free me, from the pause menu")) : ("", ""),
            ("N", L("Nouvelle partie, depuis la pause", "New game, from the pause menu")),
            ("L", L("English", "Français")),
            ("CMD F / Q", L("Plein écran, quitter", "Full screen, quit")),
            town
                ? (L("Courses", "Jobs"), L("7 h – 23 h · repas jour et nuit", "7 am – 11 pm · meals day and night")) : ("", ""),
            (
                L("Manette", "Pad"),
                L("Y accepter ou livrer · B courir · ↑ passer", "Y accept or deliver · B sprint · ↑ skip")
            )
        ].filter { !$0.0.isEmpty }.map { ($0.0, Paper.proper($0.1, french: french)) }
    }

    private func credits() -> [String] {
        var all = [L("Un jeu de Whoever.", "A game by Whoever.")]
        if City.town?.rim != nil && City.town?.invented == false {
            all.append(
                L(
                    "Plan du quartier : Ville de Paris et Apur, Open Database License 1.0, simplifié et modifié",
                    "Map of the district: City of Paris and Apur, Open Database License 1.0, simplified and modified"))
        }
        if City.town?.file.wholeSixth == true {
            all.append(
                L(
                    "Hauteurs, relief et jardins : IGN, BD TOPO et RGE ALTI, décembre 2026, Licence Ouverte 2.0, modifiés",
                    "Heights, terrain and gardens: IGN, BD TOPO and RGE ALTI, December 2026, Licence Ouverte 2.0, modified"))
        }
        if City.town != nil {
            all.append(
                L(
                    "100STYLE (2022) d’Ian Mason, Sebastian Starke et Taku Komura, CC BY 4.0, modifié",
                    "100STYLE (2022) by Ian Mason, Sebastian Starke and Taku Komura, CC BY 4.0, modified"))
        }
        if Scans.shared != nil {
            all.append(
                L(
                    "Voiture de sport : « Car Concept » d’Eric Chadwick, Darmstadt Graphics Group GmbH, CC BY 4.0, modifiée",
                    "Sports car: “Car Concept” by Eric Chadwick, Darmstadt Graphics Group GmbH, CC BY 4.0, modified"))
            all.append(
                L(
                    "Personnages et mouvements : Microsoft Rocketbox (MIT) · Surfaces et objets : Poly Haven, ambientCG (CC0)",
                    "People and movements: Microsoft Rocketbox (MIT) · Surfaces and objects: Poly Haven, ambientCG (CC0)"))
        }
        if Bundle.main.url(forResource: "sounds", withExtension: "pack") != nil {
            all.append(
                L(
                    "Enregistrement de William Denton (CC BY 3.0) · Liste complète dans CREDITS.txt de l’app.",
                    "Recording by William Denton (CC BY 3.0) · Full list in CREDITS.txt inside the app."))
        }
        return all.map { Paper.proper($0, french: french) }
    }

    /// the settings on one sheet, in the 950 x 740 of SettingsPage with the middle at 0, 0 and y up
    private func drawSettings(_ g: Game) {
        lastFrench = french
        lastSettings = g.settings
        lastRow = g.page.row
        let k = SettingsPage.scale(size), fine = k * Shelf.fine / K, W: CGFloat = 950, H: CGFloat = 740, over = H * Paper.angle
        let texture = Art.t(Int((W + over) * fine), Int(H * fine)) { c in
            c.scaleBy(x: fine, y: fine)
            g.page.draw(c, g.settings)
        }
        options.texture = texture
        options.size = CGSize(width: (W + over) * k / K, height: H * k / K)
        options.anchorPoint = CGPoint(x: (W / 2) / (W + over), y: 0.5)
        options.position = CGPoint(x: room.width / 2, y: -room.height / 2)
    }

    func menuClick(_ point: CGPoint, _ g: Game) {
        if g.page.open {
            if let key = g.page.click(point, size) { g.input.hit(key) }
            return
        }
        let p = CGPoint(x: point.x / K, y: (size.height - point.y) / K)
        if g.menu.page != .list { return g.input.hit("return") }
        if report.on && report.box.contains(p) { return g.input.hit("radio") }
        for (i, box) in buttons.enumerated() where box.contains(p) {
            g.menu.at = i
            return g.input.hit("return")
        }
    }

    /// the large map of the invented town
    private func oldMap(_ g: Game) {
        let l = HUD.local(g.player.pos), M = g.missions!
        bigMe.position = CGPoint(x: l.x * bigScale, y: l.y * bigScale)
        let hd = CGFloat(g.player.heading)
        bigMe.zRotation = atan2(-cos(hd), sin(hd)) - .pi / 2
        bigMe.setScale(K)
        let rk =
            M.route.count &+ Int((M.waypoint?.x ?? 0) * 7) &+ Int((M.route.first?.x ?? 0) * 3) &* 31 &+ Int((M.route.first?.y ?? 0) * 5)
            &* 1009
        if rk != bigKey {
            bigKey = rk
            bigRoute.set((City.town == nil ? M.route : TownLead.thin(M.route, to: 200)).map(HUD.local), 13)
        }
        let key = "\(french)\(g.missions.index)"
        if key == menuKey { return }
        menuKey = key
        for n in bigBlips { n.removeFromParent() }
        bigBlips = []
        func label(_ s: String, _ p: V2, _ paper: CGColor, _ high: CGFloat, _ mark: SKTexture? = nil) {
            let t = Slip(.bottom), l = HUD.local(p)
            t.show(s) {
                Strip(
                    pieces: [
                        .init(
                            things: [.cut(s, high)], paper: paper, ink: paper == Paper.ink ? Paper.white : Paper.ink, left: 9,
                            right: 8)
                    ], height: high + 14)
            }
            t.setScale(K)
            t.place = CGPoint(x: l.x * bigScale / K - t.width / 2, y: -l.y * bigScale / K - (mark == nil ? 0 : 44))
            t.move(0, room)
            t.zPosition = 5
            bigMap.addChild(t)
            bigBlips.append(t)
            if let mark {
                let d = Art.tint(mark, 30 * K, 30 * K, NSColor(paper))
                d.position = CGPoint(x: l.x * bigScale, y: l.y * bigScale)
                d.zPosition = 5
                bigMap.addChild(d)
                bigBlips.append(d)
            }
        }
        if City.town == nil {
            for m in [
                ("Tour Eiffel", V2(-995, -118)), ("Arc de Triomphe", V2(-1005, -600)), ("Notre-Dame", V2(-26, -21)),
                ("Sacré-Cœur", V2(-125, -960)), ("Panthéon", V2(-50, 250)), ("Invalides", V2(-680, -40)), ("Opéra", V2(-335, -580)),
                ("Concorde", V2(-540, -392)), ("Louvre", V2(-245, -258)), ("Bastille", V2(362, 12)), ("République", V2(255, -405)),
                ("Nation", V2(820, 128)), ("Gare du Nord", V2(130, -800))
            ] as [(String, V2)] { label(m.0, m.1, Paper.white, 15) }
        }
        for q in g.garages { label(L("Carrosserie", "Respray"), q, Paper.white, 14, Art.square) }
        if City.town == nil && g.missions.index < g.missions.list.count {
            let m = g.missions.list[g.missions.index]
            label(m.title, m.at, Paper.people[m.giver], 17, Art.wedge)
        }
        label(L("Cliquez pour placer un repère · M pour fermer", "Click to set a waypoint · M to close"), .zero, Paper.white, 17)
        if let s = bigBlips.last as? Slip {
            s.place = CGPoint(x: -s.width / 2, y: room.height / 2 - 62)
            s.move(0, room)
        }
    }
}

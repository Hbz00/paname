import Foundation
import SpriteKit
import simd

extension NSColor {
    convenience init(_ c: CGColor) {
        let p = c.components ?? [1, 1, 1, 1]
        self.init(srgbRed: p[0], green: p[1], blue: p[2], alpha: p[3])
    }
}

/// Everything that is laid on the picture. Places are in units of a picture 1080 high, 56 from its edges; `K` turns them into points.
/// Every message is a strip of paper (see CutPaper), and every strip is drawn once for what it says.
final class HUD: SKScene {
    static let sheet: (s: CGFloat, ox: CGFloat, oy: CGFloat, w: CGFloat, h: CGFloat) =
        City.town.map {
            let b = $0.box
            let w = CGFloat(b.1.x - b.0.x) + 200, h = CGFloat(b.1.y - b.0.y) + 200
            return (min(1.6, 2800 / max(w, h)), 100 - CGFloat(b.0.x), 100 - CGFloat(b.0.y), w, h)
        } ?? (1.6, 1460, 1170, 2500, 2000)
    static var s: CGFloat { sheet.s }
    static var ox: CGFloat { sheet.ox }
    static var oy: CGFloat { sheet.oy }
    static var mw: CGFloat { sheet.w }
    static var mh: CGFloat { sheet.h }
    static let side: CGFloat = 56, foot: CGFloat = 52
    weak var game: Game?
    var townMap: TownMap?
    let city: City, mapTex: SKTexture

    // the map, its three sheets cut by one long snip
    let play = SKNode(), mini = SKNode(), crop = SKCropNode(), rot = SKNode(), mapNode: SKSpriteNode, route = Trail(NSColor(Paper.rose)),
        here = Trail(NSColor(Paper.faint)), blips = SKNode()
    let me = SKSpriteNode(texture: Art.arrow, size: CGSize(width: 36, height: 50))
    var blipPool: [SKSpriteNode] = [], blipInk: [CGColor?] = [], told = (raw: "-", text: "", clock: "", name: "", keys: false),
        bigBlips: [SKNode] = []
    let quarter = Slip(.left), health = Slip(.left), road = Slip(.left)
    // what to do, what happened, what one has
    let task = Slip(.left), news = Slip(.left), purse = Slip(.right), police = Slip(.right), arms = Slip(.right), radio = Slip(.right),
        dial = Slip(.right), said = Slip(.bottom), ask = Slip(.bottom), count = Slip(.left), head = Slip(.left), line = Slip(.left),
        rate = Slip(.top)
    var slips: [Slip] { [quarter, health, road, task, news, purse, police, arms, radio, dial, said, ask, count, head, line] }
    let cross = SKSpriteNode(texture: Art.cross, size: CGSize(width: 64, height: 64)), hurt = SKNode()
    var teeth: [SKSpriteNode] = [], rateTime = 0.0, pictures = 0

    // menus
    let menuN = SKNode(), desk = SKNode(), veil = SKSpriteNode(color: NSColor(Paper.shade), size: .zero)
    let options = SKSpriteNode(), sheet = Slip(.left), choice = Slip(.left), slogan = Slip(.right), edition = Slip(.right)
    let note = Slip(.right), report = Slip(.right)
    var buttons: [CGRect] = [], lastFrench: Bool?
    let bigMap = SKNode(), bigSprite: SKSpriteNode, bigRoute = Trail(NSColor(Paper.rose)),
        bigMe = SKSpriteNode(texture: Art.arrow, size: CGSize(width: 26, height: 36)),
        bigMark = Art.tint(Art.drop, 34, 34, NSColor(Paper.rose)), bigNote = Slip(.bottom)
    var bigKey = -1, bigScale: CGFloat = 1, menuKey = "", lastSettings: Settings?, lastRow: SettingsPage.Row?

    var newsT: Float = 0, bannerT0: Float = 0, bannerDur: Float = 0, flashT: Float = 0, lastRoute = 0, laid = CGSize.zero, K: CGFloat = 1,
        streetNow = "", areaNow = "", blinkT: Float = 0, carName = "", taskNow = "", freshT: Float = 0
    private var lastMoney: Int?, moneyT: Float = 0
    /// the picture in units of the design
    var room = CGSize(width: 1920, height: 1080)

    static func local(_ p: V2) -> CGPoint { CGPoint(x: (CGFloat(p.x) + ox - mw / 2), y: (mh / 2 - (CGFloat(p.y) + oy))) }

    init(_ c: City, _ map: Later<CGImage>) {
        city = c
        mapTex = SKTexture(cgImage: map.value)
        mapTex.usesMipmaps = true
        mapNode = SKSpriteNode(texture: mapTex, size: CGSize(width: HUD.mw, height: HUD.mh))
        bigSprite = SKSpriteNode(texture: mapTex, size: CGSize(width: HUD.mw, height: HUD.mh))
        super.init(size: CGSize(width: 1280, height: 800))
        scaleMode = .fill
        backgroundColor = .clear
        isUserInteractionEnabled = false
        build()
    }
    required init?(coder: NSCoder) { nil }

    static func drawMap(_ c: City) -> CGImage {
        let R = c.roads
        return tex(Int(mw * s), Int(mh * s)) { g in
            g.r(0, 0, mw * s, mh * s, Paper.white)
            g.scaleBy(x: s, y: s)
            g.translateBy(x: ox, y: oy)
            func poly(_ p: [V2], _ k: CGColor) {
                if p.count < 3 { return }
                g.beginPath()
                g.move(to: CGPoint(x: CGFloat(p[0].x), y: CGFloat(p[0].y)))
                for q in p.dropFirst() { g.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))) }
                g.closePath()
                g.setFillColor(k)
                g.fillPath()
            }
            if let t = City.town, t.rim != nil {
                let colors = Paper.land
                if t.file.wholeSixth {
                    t.map { rings, k in
                        g.beginPath()
                        for r in rings where r.count >= 3 {
                            for (i, v) in r.enumerated() {
                                let p = CGPoint(x: Double(v.x) / 1000, y: Double(v.y) / 1000)
                                if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
                            }
                            g.closePath()
                        }
                        g.setFillColor(colors[k])
                        g.fillPath(using: .evenOdd)
                    }
                } else {
                    t.chart { k, p in poly(p, colors[k]) }
                }
                // closed to cars: a footpath
                for e in R.edges where e.dead && e.w > 0 {
                    let a = R.nodes[e.a].p, b = R.nodes[e.b].p
                    if !t.known((a + b) / 2) { continue }
                    g.line(CGFloat(a.x), CGFloat(a.y), CGFloat(b.x), CGFloat(b.y), 2.2, Paper.path)
                }
            } else if City.town != nil {
                var a = V2(1e9, 1e9), b = -a
                for q in c.blocks {
                    for p in q.curb {
                        a = simd_min(a, p)
                        b = simd_max(b, p)
                    }
                }
                g.r(CGFloat(a.x), CGFloat(a.y), CGFloat(b.x - a.x), CGFloat(b.y - a.y), Paper.water)
                for b in c.blocks { poly(b.curb, Paper.land[2]) }
            }
            for f in R.faces {
                let k: CGColor
                switch f.kind {
                case .water: k = Paper.water
                case .park: k = Paper.garden
                case .monument: k = Paper.lane
                case .block: k = Paper.land[2]
                case .void: continue
                }
                poly(R.pts(f), k)
            }
            g.setLineCap(.round)
            for pass in 0..<2 {
                for cls in [0, 1, 4, 2, 3] {
                    for e in R.edges where e.cls == cls && !e.dead {
                        let a = R.nodes[e.a].p, b = R.nodes[e.b].p, w = CGFloat(e.w)
                        g.line(
                            CGFloat(a.x), CGFloat(a.y), CGFloat(b.x), CGFloat(b.y), pass == 0 ? w + 3.5 : w,
                            pass == 0 ? Paper.white : (cls >= 1 ? Paper.street : Paper.lane))
                    }
                }
            }
        }
    }

    // MARK: places

    /// the free side of the map: one snip of 6 degrees through the map, the health and the name of the street
    private static let mapHeight: CGFloat = 176, mapBottom = foot + mapHeight + 72
    private static func snip(_ y: CGFloat) -> CGFloat { 236 + y * Paper.angle }
    /// where the player is on the small map: a little below the middle, there is more to see ahead
    private static let middle = CGPoint(x: 122, y: 103)

    func build() {
        addChild(play)
        play.isHidden = true
        let w = HUD.snip(HUD.mapHeight)
        crop.maskNode = {
            let t = Art.t(Int(w * 2), Int(HUD.mapHeight * 2)) { c in
                c.scaleBy(x: 2, y: 2)
                c.addPath(Paper.polygon([(0, 0), (HUD.snip(0), 0), (w, HUD.mapHeight), (0, HUD.mapHeight)]))
                c.setFillColor(Art.white)
                c.fillPath()
            }
            let s = SKSpriteNode(texture: t, size: CGSize(width: w, height: HUD.mapHeight))
            s.anchorPoint = CGPoint(x: 0, y: 1)
            return s
        }()
        let ground = SKSpriteNode(color: NSColor(Paper.ink), size: CGSize(width: w, height: HUD.mapHeight))
        ground.anchorPoint = CGPoint(x: 0, y: 1)
        crop.addChild(ground)
        crop.addChild(rot)
        rot.position = CGPoint(x: HUD.middle.x, y: -HUD.middle.y)
        // Keep the street brighter than the folded map. This tint leaves the route and pins alone.
        mapNode.color = NSColor(Paper.ink)
        mapNode.colorBlendFactor = 0.7
        rot.addChild(mapNode)
        rot.zPosition = 1
        for (i, n) in [here, route].enumerated() {
            n.zPosition = CGFloat(i + 1)
            mapNode.addChild(n)
        }
        rot.addChild(blips)
        blips.zPosition = 3
        me.position = rot.position
        me.zPosition = 6
        crop.addChild(me)
        mini.addChild(crop)
        play.addChild(mini)
        for _ in 0..<26 {
            let b = Art.tint(Art.wedge, 30, 30, .white)
            b.isHidden = true
            blips.addChild(b)
            blipPool.append(b)
            blipInk.append(nil)
        }
        for (i, s) in slips.enumerated() {
            s.zPosition = CGFloat(10 + i)
            play.addChild(s)
        }
        cross.zPosition = 30
        play.addChild(cross)
        hurt.zPosition = 5
        play.addChild(hurt)
        for i in 0..<4 {
            let s = SKSpriteNode()
            s.anchorPoint = CGPoint(x: 0.5, y: 1)
            s.zRotation = -CGFloat(i) * .pi / 2
            hurt.addChild(s)
            teeth.append(s)
        }
        rate.zPosition = 100
        addChild(rate)
        buildMenus()
    }
    func layout() {
        laid = size
        K = min(1.8, size.height / 1080, size.width / 1728)
        room = CGSize(width: size.width / K, height: size.height / K)
        for n in [play, rate] as [SKNode] {
            n.setScale(K)
            n.position = CGPoint(x: 0, y: size.height)
        }
        let w = room.width, h = room.height
        mini.position = CGPoint(x: HUD.side, y: -(h - HUD.mapBottom))
        cross.position = CGPoint(x: w / 2, y: -h / 2)
        for (i, s) in teeth.enumerated() {
            let long = i % 2 == 0 ? w : h
            // the size of a sprite is measured with its stretch
            s.yScale = 1
            s.texture = Art.teeth(long)
            s.size = CGSize(width: long, height: 64)
            s.position = [CGPoint(x: w / 2, y: 0), CGPoint(x: w, y: -h / 2), CGPoint(x: w / 2, y: -h), CGPoint(x: 0, y: -h / 2)][i]
        }
        streetNow = "-"
        layoutMenus()
    }

    // MARK: events
    func toast(_ s: String) {
        newsT = 3.6
        news.show(s + "\(french)") {
            Strip(pieces: HUD.pieces(s, 24, keys: false), height: 46).fitted(room.width - HUD.side - 460)
        }
        news.again()
    }
    enum Banner { case normal, failed, over }
    /// a word as large as the picture bears, such as at the start of a race, and a line below it
    func banner(_ t: String, _ s: String, _ d: Float, style: Banner = .normal) {
        head.show("banner \(t) \(style) \(room.width)") {
            let w = Cut.word(t, 86, .large)
            let h = min(86, 86 * (room.width - 200) / max(w.width, 1))
            return Strip(
                pieces: [
                    .init(
                        things: [.cut(t, h, .large)], paper: style == .failed ? Paper.danger : style == .over ? Paper.white : Paper.ink,
                        ink: style == .over ? Paper.ink : Paper.white,
                        left: HUD.side, right: 36)
                ],
                height: h * (w.bounds.minY < -1 ? 1.88 : 1.55))
        }
        line.show(s.isEmpty ? nil : s + "\(french)") {
            Strip(pieces: HUD.pieces(s, 28, keys: false, first: HUD.side), height: 56).fitted(room.width - 200)
        }
        head.again()
        line.again()
        bannerT0 = 0
        bannerDur = d
    }
    /// for the self test: longer names than any place has at once
    var sample: (road: String, task: String, ask: String)? { didSet { streetNow = "-" } }
    func flash() { flashT = 1 }
    func pulse() { police.again() }
    func vehicle(_ n: String) { carName = n }
    func areaName(_ a: String) {
        areaNow = a
        streetNow = "-"
    }
    /// click on the full map -> world position
    func world(_ p: CGPoint) -> V2 {
        let l = bigSprite.convert(p, from: self)
        return V2(Float(l.x + HUD.mw / 2 - HUD.ox), Float(HUD.mh / 2 - l.y - HUD.oy))
    }

    // MARK: words

    private static let keys: Set<String> = ["E", "J", "Y", "B", "M", "↑", "Shift", "Maj", "Options", "WASD", "ZQSD", "Mouse", "Souris"]
    /// how much: money, a time, a number of rounds
    private static func amount(_ s: String) -> Bool {
        s.count <= 9 && s.contains(where: \.isNumber)
            && (s.contains("€") || s.hasPrefix("+") || s.range(of: "^\\d+:\\d\\d$", options: .regularExpression) != nil)
    }
    /// A key in rose, the instruction in Charter, then the amount in cut letters. " · " parts a sentence.
    static func pieces(_ text: String, _ size: CGFloat, keys: Bool, first: CGFloat = 18) -> [Strip.Piece] {
        var out: [Strip.Piece] = [], words: [String] = []
        func flush() {
            // between two keys the comma has done its work: the pieces part the sentence
            if keys, let l = words.last, l.hasSuffix(",") { words[words.count - 1] = String(l.dropLast()) }
            let text = Paper.proper(words.joined(separator: " "), french: french)
            words = []
            var plain: [String] = []
            func lay() {
                if plain.count > 2 { plain = [plain[0], plain.dropFirst().joined(separator: " · ")] }
                for p in plain { out.append(Strip.Piece(things: [.text(p, size)])) }
                plain = []
            }
            for p in text.components(separatedBy: "·").map({ $0.trimmingCharacters(in: .whitespaces) }) where !p.isEmpty {
                if amount(p) {
                    lay()
                    out.append(Strip.Piece(things: [.cut(p, size * 1.12)], ink: Paper.rose))
                } else {
                    plain.append(p)
                }
            }
            lay()
        }
        for w in text.replacingOccurrences(of: "   ", with: " · ").split(separator: " ").map(String.init) {
            if keys && HUD.keys.contains(w) {
                flush()
                out.append(Strip.Piece(things: [.cut(w, size)], ink: Paper.rose))
            } else {
                words.append(w)
            }
        }
        flush()
        if !out.isEmpty { out[0].left = max(first, out[0].left) }
        return out
    }

    // MARK: per frame
    func update(_ dt: Float) {
        guard let g = game else { return }
        if size != laid { layout() }
        let fine = K * max(1, CGFloat(g.renderer.OW) / size.width)
        if abs(fine - Shelf.fine) > 0.001 {
            Shelf.fine = fine
            streetNow = "-"
        }
        if g.mode != .map { townMap?.close() }
        blinkT += dt
        // while a chapter card is up there is nothing else
        menuN.isHidden = g.mode == .play || g.mode == .over || g.card.on
        play.isHidden = !menuN.isHidden || g.card.on
        rate.move(CGFloat(dt), room)
        if !menuN.isHidden {
            menus(g)
            return
        }
        let P = g.player, M = g.missions!
        map(g, dt)
        column(g)
        moneyT = max(0, moneyT - dt)
        if let lastMoney, P.money != lastMoney { moneyT = 1.6 }
        lastMoney = P.money
        let changed = moneyT > 0
        purse.show("\(P.money) \(changed) \(french)") {
            Strip(
                pieces: [
                    .init(
                        things: [.cut(Story.euros(P.money), 29, .init(space: 24))], ink: changed ? Paper.rose : Paper.white, left: 19,
                        right: 18)
                ], height: 49,
                straight: .right)
        }
        purse.place = CGPoint(x: room.width - HUD.side - purse.width, y: 52)
        let wanted = g.level, dim = g.unseen > 2 && Int(blinkT * 5) % 2 == 0
        police.show(wanted > 0 ? "police \(wanted) \(dim)" : nil) {
            Strip(
                pieces: [
                    .init(
                        things: [.police("POLICE", 26), .bars(wanted, of: 5, dim: dim)], paper: Paper.white, left: 16, right: 16, gap: 14)
                ], height: 50, straight: .right)
        }
        police.place = CGPoint(x: room.width - HUD.side - police.width, y: 106)
        possessions(g)
        doing(g, M, dt)
        talking(g, M)
        // what happened, below what to do
        newsT -= dt
        if newsT <= 0 { news.show(nil) { Strip(pieces: []) } }
        news.place = CGPoint(x: HUD.side, y: task.on ? task.place.y + task.strip.height + 8 : 52)
        bannerT0 += dt
        if bannerT0 >= bannerDur {
            for s in [head, line] { s.show(nil) { Strip(pieces: []) } }
        }
        head.place = CGPoint(x: 0, y: room.height * 0.31)
        line.place = CGPoint(x: 0, y: head.place.y + head.strip.height + 4)
        for s in slips { s.move(CGFloat(dt), room) }
        cross.isHidden = !(P.aiming || (P.weapon == .pistol && P.vehicle == nil)) || P.gone
        flashT = max(0, flashT - dt * 1.8)
        let bite = CGFloat(max(flashT, P.hp < 25 ? 0.45 : 0))
        hurt.isHidden = bite <= 0.01
        for s in teeth { s.yScale = max(0.01, bite) }
    }

    private func map(_ g: Game, _ dt: Float) {
        let P = g.player, M = g.missions!
        let yaw = CGFloat(g.yaw), here = HUD.local(P.pos), sc: CGFloat = P.vehicle == nil ? 1.16 : 0.82
        let z = mapNode.xScale + (sc - mapNode.xScale) * CGFloat(min(1, dt * 2))
        mapNode.setScale(z)
        rot.zRotation = .pi / 2 - atan2(-cos(yaw), sin(yaw))
        mapNode.position = CGPoint(x: -here.x * z, y: -here.y * z)
        let hd = CGFloat(P.heading)
        me.zRotation = rot.zRotation + atan2(-cos(hd), sin(hd)) - .pi / 2
        let rk = M.route.count &* 1000003 &+ Int((M.route.first?.x ?? 0) * 3) &+ Int((M.route.first?.y ?? 0) * 5) &* 31
        if rk != lastRoute {
            lastRoute = rk
            route.set(M.route.map(HUD.local), 9)
        }
        var n = 0
        let c = cos(rot.zRotation), s = sin(rot.zRotation), m = HUD.middle
        func blip(_ p: V2, _ colour: CGColor, _ shape: SKTexture, _ size: CGFloat, clamp: Bool = false) {
            if n >= blipPool.count { return }
            let q = HUD.local(p)
            var d = CGPoint(x: (q.x - here.x) * z, y: (q.y - here.y) * z)
            // on the sheet: right and down from the player. Whoever matters stays inside its edges.
            let r = d.x * c - d.y * s, b = -(d.x * s + d.y * c), in_: CGFloat = clamp ? 17 : -20
            var k: CGFloat = 1
            if r < 0 { k = min(k, (m.x - in_) / -r) }
            if b < 0 { k = min(k, (m.y - in_) / -b) }
            if b > 0 { k = min(k, (HUD.mapHeight - m.y - in_) / b) }
            let free = HUD.snip(m.y) - m.x - in_, run = r - b * Paper.angle
            if run > 0 { k = min(k, free / run) }
            if k < 1 {
                if !clamp { return }
                d = CGPoint(x: d.x * k, y: d.y * k)
            }
            let o = blipPool[n]
            n += 1
            o.isHidden = false
            o.position = d
            o.zRotation = -rot.zRotation
            // SpriteKit works for every value it is given, even for the same one
            if o.texture !== shape { o.texture = shape }
            if o.size.width != size { o.size = CGSize(width: size, height: size) }
            if blipInk[n - 1] !== colour {
                blipInk[n - 1] = colour
                o.color = NSColor(cgColor: colour) ?? .white
            }
        }
        let bl = Int(blinkT * 5) % 2 == 0
        // white belongs to the police
        if g.heat > 0 {
            for v in g.vehicles where v.kind == .police && !v.dead && v !== P.vehicle {
                blip(v.pos, bl ? Paper.white : Paper.patrol, Art.bar, 34)
            }
            for p in g.peds where p.role == .cop && !p.out { blip(p.pos, Paper.white, Art.bar, 24) }
        }
        for p in M.actors where p.hp > 0 && p.role != .civ { blip(p.pos, Paper.rose, Art.drop, 28) }
        if let jobs = g.errands {
            for (d, kind) in jobs.district.counters {
                let first = jobs.firstCounter == d.stand
                blip(d.stand, jobs.open(kind) ? Paper.white : Paper.street, Art.diamond, first ? 34 : 26, clamp: first)
            }
            if let d = jobs.district.garage { blip(d.p, Paper.white, Art.square, 26) }
        }
        for q in g.garages { blip(q, Paper.white, Art.square, 26) }
        for (i, s) in g.snailPos.enumerated() where !g.snails.contains(i) && dist(s, P.pos) < 95 { blip(s, Paper.fold, Art.diamond, 20) }
        for (who, p) in g.story?.givers ?? [] { blip(p, Paper.people[who.rawValue], Art.wedge, 38, clamp: true) }
        if let t = City.town == nil ? M.gps : M.goal { blip(t, Paper.rose, Art.drop, 38, clamp: true) }
        for k in n..<blipPool.count { blipPool[k].isHidden = true }
    }

    /// quarter, health, street: the sheets above and below the map
    private func column(_ g: Game) {
        let x = HUD.side, top = room.height - HUD.mapBottom
        let street = sample?.road ?? g.street
        if street != streetNow {
            streetNow = street
            pave(street)
            quarter.show(areaNow.isEmpty ? nil : areaNow) {
                Strip(pieces: [.init(things: [.text(areaNow, 21)], left: 16, right: 16, least: HUD.snip(-38))], height: 34)
            }
            road.show(street.isEmpty ? nil : street) {
                // a long name is cut a little smaller, and then it may reach beyond the map
                let text = Paper.proper(street, french: true), w = Cut.word(text, 22).width
                let h = min(22, 22 * 426 / w)
                return Strip(pieces: [.init(things: [.cut(text, h)], left: 16, right: 16, least: HUD.snip(HUD.mapHeight + 30))], height: 42)
            }
        }
        quarter.place = CGPoint(x: x, y: top - 38)
        road.place = CGPoint(x: x, y: top + HUD.mapHeight + 30)
        let left = g.player.hp <= 0 ? 0 : max(1, Int((g.player.hp / 100 * 12).rounded(.up))), low = left <= 4
        health.show("health \(left)") {
            Strip(
                pieces: [
                    .init(
                        things: [.row(left, of: 12, HUD.snip(HUD.mapHeight + 4) - 14)], ink: low ? Paper.rose : Paper.white, left: 7,
                        right: 7)
                ], height: 26)
        }
        health.place = CGPoint(x: x, y: top + HUD.mapHeight + 4)
    }
    /// the street one is in lies pale on the map
    private func pave(_ name: String) {
        guard let t = City.town?.graph, let k = t.names.firstIndex(of: name), !name.isEmpty else { return here.set(pieces: []) }
        here.set(
            pieces: t.edges.filter { Int($0.name) == k }.prefix(200).map {
                (HUD.local(t.p[Int($0.a)]), HUD.local(t.p[Int($0.b)]), max(5, CGFloat($0.wide)))
            })
    }

    /// bottom right: the car and its radio, or what she holds
    private func possessions(_ g: Game) {
        let P = g.player, right = room.width - HUD.side, bottom = room.height - HUD.foot
        let v = P.vehicle, failing = (v?.health ?? 100) < 32
        dial.show(v == nil ? nil : "dial \(carName) \(failing)") {
            Strip(
                pieces: [
                    .init(
                        things: [.text(carName, 24)], ink: failing ? Paper.rose : Paper.white, left: 19, right: 16),
                    .init(things: [.room(76), .text("km/h", 23)], left: 16, right: 18, gap: 10)
                ], height: 62, straight: .right)
        }
        dial.place = CGPoint(x: right - dial.width, y: bottom - 62)
        if let v { dial.fill(0, "\(Int(abs(v.speed) * 3.6))", 38, 76, .init(gap: 5), ink: Paper.rose, right: true) }
        let station = Audio.names[g.audio.station]
        radio.show(v == nil ? nil : station) { Strip(pieces: HUD.pieces(station, 20, keys: false), height: 36, straight: .right) }
        radio.place = CGPoint(x: right - radio.width, y: bottom - 102)
        let gun = P.weapon == .pistol
        arms.show(v != nil ? nil : "arms \(P.weapon) \(french)") {
            Strip(
                pieces: [.init(things: [.text(P.weapon.name, 25)], left: 26)]
                    + (gun ? [.init(things: [.room(58)], left: 18, right: 18)] : []),
                height: 52, straight: .right)
        }
        arms.place = CGPoint(x: right - arms.width, y: bottom - 52)
        if gun { arms.fill(0, "\(P.ammo)", 30, 58) }
    }

    /// A new task gets a brief change of ink. The route stays rose.
    private func doing(_ g: Game, _ M: Missions, _ dt: Float) {
        let story = sample?.task ?? g.story?.objective ?? ""
        let raw = City.town == nil ? M.objective : story.isEmpty ? g.errands?.destination ?? "" : story
        if raw != told.raw {
            told = (raw, raw, "", "", false)
            if let r = raw.range(of: " · \\d+:\\d\\d$", options: .regularExpression) {
                told.clock = String(raw[r].dropFirst(3))
                told.text.removeSubrange(r)
            }
            told.name = told.text.filter { !$0.isNumber }
            told.keys = told.text.split(separator: " ").contains { HUD.keys.contains(String($0)) }
        }
        let text = told.text
        var clock = told.clock, rank = "", share = ""
        if City.town == nil, let c = M.clock { clock = String(format: "%d:%02d", Int(c) / 60, Int(c) % 60) }
        let place = M.place.split(separator: " ").map(String.init)
        if let first = place.first {
            rank = first
            share = Paper.proper(place.dropFirst().joined(separator: " "), french: french)
        }
        if told.name != taskNow {
            taskNow = told.name
            freshT = text.isEmpty ? 0 : 4
            if !text.isEmpty { task.again() }
        }
        freshT -= dt
        let fresh = freshT > 0, hurry = !clock.isEmpty && clock.hasPrefix("0:0")
        let key = "task \(text)|\(rank)|\(share.isEmpty)|\(clock.count)|\(fresh)|\(french)|\(room.width)"
        task.show(text.isEmpty && rank.isEmpty ? nil : key) {
            var pieces = HUD.pieces(text, 26, keys: told.keys)
            if fresh, !pieces.isEmpty { pieces[0].ink = Paper.rose }
            if !rank.isEmpty { pieces.insert(.init(things: [.cut(rank, 27, .init(gap: 8))]), at: 0) }
            if !clock.isEmpty { pieces.append(.init(things: [.room(clock.count > 4 ? 92 : 72)])) }
            if !share.isEmpty { pieces.append(.init(things: [.room(78)])) }
            let most = room.width - HUD.side * 2 - max(280, purse.width) - 40
            return Strip(pieces: pieces, height: 52).fitted(most)
        }
        task.place = CGPoint(x: HUD.side, y: 52)
        if !clock.isEmpty { task.fill(0, clock, 27, clock.count > 4 ? 92 : 72, ink: hurry ? Paper.rose : Paper.white) }
        if !share.isEmpty { task.fill(clock.isEmpty ? 0 : 1, share, 27, 78) }
        let n = Int(M.count)
        count.show(n < 1 ? nil : "count \(n)") {
            Strip(
                pieces: [.init(things: [.cut("\(n)", 126)], left: 52, right: 52)], height: 194,
                straight: .none)
        }
        count.place = CGPoint(x: (room.width - count.width) / 2, y: room.height * 0.27)
    }

    /// bottom middle: who says what, and otherwise which key does what
    private func talking(_ g: Game, _ M: Missions) {
        let bottom = room.height - HUD.foot
        let left = max(road.on ? road.box.maxX : 0, HUD.side + HUD.snip(HUD.mapHeight)) + 28
        let right = (dial.on ? min(dial.box.minX, radio.box.minX) : arms.box.minX) - 28
        func lay(_ s: Slip) {
            s.place = CGPoint(x: max(left + s.strip.over, min(right - s.width, (room.width - s.width) / 2)), y: bottom - s.strip.height)
        }
        let l = M.lines.first, wide = right - left - 40
        if let l, !said.says.hasPrefix("say \(l.0) \(l.1)") { said.again() }
        said.show(l.map { "say \($0.0) \($0.1) \(Int(wide / 40))" }) {
            guard let l else { return Strip(pieces: []) }
            let name = Strip.Piece(
                things: [.cut(Missions.names[l.0], 23)], ink: Paper.people[l.0], left: 18, right: 18)
            let text = Paper.proper(l.1, french: french)
            func strip(_ h: CGFloat) -> Strip {
                Strip(pieces: [name, .init(things: [.text(text, h)], left: 22, right: 24)], height: 66, straight: .none).fitted(wide)
            }
            let s = strip(34)
            return s.height > 115 ? strip(29) : s
        }
        lay(said)
        let text = sample?.ask ?? g.errands.map { $0.line.isEmpty ? near(g) : $0.line } ?? near(g)
        ask.show(l != nil || g.player.gone || text.isEmpty ? nil : "ask \(text) \(Int(wide / 40)) \(french)") {
            for h: CGFloat in [26, 24] {
                let s = Strip(pieces: HUD.pieces(text, h, keys: true), height: 52, straight: .none)
                if s.width <= wide { return s }
            }
            return Strip(pieces: HUD.pieces(text, 23, keys: true), height: 52, straight: .none).fitted(wide)
        }
        lay(ask)
    }

    /// nothing lies on anything else, and everything is on the picture
    func promptsClear() -> Bool {
        if play.isHidden { return true }
        let sheet = CGRect(x: HUD.side, y: room.height - HUD.mapBottom, width: HUD.snip(HUD.mapHeight), height: HUD.mapHeight)
        let all = slips.filter(\.on).map { ($0.says, $0.box) } + [("map", sheet)]
        for (i, (name, a)) in all.enumerated() {
            if a.minX < -1 || a.maxX > room.width + 1 || a.minY < 0 || a.maxY > room.height { return overlap(name, "the edge") }
            for (other, b) in all.dropFirst(i + 1) where a.insetBy(dx: 1, dy: 1).intersects(b) {
                // neighbours in one column share their leaning side
                if !a.insetBy(dx: 12, dy: 1).intersects(b) { continue }
                return overlap(name, other)
            }
        }
        return true
    }
    private func overlap(_ a: String, _ b: String) -> Bool {
        SelfTest.log("on the screen \"\(a)\" touches \"\(b)\"")
        return false
    }
    func near(_ g: Game) -> String {
        if g.player.gone { return "" }
        if g.player.vehicle != nil { return "" }
        for v in g.vehicles where !v.dead && dist(v.pos, g.player.pos) < v.hl + 2.4 && v.contains(g.player.pos, 2.1) && len(v.vel) < 9 {
            return (g.errands?.use ?? "E") + "  ·  " + v.spec.name
        }
        return ""
    }
    func countPictures(_ elapsed: Float, show: Bool) {
        if !show { rate.show(nil) { Strip(pieces: []) } }
        guard show else { return }
        rateTime += Double(elapsed)
        pictures += 1
        if rateTime >= 0.5 {
            let n = Int((Double(pictures) / rateTime).rounded())
            rate.show("\(n)\(french)") {
                Strip(
                    pieces: [.init(things: [.cut("\(n)", 20), .text(L("images/s", "fps"), 19)], left: 16, right: 14, gap: 7)], height: 34,
                    straight: .right)
            }
            rate.place = CGPoint(x: room.width - HUD.side - rate.width, y: 10)
            rateTime = 0
            pictures = 0
        }
    }
}

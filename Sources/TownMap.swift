import SpriteKit
import simd

/// Only one viewport can be in flight. Skipped wheel events still move the coarse sheet immediately.
final class TownMap {
    private struct Picture {
        let frame: MapFrame, texture: SKTexture, labels: [MapLabel]
    }
    private let worker = DispatchQueue(label: "town map", qos: .userInitiated), lock = NSLock()
    private var drawing: MapDrawing?, ready: Picture?, busy = false
    private let fine = SKSpriteNode(), bar = SKSpriteNode(color: NSColor(Paper.white), size: .zero)
    private let key = SKSpriteNode()
    private var requestedLanguage: Bool?, readyKey: (Bool, SKTexture)?, routeScale: CGFloat = 0
    private(set) var language: Bool?
    private(set) var shown: MapFrame?, labels: [MapLabel] = [], active = false, peakMS = 0.0
    let town: Town
    var frame = MapFrame(size: .zero, centre: .zero, scale: 1)
    private var size = CGSize.zero
    var minimum: Float { MapFrame.minimum(town.box.1 - town.box.0, frame.size) }
    static func keyScale(_ size: CGSize) -> CGFloat { min(1.5, size.width / 1020, size.height / 550) }
    private var k: CGFloat { Self.keyScale(size) }
    private var bottom: CGFloat { 72 * k }
    var centreButton: CGRect { CGRect(x: size.width / 2 + 318 * k, y: 12 * k, width: 172 * k, height: 48 * k) }

    init(_ t: Town, _ hud: HUD) {
        town = t
        hud.bigSprite.addChild(fine)
        fine.zPosition = 0.5
        fine.isHidden = true
        hud.bigMap.addChild(bar)
        bar.zPosition = 10
        bar.addChild(key)
        key.zPosition = 1
        hud.bigRoute.set(Array(repeating: .zero, count: 200), 1)
        hud.bigRoute.set([], 1)
    }

    private var activePins = false
    func close() {
        active = false
        activePins = false
    }

    func zoom(_ factor: Float, _ point: CGPoint? = nil) {
        guard active else { return }
        let offset = point.map { frame.offset(CGPoint(x: $0.x, y: $0.y - bottom)) } ?? .zero
        frame.zoom(factor, around: offset, minimum: minimum)
    }

    func recenter(_ player: V2) {
        frame.centre = player
        frame.scale = max(frame.scale, sqrt(minimum * MapFrame.maximum))
    }

    func pan(_ dx: CGFloat, _ dy: CGFloat) {
        frame.centre += V2(-Float(dx), Float(dy)) / frame.scale
    }

    func click(_ p: CGPoint, _ g: Game) {
        guard active && g.mode == .map else { return }
        if centreButton.contains(p) {
            recenter(g.player.pos)
        } else if p.y >= bottom {
            let world = frame.world(V2(Float(p.x), Float(size.height - p.y)))
            g.missions.mark(world)
            g.audio.oneShot(.tick)
        }
    }

    private func request(_ wanted: MapFrame, _ testing: Bool) {
        busy = true
        worker.async { [self] in
            autoreleasepool {
                // 11 MB of outlines, so not before the map is opened for the first time
                let outlines = drawing ?? MapDrawing(town)
                drawing = outlines
                let (image, labels) = outlines.draw(wanted)
                let texture = SKTexture(cgImage: image)
                let picture = Picture(frame: wanted, texture: texture, labels: labels)
                let finish = { [self] in
                    lock.lock()
                    ready = picture
                    lock.unlock()
                }
                // Offscreen tests run without an AppKit event loop.
                if testing { finish() } else { texture.preload(completionHandler: finish) }
            }
        }
    }

    private func refresh(_ testing: Bool) {
        if busy && lock.try() {
            let new = ready
            ready = nil
            lock.unlock()
            if let new {
                busy = false
                shown = new.frame
                labels = new.labels
                let scale = CGFloat(new.frame.scale)
                fine.texture = new.texture
                fine.size = CGSize(width: new.frame.size.width / scale, height: new.frame.size.height / scale)
                fine.position = HUD.local(new.frame.centre)
            }
        }
        if !busy && shown != frame { request(frame, testing) }
        if let shown {
            let ratio = frame.scale / shown.scale
            fine.isHidden = ratio > 1.45 || ratio < 0.7
        }
    }

    // Two lines leave a wide click target even in the smallest window.
    private func legend() {
        if requestedLanguage != french {
            let fr = french
            requestedLanguage = fr
            let signs: [(MapPin?, CGColor, String)] = [
                (nil, Paper.white, L("Vous", "You")), (.goal, Paper.rose, L("Destination", "Destination")),
                (.giver, Paper.people[1], L("Histoire", "Story")), (.counter, Paper.white, L("Courses", "Deliveries")),
                (.counter, Paper.street, L("Fermé", "Closed")), (.garage, Paper.white, "Garage"),
                (.find, Paper.fold, L("Trouvé", "Found")), (.shut, Paper.white, L("Pont fermé", "Closed bridge"))
            ]
            let centre = L("Recentrer", "Centre on me")
            let help = L(
                "Clic pour placer un repère · Glisser pour déplacer · Molette ou + / − pour zoomer · M pour fermer",
                "Click to set a waypoint · Drag to move · Scroll or + / − to zoom · M to close")
            let title = L("Carte", "Map")
            worker.async { [self] in
                let texture = Art.t(2000, 144) { c in
                    c.scaleBy(x: 2, y: 2)
                    Cut.word(title, 34, .large).draw(c, 14, 19, Paper.rose)
                    let names = signs.reduce(CGFloat.zero) { $0 + Paper.width(Paper.line($1.2, Paper.plain(16), Paper.ink)) }
                    let font = Paper.plain(16 * min(1, (646 - CGFloat(signs.count) * 34) / names))
                    var x: CGFloat = 154
                    for (pin, ink, name) in signs {
                        if let pin {
                            pin.draw(c, CGPoint(x: x, y: 23), ink)
                        } else {
                            // the player's own arrow, white with an ink rim
                            let arrow = Paper.polygon([(x, 12), (x + 8, 33), (x - 8, 33)])
                            c.setStrokeColor(Paper.ink)
                            c.setLineWidth(6)
                            c.setLineJoin(.bevel)
                            c.addPath(arrow)
                            c.strokePath()
                            c.setFillColor(ink)
                            c.addPath(arrow)
                            c.fillPath()
                        }
                        let l = Paper.line(name, font, Paper.ink)
                        Paper.put(l, c, x + 14, 28)
                        x += 34 + Paper.width(l)
                    }
                    Paper.text(help, c, 144, 56, 16, Paper.quiet, wide: 646)
                    c.addPath(Paper.polygon([(818, 12), (990 - 48 * Paper.angle, 12), (990, 60), (818, 60)]))
                    c.setFillColor(Paper.rose)
                    c.fillPath()
                    Cut.word("C", 18).draw(c, 833, 27, Paper.ink)
                    Paper.text(centre, c, 857, 42, 18, Paper.ink, bold: true, wide: 119)
                }
                lock.lock()
                readyKey = (fr, texture)
                lock.unlock()
            }
        }
        if lock.try() {
            let next = readyKey
            readyKey = nil
            lock.unlock()
            if let (fr, texture) = next, fr == french {
                language = fr
                key.texture = texture
            }
        }
    }

    func update(_ hud: HUD, _ game: Game) {
        let start = Town.clock
        defer { peakMS = max(peakMS, (Town.clock - start) * 1000) }
        let dt = min(game.lastDt, 0.05), input = game.input
        if language != french || requestedLanguage != french { legend() }
        if !active || size != hud.size {
            size = hud.size
            frame.size = CGSize(width: size.width, height: size.height - bottom)
            bar.size = CGSize(width: size.width, height: bottom)
            bar.position.y = -frame.size.height / 2
            key.size = CGSize(width: 1000 * k, height: bottom)
            if !active {
                frame.centre = game.player.pos
                frame.scale = sqrt(minimum * MapFrame.maximum)
                active = true
            } else {
                zoom(1)
            }
        }
        if input.rt != input.lt { zoom(exp((input.rt - input.lt) * dt * 1.6)) }
        frame.centre += V2(input.lx, -input.ly) * (dt * 560 / frame.scale)
        if let j = game.errands, !activePins || frame.finds.count != j.progress.found.count {
            frame.counters = j.district.counters.filter { j.open($0.1) }.map(\.0.stand)
            frame.closed = j.district.counters.filter { !j.open($0.1) }.map(\.0.stand)
            frame.garage = j.district.garage?.stand
            frame.finds = j.district.finds.filter { j.progress.found.contains($0.id) }.map(\.view)
            activePins = true
        }
        frame.player = game.player.pos
        frame.goal = game.missions.goal
        let givers = game.story?.givers ?? []
        frame.stories = givers.map(\.1)
        frame.givers = givers.map(\.0.rawValue)
        frame.constrain(town.box.0, town.box.1, dt)
        let z = CGFloat(frame.scale), l = HUD.local(frame.centre)
        hud.bigScale = z
        hud.bigSprite.setScale(z)
        hud.bigSprite.position = CGPoint(x: -l.x * z, y: bottom / 2 - l.y * z)
        func screen(_ p: V2) -> CGPoint {
            let q = frame.project(p) - frame.half
            return CGPoint(x: CGFloat(q.x), y: bottom / 2 - CGFloat(q.y))
        }
        hud.bigMe.position = screen(game.player.pos)
        hud.bigMe.zRotation = CGFloat(game.player.heading) - .pi
        hud.bigMe.setScale(1.1 * k)
        let m = game.missions!
        let id =
            m.route.count &+ Int((m.goal?.x ?? 0) * 7) &+ Int((m.goal?.y ?? 0) * 23)
            &+ Int((m.route.first?.x ?? 0) * 3) &* 31 &+ Int((m.route.first?.y ?? 0) * 5) &* 1009
        if id != hud.bigKey || z != routeScale {
            hud.bigKey = id
            routeScale = z
            frame.route = TownLead.thin(m.route, to: 200)
            hud.bigRoute.set(frame.route.map(HUD.local), 5 * k / z)
        }
        refresh(game.testing)
        hud.bigMark.isHidden = m.goal == nil
        let lost = m.goal != nil && m.nowhere
        hud.bigNote.show(lost ? "nowhere \(french)" : nil) {
            Strip(
                pieces: [.init(things: [.text(L("Aucun itinéraire trouvé", "No route found"), 22)], paper: Paper.white, ink: Paper.ink)],
                height: 40)
        }
        if let w = m.goal {
            let q = screen(w)
            hud.bigMark.position = q
            hud.bigMark.setScale(k)
            let left = hud.room.width / 2 - 15, top = hud.room.height / 2 - 15
            hud.bigNote.place = CGPoint(
                x: max(-left, min(q.x / hud.K - hud.bigNote.width / 2, left - hud.bigNote.width)),
                y: max(-top, min(-q.y / hud.K - 68, top - bottom / hud.K - 40)))
        }
        hud.bigNote.move(0, hud.room)
    }
}

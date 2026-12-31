import AppKit
import SpriteKit
import GameController
import Metal
import QuartzCore

final class GameView: NSView {
    private var mapDown: CGPoint?, mapLast: CGPoint?
    var game: Game!, captured = false, quiet = false
    let metal = CAMetalLayer()
    override init(frame f: NSRect) {
        super.init(frame: f)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }
    required init?(coder: NSCoder) { nil }
    override func makeBackingLayer() -> CALayer {
        metal.device = GPU.dev
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.maximumDrawableCount = 3
        metal.isOpaque = true
        return metal
    }
    /// very large screens are drawn at 3.7 K at most
    func fit() {
        let k = window?.backingScaleFactor ?? 2, w = bounds.width * k, h = bounds.height * k, f = min(1, 3000 / max(w, h * 1.5))
        if w < 2 || h < 2 { return }
        metal.contentsScale = k * f
        metal.drawableSize = CGSize(width: (w * f).rounded(), height: (h * f).rounded())
    }
    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        fit()
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        fit()
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func capture(_ on: Bool) {
        if on == captured || quiet { return }
        captured = on
        CGAssociateMouseAndMouseCursorPosition(on ? 0 : 1)
        if on {
            NSCursor.hide()
        } else {
            NSCursor.unhide()
            game.input.clear()
        }
    }
    func sync() {
        let play = game.mode == .play || game.mode == .over
        capture(play && NSApp.isActive && window?.isKeyWindow == true)
    }
    override func keyDown(with e: NSEvent) {
        // Unbound keys and the language switch also cancel a pending restart.
        if game.mode == .paused && !e.isARepeat && e.charactersIgnoringModifiers?.lowercased() != "n" {
            game.input.hit("cancel")
        }
        if e.modifierFlags.contains(.command) {
            super.keyDown(with: e)
            return
        }
        if game.card.on {
            if !e.isARepeat { game.input.hit("card") }
            return
        }
        if (game.mode == .menu || game.mode == .paused), let key = SettingsPage.key(e.keyCode) {
            if !e.isARepeat || (123...126).contains(e.keyCode) { game.input.hit(key) }
            return
        }
        if game.mode == .map, let map = game.hud.townMap {
            switch e.charactersIgnoringModifiers {
            case "+", "=":
                game.later { map.zoom(1.25) }
                return
            case "-", "−":
                game.later { map.zoom(0.8) }
                return
            default: break
            }
        }
        if e.isARepeat { return }
        game.input.key(e.keyCode, true)
        switch e.keyCode {
        case 53: game.input.hit("esc")
        case 36, 76: game.input.hit("return")
        case 48: game.input.hit("tab")
        case 18: game.input.hit("1")
        case 19: game.input.hit("2")
        case 20: game.input.hit("3")
        default: break
        }
        switch (e.charactersIgnoringModifiers ?? "").lowercased() {
        case "e", "f": game.input.hit("use")
        case "m": game.input.hit("map")
        case "h": game.input.hit("horn")
        case "r": game.input.hit("radio")
        case "c": game.input.hit("cam")
        case "j": game.input.hit("job")
        case "n": game.input.hit("n")
        case "x": game.input.hit("next")
        case "l": game.input.hit("language")
        default: break
        }
    }
    override func keyUp(with e: NSEvent) { game.input.key(e.keyCode, false) }
    override func flagsChanged(with e: NSEvent) {
        if game.card.on && !e.modifierFlags.intersection([.shift, .option, .control, .function, .capsLock]).isEmpty {
            return game.input.hit("card")
        }
        game.input.shift = e.modifierFlags.contains(.shift)
        if game.mode == .paused { game.input.hit("cancel") }
    }
    override func mouseMoved(with e: NSEvent) { if captured { game.input.mouse(Float(e.deltaX), Float(e.deltaY)) } }
    override func mouseDragged(with e: NSEvent) {
        guard let down = mapDown, game.mode == .map, let map = game.hud.townMap else { return mouseMoved(with: e) }
        let p = convert(e.locationInWindow, from: nil)
        if mapLast == nil && hypot(p.x - down.x, p.y - down.y) < 4 { return }
        let from = mapLast ?? down
        mapLast = p
        game.later { map.pan(p.x - from.x, p.y - from.y) }
    }
    override func magnify(with e: NSEvent) {
        guard game.mode == .map, let map = game.hud.townMap else { return }
        let p = convert(e.locationInWindow, from: nil), factor = max(0.1, 1 + Float(e.magnification))
        game.later { map.zoom(factor, p) }
    }
    override func rightMouseDragged(with e: NSEvent) { mouseMoved(with: e) }
    override func scrollWheel(with e: NSEvent) {
        if game.mode == .map, let map = game.hud.townMap {
            let p = convert(e.locationInWindow, from: nil)
            let change = Float(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.008 : 0.17)
            game.later { map.zoom(exp(clampf(change, -1, 1)), p) }
            return
        }
        if captured && abs(e.deltaY) > 1.5 && e.phase == [] && e.momentumPhase == [] { game.input.hit("next") }
    }
    override func mouseDown(with e: NSEvent) {
        if game.card.on { return game.input.hit("card") }
        switch game.mode {
        case .menu, .paused:
            let p = convert(e.locationInWindow, from: nil), g = game!
            g.later { g.hud.menuClick(p, g) }
        case .map:
            let p = convert(e.locationInWindow, from: nil)
            let g = game!
            if g.hud.townMap != nil {
                mapDown = p
                mapLast = nil
                return
            }
            g.later {
                let w = g.hud.world(p)
                g.missions.mark(w)
                g.audio.oneShot(.tick)
            }
        default: if captured { game.input.mouseL = true } else { sync() }
        }
    }
    override func mouseUp(with e: NSEvent) {
        game.input.mouseL = false
        defer {
            mapDown = nil
            mapLast = nil
        }
        guard mapDown != nil, mapLast == nil, game.mode == .map else { return }
        let p = convert(e.locationInWindow, from: nil), g = game!
        g.later { g.hud.townMap?.click(p, g) }
    }
    override func rightMouseDown(with e: NSEvent) {
        if game.card.on { return game.input.hit("card") }
        game.input.mouseR = true
    }
    override func otherMouseDown(with e: NSEvent) {
        if game.card.on { return game.input.hit("card") }
        super.otherMouseDown(with: e)
    }
    override func rightMouseUp(with e: NSEvent) { game.input.mouseR = false }
}

final class LoadView: NSView {
    var first = false, programs = 0, people = 0, made = 0, sewn = 0
    func count(_ event: Startup.Progress) {
        switch event {
        case .programs(let n):
            programs = n
            Startup.session?.step("preparing \(n) programs")
        case .people(let n):
            people = n
            Startup.session?.step("sewing \(n) people")
        case .programDone: made += 1
        case .personDone: sewn += 1
        }
        // The title stays still. Only the progress line below it changes.
        setNeedsDisplay(NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height / 2))
        subviews.first?.needsDisplay = true
    }
    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let k = max(0.5, min(bounds.height / 1080, bounds.width / 1728)), w = bounds.width / k, h = bounds.height / k
        c.translateBy(x: 0, y: bounds.height)
        c.scaleBy(x: k, y: -k)
        c.setFillColor(Paper.white)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        if r.maxY > bounds.height / 2 {
            let title = Cut.titleFrame(CGSize(width: w, height: h))
            Cut.word("PANAME", title.height).draw(c, title.minX, title.minY, Paper.rose)
        }
        work(c, h * 0.60)
    }

    /// Shared with the opening if the street is still being prepared.
    func work(_ c: CGContext, _ y: CGFloat, onInk: Bool = false) {
        let ink = onInk ? Paper.white : Paper.ink
        c.saveGState()
        defer { c.restoreGState() }
        let k = max(0.5, min(bounds.height / 1080, bounds.width / 1728))
        let width = bounds.width / k * 0.9
        c.translateBy(x: width / 18, y: y)
        let total = programs + people
        let done = min(total, made + sewn)
        let label = first ? Startup.preparing : L("Chargement…", "Loading…")
        Paper.put(Paper.line(label, Paper.bold(36), ink), c, 0, 37)
        if first {
            let note = L(
                "Comptez 35 à 90 secondes, puis environ 5 secondes les fois suivantes.",
                "This takes 35 to 90 seconds now and about 5 seconds next time.")
            Paper.put(Paper.line(note, Paper.plain(28), onInk ? Paper.faint : Paper.quiet), c, 0, 89)
        }
        if total > 0 {
            let percent = Paper.proper(L("\(100 * done / total) %", "\(100 * done / total)%"), french: french)
            let number = Cut.word(percent, 38)
            number.draw(c, width - number.width, 0, ink)
            let y: CGFloat = first ? 130 : 80
            c.setFillColor(onInk ? Paper.quiet : Paper.faint)
            c.fill(CGRect(x: 0, y: y, width: width, height: 16))
            let x = width * CGFloat(done) / CGFloat(total)
            c.setFillColor(onInk ? Paper.white : Paper.fold)
            c.addPath(Paper.polygon([(0, y), (max(0, x - 16 * Paper.angle), y), (x, y + 16), (0, y + 16)]))
            c.fillPath()
        }
    }
}

/// The display link belongs to the game's thread. While macOS redraws the window it now and then calls on the main thread as well, even while a picture is being worked out: then two
/// threads changed the same game, and it crashed. So one picture is let in at a time, and none whose moment has been shown already
final class OnePicture {
    private let lock = NSLock()
    private var last: TimeInterval = 0
    /// seconds since the last picture, or nil if this one is to be left out. After a time, `end` has to follow on the same thread
    func begin(_ t: TimeInterval) -> Float? {
        guard lock.try() else { return nil }
        if last > 0 && t <= last {
            lock.unlock()
            return nil
        }
        defer { last = t }
        return last == 0 ? 0.016 : Float(t - last)
    }
    func end() { lock.unlock() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, CAMetalDisplayLinkDelegate {
    var window: NSWindow!, view: GameView!, game: Game!, slowT: Float = 0, avg: Float = 0.016, sharp = Sharpness(),
        level = AutoQuality(),
        link: CAMetalDisplayLink?, pad: [String: Bool] = [:], timer: Timer?
    func applicationDidFinishLaunching(_ n: Notification) {
        french = Settings.read().language.isFrench
        menuBar()
        let device = MTLCreateSystemDefaultDevice()
        var check = StartCheck.current(device)
        if let problem = check.problem { Startup.fail(problem) }
        if Startup.release {
            let sizes = Bundle.main.object(forInfoDictionaryKey: "PanameFiles") as? [String: Int] ?? [:]
            check.missing = StartCheck.missingFile(in: Bundle.main.resourceURL ?? Bundle.main.bundleURL, sizes: sizes)
            if let problem = check.problem { Startup.fail(problem) }
        }
        Startup.chooseQuality(slow: check.slow)
        if !Settings.isolated {
            Startup.session = SessionLog(beside: Game.saveURL, chip: device?.name ?? "Apple")
            previousReport = Startup.session?.begin()
        }
        let scr = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let small = ProcessInfo.processInfo.environment["QUIT"] != nil, w = small ? 480 : min(1600, scr.width * 0.92),
            h = small ? 300 : min(1000, scr.height * 0.92)  // small: out of the way, for the quitting test
        window = NSWindow(
            contentRect: NSRect(
                x: small ? scr.minX + 12 : scr.midX - w / 2, y: small ? scr.minY + 12 : scr.midY - h / 2, width: w, height: h),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Paname"
        window.backgroundColor = NSColor(Paper.ink)
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        window.minSize = NSSize(width: 900, height: 560)
        window.isReleasedWhenClosed = false
        let load = LoadView(frame: window.contentView!.bounds)
        load.autoresizingMask = [.width, .height]
        self.load = load
        load.first = !Settings.isolated && UserDefaults.standard.string(forKey: "prepared") != Startup.version
        Startup.update = { [weak load] event in load?.count(event) }
        window.contentView = load
        _ = NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in
            if let c = n.object as? GCController { self?.listen(c) }
        }
        for controller in GCController.controllers() { listen(controller) }
        if !small && Settings.read().opens && (watched || !CommandLine.arguments.contains("--selfie")) { open(load) }
        if CommandLine.arguments.contains("--selfie") {
            window.orderFrontRegardless()
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            Startup.session?.step("graphics and city")
            Closet.waits = true
            let g = Game(silent: CommandLine.arguments.contains("--selfie")) { _ in }
            DispatchQueue.main.async { self.ready(g) }
        }
    }
    // MARK: the studio opening
    private var load: LoadView?, opening: WhoeverView?
    private let padLock = NSLock()
    private var skipped = Set<GCControllerButtonInput>()
    private var shown = 0, drawn = 0
    /// the loading page, over the game's first dark pictures
    private var cover: LoadView?
    /// Play the full opening once. Later starts begin on the finished name. The game goes on loading behind it.
    private func open(_ load: LoadView) {
        let v = WhoeverView(frame: load.bounds)
        v.autoresizingMask = [.width, .height]
        v.load = load
        v.from = (watched ? CommandLine.arguments.contains("--short") : UserDefaults.standard.bool(forKey: "opened")) ? Whoever.home : 0
        v.done = { [weak self] in
            if !Settings.isolated { UserDefaults.standard.set(true, forKey: "opened") }
            guard let self else { return }
            padLock.withLock { self.opening = nil }
            self.load = nil
        }
        padLock.withLock { opening = v }
        load.addSubview(v)
        if watched { watch(v) }
        v.begin()
    }
    /// --selfie <folder> --opening [--short]: writes down when every moment came, keeps a picture of each, and ends in the title.
    /// With --press key or --press click somebody is in a hurry after a second.
    private let watched = CommandLine.arguments.contains("--opening")
    private func watch(_ v: WhoeverView) {
        let folder = CommandLine.arguments.firstIndex(of: "--selfie").map { CommandLine.arguments[$0 + 1] } ?? ".",
            t0 = CACurrentMediaTime()
        var said = ""
        func say(_ s: String) {
            said += String(format: "%6.2f s  %@\n", CACurrentMediaTime() - t0, s)
            try? said.write(toFile: folder + "/opening.txt", atomically: true, encoding: .utf8)
        }
        Whoever.heard = { [weak v] name in
            say(name + (v?.ready == true ? "" : "  (the game is still loading)"))
            guard let v, let m = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: m)
            try? m.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
        }
        if let i = CommandLine.arguments.firstIndex(of: "--press") {
            let click = CommandLine.arguments[i + 1] == "click"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                say(click ? "a click" : "a key")
                let when = ProcessInfo.processInfo.systemUptime, at = NSPoint(x: 300, y: 300), n = window.windowNumber
                let e =
                    click
                    ? NSEvent.mouseEvent(
                        with: .leftMouseDown, location: at, modifierFlags: [], timestamp: when, windowNumber: n, context: nil,
                        eventNumber: 0,
                        clickCount: 1, pressure: 1)
                    : NSEvent.keyEvent(
                        with: .keyDown, location: at, modifierFlags: [], timestamp: when, windowNumber: n, context: nil, characters: " ",
                        charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)
                if let e { NSApp.postEvent(e, atStart: false) }
            }
        }
        let done = v.done
        v.done = { [weak self] in
            done?()
            say(
                "over; the title has the window: \(self?.window.contentView is GameView), \(self?.window.contentView?.subviews.count ?? -1) views on it"
            )
            self?.photo = folder + "/title.jpg"
            // the way a player ends it: so this also checks that the game closes cleanly
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
        }
    }
    var previousReport: URL?
    private var changingScreen = false, pendingScreen: Bool?
    private func fullScreen(_ on: Bool) {
        if changingScreen {
            pendingScreen = on
            return
        }
        if on == window.styleMask.contains(.fullScreen) { return }
        changingScreen = true
        window.toggleFullScreen(nil)
    }
    private func screenChanged() {
        changingScreen = false
        if let wanted = pendingScreen {
            pendingScreen = nil
            fullScreen(wanted)
            if changingScreen { return }
        }
        guard let game else { return }
        let on = window.styleMask.contains(.fullScreen)
        game.later {
            if game.settings.fullScreen == on { return }
            game.settings.fullScreen = on
            game.settings.save()
        }
    }
    func windowDidEnterFullScreen(_ n: Notification) { screenChanged() }
    func windowDidExitFullScreen(_ n: Notification) { screenChanged() }
    func windowDidFailToEnterFullScreen(_ w: NSWindow) { screenChanged() }
    func windowDidFailToExitFullScreen(_ w: NSWindow) { screenChanged() }

    func ready(_ g: Game) {
        Startup.update = nil
        Startup.session?.step("ready")
        if !Settings.isolated { UserDefaults.standard.set(Startup.version, forKey: "prepared") }
        game = g
        g.page.previousReport = previousReport
        g.page.changed = { [weak self] old, new in
            DispatchQueue.main.async {
                if new.language != old.language { self?.menuBar() }
                if new.fullScreen != old.fullScreen { self?.fullScreen(new.fullScreen) }
            }
        }
        view = GameView(frame: window.contentView!.bounds)
        view.game = g
        view.autoresizingMask = [.width, .height]
        let loading = window.contentView as? LoadView
        window.contentView = view
        view.fit()
        if let opening {
            opening.frame = view.bounds
            view.addSubview(opening)
        } else if let loading {
            // the white page stays until the street has its light
            loading.frame = view.bounds
            loading.autoresizingMask = [.width, .height]
            view.addSubview(loading)
            cover = loading
        }
        window.makeFirstResponder(view)
        window.acceptsMouseMovedEvents = true
        if window.styleMask.contains(.fullScreen) { screenChanged() } else { fullScreen(g.settings.fullScreen) }
        let th = Thread { [unowned self] in
            let l = CAMetalDisplayLink(metalLayer: view.metal)
            l.delegate = self
            l.preferredFrameLatency = 2
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .current, forMode: .default)
            link = l
            loop = CFRunLoopGetCurrent()
            while !Thread.current.isCancelled {
                autoreleasepool { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.5)) }
            }
            ended.signal()
        }
        th.qualityOfService = .userInteractive
        th.stackSize = 4 << 20
        th.name = "game"
        th.start()
        gameThread = th
        var lastMode: Game.Mode?
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [unowned self] _ in
            view.sync()
            let mode = g.mode
            if lastMode != mode {
                Startup.session?.record("Screen \(mode)")
                lastMode = mode
            }
        }
        if !watched, let i = CommandLine.arguments.firstIndex(of: "--selfie") { selfie(CommandLine.arguments[i + 1]) }
    }
    var gameThread: Thread?, loop: CFRunLoop?, photo: String? = nil
    let ended = DispatchSemaphore(value: 0)
    private let onePicture = OnePicture()
    func metalDisplayLink(_ l: CAMetalDisplayLink, needsUpdate u: CAMetalDisplayLink.Update) {
        guard let raw = onePicture.begin(u.targetPresentationTimestamp) else { return }
        defer { onePicture.end() }
        if view.quiet {
            frames.append(raw)
            gpu.append(Float(game.renderer.gpuMS))
        }
        let R = game.renderer, d = u.drawable
        let (covered, held) = padLock.withLock { (opening != nil, skipped) }
        drawn += 1
        if drawn == 12 {
            DispatchQueue.main.async {
                self.cover?.removeFromSuperview()
                self.cover = nil
            }
        }
        if covered {
            shown += 1
            if shown == 50 { DispatchQueue.main.async { self.opening?.ready = true } }
        } else if !game.card.on {
            gamepad(held)
        }
        game.hud.size = CGSize(
            width: CGFloat(d.texture.width) / view.metal.contentsScale, height: CGFloat(d.texture.height) / view.metal.contentsScale)
        game.tick(min(max(raw, 0.0001), 0.1))
        let quality = game.settings.quality
        game.hud.countPictures(raw, show: game.settings.fps)
        R.shadows(quality.shadow)
        R.resize(d.texture.width, d.texture.height, quality.scale(sharp.scale), calm: true)
        R.render(game.scene, time: game.time, dt: raw, hud: game.hud, target: d.texture, drawable: d)
        if let p = photo {
            photo = nil
            R.save(game.scene, time: game.time, hud: game.hud, to: p, frames: 1)
        }
        // sharpness follows what the graphics chip can manage in a sixtieth of a second
        _ = sharp.next(raw, Float(R.gpuMS))
        if game.settings.automatic, game.mode == .play, let q = level.next(raw, sharp, quality) {
            if q.shadow < quality.shadow { game.hud.toast(L("Image simplifiée pour rester fluide", "Simpler picture to stay smooth")) }
            game.settings.quality = q
            game.settings.chosen = false
            game.settings.save()
            sharp.miss = 0
            sharp.since = 0
        }
    }
    var gpu: [Float] = []
    var frames: [Float] = []
    func selfie(_ dir: String) {
        let g = game!
        g.testing = true
        view.quiet = true
        let still = CommandLine.arguments.contains("--nosnap")
        func snap(_ n: String) {
            if still { return }
            photo = dir + "/" + n + ".jpg"
        }
        var bot: Driver? = nil, p0 = V2(0, 0)
        func key(_ t: NSEvent.EventType, _ c: String, _ k: UInt16) -> NSEvent {
            NSEvent.keyEvent(
                with: t, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: c,
                charactersIgnoringModifiers: c, isARepeat: false, keyCode: k)!
        }
        func lift(_ c: String, _ k: UInt16) { view.keyUp(with: key(.keyUp, c, k)) }
        func press(_ c: String, _ k: UInt16, up: Bool = true) {
            view.keyDown(with: key(.keyDown, c, k))
            if up { lift(c, k) }
        }
        let steps: [(Double, () -> Void)] = [
            (
                3,
                {
                    snap("r0_title")
                    press("\r", 36)
                }
            ), (3.15, { snap("r0_first") }),
            (
                4,
                {
                    p0 = g.player.pos
                    press("w", 13, up: false)
                }
            ),
            (
                5.4,
                {
                    lift("w", 13)
                    print("key W walked \(dist(p0, g.player.pos)) m")
                }
            ),
            (
                6,
                {
                    snap("r1_start")
                    g.later { g.missions.lines = [] }
                    press("m", 46)
                    g.later {
                        let w = V2(-995, -118)
                        g.missions.waypoint = w
                        g.missions.target = nil
                        g.missions.route = g.city.roads.route(g.player.pos, w)
                    }
                }
            ),
            (
                7.2,
                {
                    snap("r2_map")
                    let b = self.view.bounds
                    self.view.mouseDown(
                        with: NSEvent.mouseEvent(
                            with: .leftMouseDown, location: NSPoint(x: b.midX, y: b.midY), modifierFlags: [], timestamp: 0,
                            windowNumber: self.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                }
            ),
            (
                7.6,
                {
                    print("map mode \(g.mode), click set waypoint \(g.missions.waypoint ?? .zero)")
                    press("m", 46)
                }
            ), (8, { press("\u{1b}", 53) }),
            (
                9.5,
                {
                    print("esc -> \(g.mode)")
                    snap("r3_pause")
                    press("l", 37)
                    print("L -> french \(french)")
                    press("l", 37)
                    press("\u{1b}", 53)
                }
            ), (9.8, { print("esc -> \(g.mode)") }),
            (
                10,
                {
                    g.later {
                        let s = g.roadSpot(V2(-800, -505)), v = g.spawnCar(.sport, 4, s.0, s.1)
                        v.mission = true
                        g.player.pos = s.0 - perp(v.fwd) * (v.hw + 0.8)
                        g.yaw = s.1
                    }
                }
            ), (10.3, { press("e", 14) }),
            (
                11,
                {
                    print("key E in car \(g.player.vehicle != nil)")
                    g.later {
                        self.frames = []
                        self.gpu = []
                        if let v = g.player.vehicle, let e = g.city.roads.nearestEdge(v.pos) {
                            bot = Driver(.cruise, seed: 4)
                            bot!.start(g.city, e.0, to: g.city.roads.edges[e.0].b, lane: 1)
                            g.autopilot = bot
                        }
                    }
                }
            ),
            (20, { snap("r4_drive") }),
            (
                30,
                {
                    g.later {
                        g.heat = 60
                        g.autopilot?.mode = .flee
                        g.autopilot?.limit = 20
                    }
                }
            ), (42, { snap("r5_chase") }),
            (
                44,
                {
                    let f = self.frames.sorted()
                    let n = f.count
                    print(
                        String(
                            format:
                                "real window %.0fx%.0f px: %d frames, median %.1f ms, p95 %.1f, p99 %.1f, worst %.1f, gpu median %.1f p95 %.1f ms, sharpness step %d",
                            self.view.metal.drawableSize.width, self.view.metal.drawableSize.height, n, f[n / 2] * 1000,
                            f[n * 95 / 100] * 1000, f[n * 99 / 100] * 1000, f[n - 1] * 1000, self.gpu.sorted()[n / 2],
                            self.gpu.sorted()[n * 95 / 100], self.sharp.step))
                    fflush(stdout)
                    NSApp.terminate(nil)
                }
            )
        ]
        for (t, f) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
        if let q = ProcessInfo.processInfo.environment["QUIT"].flatMap({ Double($0) }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + q) { NSApp.terminate(nil) }
        }  // tries quitting in the middle of play
    }
    /// Presses can come and go before the game thread even starts. Keep a skip out of play until its button comes up.
    private func listen(_ c: GCController) {
        c.handlerQueue = .main
        var buttons = Set(c.physicalInputProfile.buttons.values)
        if let d = c.extendedGamepad?.dpad ?? c.microGamepad?.dpad { buttons.formUnion([d.up, d.down, d.left, d.right]) }
        for button in buttons {
            button.pressedChangedHandler = { [weak self] button, _, down in
                guard let self else { return }
                if !down {
                    padLock.withLock { _ = self.skipped.remove(button) }
                } else if opening != nil || game?.card.on == true {
                    padLock.withLock { _ = self.skipped.insert(button) }
                    if let opening { opening.finish() } else { game.input.hit("card") }
                }
            }
        }
    }
    private func gamepad(_ held: Set<GCControllerButtonInput>) {
        guard let c = GCController.current?.extendedGamepad ?? GCController.controllers().first?.extendedGamepad else {
            game.input.controller = false
            return
        }
        game.input.controller = true
        func dz(_ v: Float) -> Float { abs(v) < 0.14 ? 0 : v }
        func pressed(_ button: GCControllerButtonInput?) -> Bool {
            guard let button else { return false }
            return button.isPressed && !held.contains(button)
        }
        let i = game.input
        if pad["sprint"] == true && !pressed(c.buttonB) {
            i.shift = false
            pad["sprint"] = false
        }
        i.lx = dz(c.leftThumbstick.xAxis.value)
        i.ly = dz(c.leftThumbstick.yAxis.value)
        i.rx = dz(c.rightThumbstick.xAxis.value)
        i.ry = dz(c.rightThumbstick.yAxis.value)
        i.rt = held.contains(c.rightTrigger) ? 0 : c.rightTrigger.value
        i.lt = held.contains(c.leftTrigger) ? 0 : c.leftTrigger.value
        i.padA = pressed(c.buttonA)
        i.padAim = pressed(c.leftTrigger) && game.player.vehicle == nil
        func edge(_ k: String, _ b: Bool) {
            if b && pad[k] != true { i.hit(k) }
            pad[k] = b
        }
        if game.mode == .menu || game.mode == .paused {
            edge("settings", pressed(c.buttonX))
            edge("return", pressed(c.buttonA))
            edge("esc", pressed(c.buttonB) || pressed(c.buttonMenu))
            edge("up", pressed(c.dpad.up) || i.ly > 0.6)
            edge("down", pressed(c.dpad.down) || i.ly < -0.6)
            edge("left", pressed(c.dpad.left) || i.lx < -0.6)
            edge("right", pressed(c.dpad.right) || i.lx > 0.6)
            edge(game.mode == .paused ? "overwrite" : "radio", pressed(c.buttonY))
            return
        }
        edge("use", pressed(c.buttonY))
        edge("next", pressed(c.rightShoulder))
        edge("radio", pressed(c.dpad.left))
        edge("job", pressed(c.dpad.up))
        edge("map", pressed(c.buttonOptions))
        edge("esc", pressed(c.buttonMenu))
        edge("cam", pressed(c.rightThumbstickButton))
        edge("horn", pressed(c.leftThumbstickButton))
        pad["return"] = pressed(c.buttonA)
        pad["settings"] = pressed(c.buttonX)
        if game.player.vehicle == nil { if pressed(c.buttonX) || pressed(c.rightTrigger) { i.hit("attack") } }
        if pressed(c.buttonB) { i.shift = true } else if pad["sprint"] == true { i.shift = false }
        pad["sprint"] = pressed(c.buttonB)
    }
    func menuBar() {
        let m = NSMenu(), a = NSMenuItem(), w = NSMenuItem()
        m.addItem(a)
        m.addItem(w)
        let am = NSMenu()
        am.addItem(
            withTitle: L("À propos de Paname", "About Paname"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        am.addItem(.separator())
        am.addItem(withTitle: L("Masquer", "Hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        am.addItem(withTitle: L("Quitter Paname", "Quit Paname"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        a.submenu = am
        let wm = NSMenu(title: L("Fenêtre", "Window"))
        wm.addItem(withTitle: L("Plein écran", "Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        wm.addItem(withTitle: L("Réduire", "Minimise"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        w.submenu = wm
        NSApp.mainMenu = m
    }
    func applicationDidResignActive(_ n: Notification) {
        view?.capture(false)
        if game?.mode == .paused { game.input.hit("cancel") }
        if game?.mode == .play && view?.quiet == false { game.input.hit("esc") }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    /// The last picture is finished before the game goes: the upscaler works on threads of its own, and if the system clears its tools away under it, the player reads "quit unexpectedly".
    /// Every wait has an end, and the last line leaves at once, without the clearing up
    func applicationWillTerminate(_ n: Notification) {
        view?.capture(false)
        gameThread?.cancel()
        link?.isPaused = true
        if let l = loop {
            CFRunLoopPerformBlock(l, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(l) }
            CFRunLoopWakeUp(l)
            _ = ended.wait(timeout: .now() + 0.5)
        }
        if let g = game {
            g.renderer.drain()
            if g.mode != .menu && !g.testing && !Settings.isolated && !g.saving.protected {
                g.save()
                while g.saving.failed {
                    let alert = NSAlert()
                    alert.messageText = L("Le jeu n’a pas pu sauvegarder votre partie.", "The game couldn’t save your progress.")
                    alert.addButton(withTitle: L("Réessayer", "Try again"))
                    alert.addButton(withTitle: L("Quitter sans sauvegarder", "Quit without saving"))
                    if alert.runModal() != .alertFirstButtonReturn { break }
                    g.save()
                }
            }
            g.audio.shutdown()
        }
        Startup.session?.end()
        if !Settings.isolated { UserDefaults.standard.synchronize() }
        fflush(stdout)
        _exit(0)
    }
}

@main struct Main {
    static func main() {
        #if FRONT_CHECK
            if CommandLine.arguments.dropFirst().first == "--check-bins" {
                SelfTest.binSurvey()
                SelfTest.finish()
            }
            if CommandLine.arguments.dropFirst().first == "--fronts" {
                FrontCheck.run(Array(CommandLine.arguments.dropFirst(2)))
                return
            }
        #endif
        Heap.lean()
        let args = CommandLine.arguments
        // A test answers no clicks. In the Dock it would look like a game that hangs, and somebody would force it to quit.
        if args.contains(where: { ["--test", "--sound", "--icon"].contains($0) }) { NSApplication.shared.setActivationPolicy(.prohibited) }
        // at once: see applicationWillTerminate
        if let i = args.firstIndex(of: "--test") {
            SelfTest.run(Array(args[(i + 1)...]))
            SelfTest.finish()
        }
        if let i = args.firstIndex(of: "--sound") {
            guard i + 1 < args.count else { exit(2) }
            SoundTest.run(args[i + 1], Array(args[(i + 2)...]))
            return
        }
        if let i = args.firstIndex(of: "--icon") {
            Icon.write(args[i + 1])
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(args.contains("--selfie") ? .accessory : .regular)
        let d = AppDelegate()
        app.delegate = d
        withExtendedLifetime(d) { app.run() }
    }
}

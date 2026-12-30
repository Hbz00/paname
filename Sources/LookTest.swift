import AppKit
import Foundation
import Metal
import QuartzCore
import simd

/// inside the self test `L` is something else
private func both(_ fr: String, _ en: String) -> String { french ? fr : en }

/// `town look[:part,part]`: pictures of everything the game writes on the screen, in the street, by day and by night, in both languages.
/// Parts: play, menus, map, cards, names, cost, opening.
extension SelfTest {
    static func looks(_ t: Town, _ parts: [String]) {
        let all = parts.isEmpty
        begin()
        noHud = false
        let was = french
        defer {
            french = was
            g.hud.areaName("")
        }
        let S = g.story!, M = g.missions!
        /// a picture at the size and shape of a real window
        func look(_ name: String, _ frames: Int = 30, then dt: Float = 0.0001, ready: (() -> Void)? = nil) {
            autoreleasepool {
                let w = big, h = tall
                g.hud.size = CGSize(width: 1512, height: 1512 * CGFloat(h) / CGFloat(w))
                g.sky.weather(wet: g.wet, rain: g.rain)
                g.atmosphere(0)
                g.models.settle(g.vehicles, g.scene.cam.pos)
                ready?()
                r.resize(w, h, sharp)
                for _ in 0..<2 { g.hud.update(dt) }
                r.save(g.scene, time: g.time, hud: g.hud, to: out + "/" + name + ".jpg", frames: frames)
                log(name)
            }
        }
        func street(_ p: V2, _ h: Float, _ hour: Float, _ rain: Float = 0) {
            place(p, h, hour, rain)
            g.sky.stale = true
            sim(1.5)
        }
        let night = (V2(1020, 847), Float(1), Float(22.4)), noon = (V2(1300, 520), Float(0.8), Float(13))

        if all || parts.contains("play") {
            for (i, q) in [night, noon].enumerated() {
                french = i == 1
                street(q.0, q.1, q.2, i == 0 ? 0.6 : 0)
                g.player.money = i == 0 ? 1240 : 48_350
                if drop(i == 0 ? .scooter : .sport, q.0) { sim(1) }
                g.heat = i == 0 ? 45 : 0
                M.say([
                    (
                        1,
                        both(
                            "Trois commandes. Prends le scooter, et ne laisse rien refroidir.",
                            "Three orders. Take the scooter, and don’t let anything go cold.")
                    )
                ])
                g.hud.areaName(both("Saint-Germain-des-Prés", "Saint-Germain-des-Prés"))
                M.waypoint = q.0 + V2(-240, 160)
                sim(0.6)
                g.hud.toast(both("Ardoise −300 € · reste 48 200 €", "Debt −€300 · €48,200 left"))
                g.player.hp = i == 0 ? 58 : 100
                look("play-\(i == 0 ? "night" : "day")")
                look("play-\(i == 0 ? "night" : "day")-later", 4, then: 1.5)
                M.lines = []
                g.exitCar(force: true)
                g.heat = 0
                g.setWeapon(.pistol)
                g.player.ammo = 24
                g.player.hp = 16
                sim(0.4)
                g.hud.banner(
                    both("MISSION ÉCHOUÉE", "MISSION FAILED"), both("La Fronde est à l’eau.", "The Fronde went into the river."), 3.6,
                    style: .failed)
                g.hud.flash()
                look("hurt-\(i)")
                g.setWeapon(.fists)
                g.player.hp = 100
                g.hud.banner(both("LIVRÉ !", "DELIVERED!"), both("Gâteau fragile  ·  +31 €", "Fragile cake  ·  +€31"), 4)
                look("passed-\(i)")
                M.waypoint = nil
            }
        }
        if all || parts.contains("menus") {
            for fr in [true, false] {
                french = fr
                let n = fr ? "fr" : "en"
                place(fr ? V2(1300, 520) : V2(1500, 300), 0, 18.2, 0)
                g.mode = .menu
                g.time = fr ? 4 : 30
                for _ in 0..<3 { g.menu(Float(1) / 60) }
                t.arrive(g.player.pos, whole: true)
                look("title-\(n)", 40)
                r.paper.words = nil
                g.mode = .paused
                place(noon.0, noon.1, 15, 0)
                sim(0.5)
                g.mode = .paused
                look("pause-\(n)")
                for (p, s) in [(Menu.Page.controls, "controls"), (.finds, "finds"), (.credits, "credits")] {
                    g.menu.page = p
                    look("\(s)-\(n)", 4)
                }
                g.menu.page = .list
                g.page.open = true
                look("settings-\(n)", 4)
                g.page.open = false
                g.mode = .play
            }
        }
        if all || parts.contains("map") {
            for fr in [true, false] {
                french = fr
                street(noon.0, noon.1, 15)
                M.waypoint = noon.0 + V2(-420, 260)
                sim(0.6)
                g.mode = .map
                for _ in 0..<40 {
                    g.hud.update(Float(1) / 60)
                    usleep(30000)
                }
                look("map-\(fr ? "fr" : "en")", 4)
                g.mode = .play
                M.waypoint = nil
            }
        }
        if all || parts.contains("cards") {
            for (c, hour, fr, key) in [
                (Chapter.service, Float(15), true, "esc"), (.parked, 16, false, "tab"), (.payer, 20.7, true, "map"),
                (.bill, 23, false, "use")
            ] {
                french = fr
                S.reset(nil)
                S.state.done = Array(Chapter.allCases.prefix { $0 != c })
                let d = S.giver(c).1, at = S.post(d)
                if g.player.vehicle != nil { g.exitCar(force: true) }
                place(at + d.out * 1.2, headingOf(d.out * -1), hour, 0)
                g.sky.stale = true
                g.rest()
                t.arrive(at, whole: true)
                sim(0.7)
                look("\(c)-before", 4)
                Card.wanted = true
                g.input.hit("use")
                sim(0.05)
                Card.wanted = nil
                check(g.card.on, "\(c): the card is up")
                if !g.card.on { continue }
                _ = g.card.step(g, 0.1, ["use"])
                check(g.card.on, "\(c): the press that began it does not end it")
                g.scene.cut = true
                look("card-\(c)", 24) { _ = g.card.step(g, 0.1, []) }
                let p = M.step, hour = g.sky.hour
                for _ in 0..<20 { g.tick(Float(1) / 60) }
                check(g.card.on && M.step == p && g.sky.hour == hour, "\(c): nothing moves behind the card")
                g.input.hit(key)
                g.tick(Float(1) / 60)
                check(!g.card.on && g.mode == .play && M.step == p && g.sky.hour == hour, "\(c): \(key) only dismisses the card")
                for _ in 0..<2 { g.tick(Float(1) / 60) }
                check(!g.card.on && S.now == c && !g.player.fig.node.isHidden, "\(c): a key goes on, and the chapter runs")
                M.fail("look")
                g.hud.banner("", "", 0)
                sim(0.2)
            }
            // nobody near: the page alone
            french = true
            g.renderer.paper.plate = Plate(
                lines: ["HEURE DE", "FERMETURE"], small: nil, chapter: "Chapitre 6", note: "Le fourgon du soir.")
            r.save(g.scene, time: g.time, hud: nil, to: out + "/card-alone.jpg", frames: 6)
            g.renderer.paper.plate = nil
        }
        if all || parts.contains("names") { longest(t) { look($0) } }
        readable()
        if all || parts.contains("opening") { opening() }
        if all || parts.contains("cost") { price(t, night) }
    }

    /// the longest names of the town in every place where names stand, and signs the alphabet does not have
    private static func longest(_ t: Town, _ look: (String) -> Void) {
        let roads = Set(g.city.roads.edges.map(\.name)), doors = g.errands?.district
        var quarters = Set<String>()
        for e in g.city.roads.edges { quarters.insert(Game.district(g.city.roads.nodes[e.a].p)) }
        let shops = Set(((doors?.counters ?? []).map(\.0) + (doors?.doors ?? [])).map(\.address))
        func long(_ s: Set<String>) -> [String] { Array(s.sorted { ($0.count, $0) > ($1.count, $1) }.prefix(3)) }
        log("longest streets \(long(roads)), quarters \(long(quarters)), doors \(long(shops))")
        var missing = Set<Character>()
        for s in roads.union(quarters).union(shops) { missing.formUnion(Cut.uncut(Paper.proper(s, french: true))) }
        check(
            missing.isEmpty,
            "every sign in the names of the town has been cut (missing: \(missing.map(String.init).sorted().joined(separator: " ")))")
        for fr in [true, false] {
            french = fr
            place(V2(1020, 847), 1, 13, 0)
            sim(0.5)
            let shop = long(shops).first ?? "", road = long(roads).first ?? ""
            g.hud.areaName(long(quarters).first ?? "")
            g.hud.sample = (
                road, both("Livrez le gâteau · \(shop)", "Deliver the cake · \(shop)") + " · 1 240 m · 2:31",
                both("E  Remettre le colis · \(shop)", "E  Hand over the parcel · \(shop)")
            )
            g.hud.toast(both("Nouvelle adresse · \(shop)", "New address · \(shop)"))
            look("names-\(fr ? "fr" : "en")")
            g.hud.sample = nil
        }
    }

    /// small words can be read on every paper, whatever ink has been chosen
    private static func readable() {
        func pair(_ name: String, _ text: CGColor, _ ground: CGColor) {
            let k = Paper.contrast(text, ground)
            check(k >= 4.5, String(format: "%@: %.2f to 1", name, k))
        }
        for (name, colour) in zip(["Zélie", "Gustave", "Vesper", "the Baron", "narrator"], Paper.people) {
            pair(name, colour, Paper.ink)
        }
        pair("menu", Paper.ink, Paper.white)
        pair("quiet text", Paper.quiet, Paper.white)
        pair("selection", Paper.ink, Paper.rose)
        pair("chapter title and note", Paper.ink, Paper.rose)
        pair("strip", Paper.white, Paper.ink)
        pair("loading on ink", Paper.faint, Paper.ink)
        pair("amount", Paper.rose, Paper.ink)
        pair("warning", Paper.fold, Paper.ink)
        pair("failed", Paper.white, Paper.danger)
        pair("garden", Paper.ink, Paper.garden)
        pair("river", Paper.ink, Paper.water)
        for tint in Paper.land { pair("map", Paper.ink, tint) }
        pair("police", Paper.police, Paper.white)
    }

    /// the studio opening, second by second, as the window draws it
    private static func opening() {
        let film = Whoever(CGSize(width: 1920, height: 1080)), a = CACurrentMediaTime()
        let times = [
            0.0, 0.15, 0.32, 0.48, 0.75, 1.2, 1.6, Whoever.home, 2.1, 2.48, 2.8, 3.1, 3.4, 3.83, 4.4, Whoever.dive,
            4.65, 4.9, 5.1, 5.4, Whoever.street
        ]
        for t in times {
            // A JPEG would turn the transparent window onto the street black.
            let through = t > Whoever.dive
            let m = tex(1920, 1080, alpha: through) { c in film.draw(c, t) }
            let file = out + String(format: "/opening-%.2f", t) + (through ? ".png" : ".jpg")
            try? NSBitmapImageRep(cgImage: m).representation(using: through ? .png : .jpeg, properties: [.compressionFactor: 0.9])?.write(
                to: URL(fileURLWithPath: file))
        }
        log(String(format: "opening: %.1f ms for a picture", (CACurrentMediaTime() - a) * 1000 / Double(times.count)))
        check(film.draw(blank(), Whoever.end - 0.01) && !film.draw(blank(), Whoever.end), "the opening ends in the street")
        check(Whoever.end == 6.4 && Whoever.home == 1.879 && Whoever.dive == 4.47 && Whoever.street == 5.54, "the opening keeps its beats")
        check(Set(Whoever.cues.map(\.name)).count == Whoever.cues.count, "each sound cue has its own name")
        check(zip(Whoever.cues, Whoever.cues.dropFirst()).allSatisfy { $0.at < $1.at }, "its moments come in order")
        func visible(_ t: Double, _ w: Int = 64, _ h: Int = 36) -> Int {
            let c = blank(w, h)
            c.clear(CGRect(x: 0, y: 0, width: w, height: h))
            Whoever(CGSize(width: w, height: h)).draw(c, t)
            let pixels = c.data!.assumingMemoryBound(to: UInt8.self)
            return (0..<h).reduce(0) { total, row in
                total + (0..<w).filter { pixels[row * c.bytesPerRow + $0 * 4 + 3] == 0 }.count
            }
        }
        let middle = visible(5.0)
        check(visible(Whoever.dive) == 0 && middle > 0 && middle < 64 * 36 && visible(Whoever.street) == 64 * 36, "through the eye")
        for (w, h) in [(64, 36), (64, 40), (84, 36), (128, 36), (36, 64)] {
            let seen = visible(Whoever.street - 0.01, w, h)
            check(seen == w * h, "the eye is larger than a window of \(w) to \(h) (\(seen) of \(w * h))")
        }
    }
    private static func blank(_ w: Int = 64, _ h: Int = 36) -> CGContext {
        CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// what the display costs in the busiest moment: its own time on the processor, and the pictures of words made anew
    private static func price(_ t: Town, _ q: (V2, Float, Float)) {
        place(q.0, q.1, q.2, 0)
        if drop(.scooter, q.0) { sim(1) }
        g.heat = 45
        g.missions.waypoint = q.0 + V2(-240, 160)
        g.missions.say([(1, "Three orders. Take the scooter, and don’t let anything go cold.")])
        sim(1)
        var ms: [Double] = [], began = Shelf.drawn
        for i in 0..<360 {
            if i == 60 { began = Shelf.drawn }
            sim(Float(1) / 60)
            let a = CACurrentMediaTime()
            g.hud.update(Float(1) / 60)
            ms.append((CACurrentMediaTime() - a) * 1000)
        }
        let s = ms.dropFirst(60).sorted()
        log(
            String(
                format: "display: middle %.3f ms, 95 %% %.3f, longest %.2f; words drawn in 5 s: %d", s[150], s[285], s.last!,
                Shelf.drawn - began))
        check(s[150] < 0.4, "the display takes less than 0.4 ms")
    }
}

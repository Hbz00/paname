import Foundation

extension SelfTest {
    /// No window, device, game or player preferences. Use the same actions as GameView.
    static func settingsTest() {
        let folder = URL(fileURLWithPath: out).appendingPathComponent(UUID().uuidString)
        let old = Game.saveOverride, language = french
        Game.saveOverride = folder.appendingPathComponent("save.json")
        defer {
            Game.saveOverride = old
            french = language
            try? FileManager.default.removeItem(at: folder)
        }

        let original = Settings()
        check(Settings.read() == original && Settings.isolated, "test settings start clean")
        onePictureTest()
        check(
            original.quality == .full && !original.fullScreen && !original.fps && original.quality.shadow == 2048
                && Sharpness.scales.allSatisfy { original.quality.scale($0).bitPattern == $0.bitPattern },
            "original picture at every adaptive step")
        check(original.language == .system && original.language.isFrench == language, "language follows the Mac")
        check(original.shake && !original.inverted && original.controller == 10 && original.mouse == 10, "original controls")
        for aiming in [true, false] {
            let x: Float = -2.235, y: Float = 1.14, rx: Float = 0.78, ry: Float = -0.91, dt: Float = 1 / 60
            let k: Float = aiming ? 0.0016 : 0.0026
            let a = original.look(x, y, rx, ry, dt, aiming: aiming)
            check(
                a.0.bitPattern == (x * k + rx * dt * 2.9).bitPattern && a.1.bitPattern == (y * k - ry * dt * 1.9).bitPattern,
                "unchanged look arithmetic, aiming \(aiming)")
        }
        check(original.vibration(0.25) == 0.03125, "original shake amplitude")
        let full = Volume(original)
        check([full.total, full.vehicles, full.voices, full.music, full.surroundings].allSatisfy { $0 == 1 }, "unity gain throughout")

        var page = SettingsPage(), s = original
        func press(_ code: UInt16) { page.handle([SettingsPage.key(code) ?? ""], &s) }
        press(1)
        check(page.open && page.row == .quality, "S opens settings")
        let rows = SettingsPage.Row.allCases
        for row in rows {
            check(page.row == row, "keyboard reaches \(row)")
            if row == .reset || row == .back { break }
            switch row {
            case .total, .surroundings, .vehicles, .voices, .music, .interface: press(123)
            case .quality:
                check(s.automatic && row.text(s).1.hasPrefix("Auto"), "the game chooses the quality at first")
                press(124)
                check(!s.automatic && s.quality == .full, "Full by hand")
                press(124)
                check(!s.automatic, "Balanced by hand stays")
            default: press(124)
            }
            press(125)
        }
        check(s.quality == .balanced && s.quality.shadow == 1536 && s.quality.scale(1) == 0.82, "Balanced changes resolution and shadows")
        check(Settings.Quality.fast.shadow == 1024 && Settings.Quality.fast.scale(1) == 0.68, "Fast changes resolution and shadows")
        check(s.fullScreen && s.fps, "full screen and frame counter")
        check(s.language == .fr && s.language.isFrench && !Settings.Language.en.isFrench, "explicit languages")
        check(s.mouse == 11 && s.controller == 11 && s.inverted && !s.shake && s.vibration(1) == 0, "look speeds, inversion and shake")
        let mouse = s.look(1, 1, 0, 0, 1, aiming: false), pad = s.look(0, 0, 1, 1, 1, aiming: false)
        check(mouse.0 > 0.0026 && mouse.1 == -mouse.0 && pad.0 > 2.9 && pad.1 > 1.9, "both look devices speed up and invert")
        check(
            [s.total, s.music, s.surroundings, s.voices, s.vehicles, s.interface].allSatisfy { $0 == 9 }, "each volume has a row")
        s.save()
        check(Settings.read() == s, "changed settings round trip in isolation")
        s.vehicles = 0
        s.surroundings = 2
        s.voices = 4
        s.music = 6
        s.interface = 3
        let v = Volume(s)
        check(v.interface == 0.3 && v.gain(.signal) == 0.3, "signals have a volume of their own")
        check(
            v.total == 0.9 && v.music == 0.6 && v.gain(.car) == 0 && v.gain(.horn) == 0 && v.gain(.siren) == 0,
            "master, radio and vehicles")
        check(
            v.gain(.leaves) == 0.2 && v.gain(.cup) == 0.2 && v.gain(.step) == 0.4 && v.gain(.woman) == 0.4
                && v.gain(Emitter.Kind.murmur) == 0.4, "surroundings and voices use separate gains")
        press(36)
        check(s == original, "restore every original value")
        press(125)
        check(page.row == .back, "keyboard reaches Back")
        press(36)
        check(!page.open, "Return goes back")
        press(1)
        press(126)
        check(page.row == .back, "up wraps")
        press(53)
        check(!page.open, "Escape goes back")
        let size = CGSize(width: 950, height: 740)
        for row in rows {
            func click(_ x: CGFloat) -> String? { page.click(CGPoint(x: size.width / 2 + x, y: size.height / 2 + row.y), size) }
            if row == .reset || row == .back {
                check(click(-190) == "return" && page.row == row, "click \(row)")
                continue
            }
            check(click(-190) == nil && page.row == row, "the label selects \(row) without changing it")
            check(click(-190) == nil && click(305) == nil, "only the arrows adjust \(row)")
            check(click(205) == "left" && click(405) == "right", "both arrows adjust \(row)")
        }
        for size in [size, CGSize(width: 900, height: 560)] {
            let k = SettingsPage.scale(size), reset = SettingsPage.Row.reset, back = SettingsPage.Row.back
            func click(_ y: CGFloat) -> String? {
                page.click(CGPoint(x: size.width / 2 - 190 * k, y: size.height / 2 + y * k), size)
            }
            page.row = .quality
            check(
                click((reset.y + back.y) / 2) == nil && page.row == .quality,
                "a click between \(reset) and \(back) does nothing at \(Int(size.width)) x \(Int(size.height))")
            for row in [reset, back] {
                check(click(row.y) == "return" && page.row == row, "click \(row) at \(Int(size.width)) x \(Int(size.height))")
            }
        }

        do {
            let hits: Set<String> = [SettingsPage.key(3) ?? ""]
            check(SettingsPage.pauseAction(hits, paused: true, settings: false), "F frees the player")
            check(
                !SettingsPage.pauseAction(hits, paused: false, settings: false)
                    && !SettingsPage.pauseAction(hits, paused: true, settings: true), "pause only, outside settings")
        }
        var bad = Settings.read()
        bad.mouse = -1
        check(Settings.decode(try? JSONEncoder().encode(bad)) == original, "invalid speed")
        bad = Settings.read()
        bad.total = 11
        check(Settings.decode(try? JSONEncoder().encode(bad)) == original, "invalid gain")
        let data = (try? JSONEncoder().encode(Settings.read())) ?? Data()
        for (q, auto) in [(Settings.Quality.full, true), (.balanced, false), (.fast, false)] {
            var old = Settings()
            old.quality = q
            let text = String(decoding: (try? JSONEncoder().encode(old)) ?? Data(), as: UTF8.self)
            let read = Settings.decode(Data(text.utf8))
            check(!text.contains("chosen") && read.quality == q && read.automatic == auto, "record from before the automatic choice, \(q)")
        }
        let unknown = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "balanced", with: "missing")
        check(
            Settings.decode(Data(unknown.utf8)) == original && Settings.decode(data.prefix(5)) == original
                && Settings.decode(nil) == original, "unknown quality, truncated and missing records")
        original.save()

        check(StartCheck(macOS: 13).problem == .system && StartCheck(metal: false).problem == .metal, "OS and Metal requirements")
        check(
            StartCheck(apple7: false).problem == .family && StartCheck(tier2: false).problem == .family, "GPU family and argument buffers")
        check(StartCheck(tracing: false).problem == .rays && StartCheck(apple9: false).slow, "ray queries required, hardware optional")
        check(
            StartCheck(memory: (8 << 30) - 1).problem == .memory && StartCheck(memory: 8 << 30).slow && !StartCheck().slow,
            "memory cutoff, and which Macs begin lower")
        for file in StartCheck.files { check(StartCheck(missing: file).problem == .file(file), "missing \(file)") }

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try saveFiles(Game.saveURL)
            var sizes = [String: Int]()
            for file in StartCheck.files {
                let header = file.hasSuffix(".pack") ? "PANSCAN1" : (file == "town.plan" ? "PLAN" : "MTLB")
                let data =
                    file == "shops.txt" || file == "tag.png"
                    ? try Data(
                        contentsOf: Bundle.main.url(forResource: file, withExtension: nil)
                            ?? URL(fileURLWithPath: "content/" + file)) : Data(header.utf8) + Data(count: 32)
                try data.write(to: folder.appendingPathComponent(file))
                sizes[file] = data.count
            }
            check(StartCheck.missingFile(in: folder, sizes: sizes) == nil, "complete resource inventory")
            for file in StartCheck.files.reversed() {
                try Data(count: 18).write(to: folder.appendingPathComponent(file))
                check(StartCheck.missingFile(in: folder, sizes: sizes) == file, "truncated \(file)")
            }
        } catch { check(false, "save or resource fixtures failed: \(error)") }

        func messages(_ fr: Bool) -> [String] {
            french = fr
            let problems: [StartCheck.Problem] = [
                .system, .metal, .family, .rays, .memory, .file("town.plan"), .programs, .resources, .timeout, .loading
            ]
            var list = problems.flatMap { [$0.message.0, $0.message.1] }
            list += [Startup.preparing, Startup.unexpected, Startup.showReport]
            list += rows.map { $0.text(original).0 }
            return list
        }
        let fr = messages(true), en = messages(false)
        check(zip(fr, en).allSatisfy { !$0.isEmpty && !$1.isEmpty && $0 != $1 }, "French and English messages and controls")

        func session() -> SessionLog { SessionLog(beside: Game.saveURL, chip: "Apple test") }
        let first = session()
        check(first.begin() == nil, "no report on first start")
        first.end()
        first.step("late worker")
        let second = session()
        check(second.begin() == nil, "quitting during loading removes the marker for good")
        second.step("people")
        for i in 0..<205 { second.record("event \(i)") }
        second.record("/example/account/name")
        let next = session()
        guard let url = next.begin(), let report = try? String(contentsOf: url, encoding: .utf8) else {
            return check(false, "previous marker becomes a readable report")
        }
        let events = report.split(separator: "\n").filter { $0.hasPrefix("event ") }
        check(events.count == 200 && events.first == "event 5" && events.last == "event 204", "last 200 lines")
        check(
            report.contains("Last loading step: people") && report.contains("Apple test") && report.contains("macOS")
                && report.contains("GB") && !report.contains(NSHomeDirectory()) && !report.contains(folder.path)
                && !report.contains("/example/account"), "local report without paths")
        next.end()
        check(FileManager.default.fileExists(atPath: url.path), "clean quit keeps the report")
        var result = Result()
        check(result.code == 1, "no checks is a failure")
        result.record(true)
        check(result.code == 0 && result.summary == "1 passed, 0 failed", "successful test")
        result.record(false)
        check(result.code == 1 && result.summary == "1 passed, 1 failed", "failed check or early stop")
        result.unknown = true
        check(result.code == 2, "unknown scenario")
    }

    // JSONEncoder output from the tagged Save, SavedCar and Dent declarations and the pre-version TownProgress.
    static let examples = [
        // v0.1.8
        """
        {"altitude":36,"ammo":7,"hour":14,"kills":0,"km":1.5,"layout":1,"mission":0,"money":118,"pistol":true,\
        "snails":[],"stolen":2,"world":"Paris 1","x":1090.945,"y":588.279}
        """,
        // v0.1.9
        """
        {"altitude":36,"ammo":7,"car":{"dents":[{"at":[0,0.6,2],"depth":0.06,"inward":[0,0,-1],"radius":0.45,"slide":0,\
        "transfer":[0,0,0]}],"heading":1,"kind":2,"lamps":1,"paint":3,"pos":[1095,589],"seed":0.4,"trim":0},"hour":14,\
        "kills":0,"km":1.5,"layout":1,"mission":0,"money":219,"pistol":true,"snails":[],"stolen":2,"world":"Paris 1",\
        "x":1090.945,"y":588.279}
        """,
        // today
        """
        {"altitude":36,"ammo":7,"hour":14,"kills":0,"km":1.5,"layout":1,"mission":0,"money":320,"pistol":true,\
        "progress":{"completed":7,"found":[1,3],"health":48,"recent":[["15 Rue Saint-Sulpice"]],\
        "welcome":{"looked":false,"mapped":false,"ran":false,"rode":false,"seconds":0,"since":0,"stage":5,\
        "walked":false}},"snails":[],"stolen":2,"world":"Paris 6","x":1090.945,"y":588.279}
        """
    ]

    private static func saveFiles(_ url: URL) throws {
        let fm = FileManager.default, folder = url.deletingLastPathComponent(), previous = TownSaving.previous(url)
        let gate = TownSaving()
        func open() -> Game.Save? { gate.open(url, world: "Paris 6", layout: 1) }
        check(previous.lastPathComponent == "save.previous" && open() == nil && gate.recovery == nil, "first launch")
        for (i, json) in examples.enumerated() {
            try Data(json.utf8).write(to: url)
            guard let s = open() else { return check(false, "example \(i) rejected") }
            check(s.version == 0 && s.money == [118, 219, 320][i] && s.ammo == 7 && s.pistol, "legacy fields \(i)")
            check(s.x == 1090.945 && s.y == 588.279 && s.layout == 1 && s.world == (i == 2 ? "Paris 6" : "Paris 1"), "map \(i)")
            if i == 1 { check(s.car?.dents.first?.depth == 0.06, "v0.1.9 car damage") }
            if i == 2 {
                check(
                    s.progress?.found == [1, 3] && s.progress?.completed == 7 && s.progress?.health == 48
                        && s.progress?.recent == [["15 Rue Saint-Sulpice"]] && s.progress?.welcome.finished == true, "town progress")
            }
        }
        // a chapter from somebody's own version, then the same game without it, then with it again
        let own = """
            {"money":90,"world":"Paris 6","x":1,"y":2,"progress":{"story":{"done":["service","nobody","payer"],"ending":"money"}}}
            """
        try Data(own.utf8).write(to: url)
        let told = open()?.progress?.story
        check(told?.done == [.service, .payer] && told?.ending == .money && told?.others == ["nobody"], "story with an unknown chapter")
        let again = try JSONDecoder().decode(StoryState.self, from: JSONEncoder().encode(told ?? StoryState()))
        check(again.done == [.service, .payer] && again.others == ["nobody"], "unknown chapter stays in the saved game")
        let plain = try JSONDecoder().decode(StoryState.self, from: Data("{\"done\":[\"bill\"],\"others\":[\"race\"]}".utf8))
        check(plain.done == [.bill, .race] && plain.others.isEmpty && plain.ending == nil, "chapter known again")
        let partial = """
            {"money":90,"world":"Paris 6","x":1,"y":2,"extra":true,
             "progress":{"completed":8,"welcome":{"stage":2,"extra":false},"extra":[1,2]}}
            """
        try Data(partial.utf8).write(to: url)
        guard var s = open() else { return check(false, "partial save") }
        check(s.progress?.completed == 8 && s.progress?.welcome.stage == 2 && s.ammo == 0 && s.hour == 14, "field defaults")
        s.version = Game.Save.current
        s.money = 100
        gate.write(s, to: url, automatic: true)
        s.money = 200
        gate.write(s, to: url, automatic: false)
        let backup = try Data(contentsOf: previous)
        check(try JSONDecoder().decode(Game.Save.self, from: backup).money == 100 && open()?.money == 200, "ordered saves")
        let nonsense = partial.replacingOccurrences(of: "\"x\":1", with: "\"x\":1e30")
        let broken = ["", "{", "{}", "null", String(examples[1].prefix(90)), nonsense]
        for json in broken {
            let bytes = Data(json.utf8)
            try bytes.write(to: url)
            check(TownSaving.preview(url, world: "Paris 6", layout: 1)?.money == 100, "preload uses backup")
            check(open()?.money == 100 && gate.recovery == .previous && !fm.fileExists(atPath: url.path), "fallback")
            let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            let kept = try files.filter { $0.lastPathComponent.hasPrefix("save.json.damaged-") }.map { try Data(contentsOf: $0) }
            check(kept.contains(bytes), "original bytes set aside")
            gate.write(s, to: url, automatic: false)
            check(try Data(contentsOf: previous) == backup, "never rotate damage into the backup")
        }
        try fm.removeItem(at: url)
        check(open()?.money == 100 && gate.recovery == .previous, "missing primary")
        try Data().write(to: previous)
        check(open() == nil && gate.recovery == .damaged, "no usable copy")
        gate.write(s, to: url, automatic: false)
        check(try Data(contentsOf: url) == Data(contentsOf: previous), "first save has two verified copies")
        let before = try Data(contentsOf: url)
        var bad = s
        bad.hour = 99
        for _ in 0..<2 { gate.write(bad, to: url, automatic: false) }
        check(gate.failed && gate.takeFailure() && !gate.takeFailure(), "one warning per failure")
        check(try Data(contentsOf: url) == before && Data(contentsOf: previous) == before, "failed verification changes neither file")
        gate.write(s, to: url, automatic: false)
        let blocked = folder.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        let retry = blocked.appendingPathComponent("save.json")
        gate.write(s, to: retry, automatic: false)
        check(gate.failed && gate.takeFailure(), "write error reaches player")
        try fm.removeItem(at: blocked)
        gate.write(s, to: retry, automatic: false)
        check(!gate.failed && fm.fileExists(atPath: retry.path), "retry after folder becomes writable")

        var future = s
        future.version += 1
        let data = try JSONEncoder().encode(future)
        try data.write(to: url)
        check(open()?.version == future.version && gate.protected, "read newer format")
        gate.write(s, to: url, automatic: true)
        gate.write(s, to: url, automatic: false)
        check(try Data(contentsOf: url) == data, "autosave and quit respect newer file")
        check(
            !gate.confirm(["overwrite"], paused: true, now: 1) && !gate.confirm(["overwrite"], paused: true, now: 7),
            "confirmation expires")
        check(!gate.confirm([], paused: false) && gate.protected, "leaving pause cancels")
        check(!gate.confirm(["overwrite"], paused: true) && gate.confirm(["overwrite"], paused: true), "explicit permission")
        gate.write(s, to: url, automatic: false)
        check(try Data(contentsOf: previous) == data && open()?.version == Game.Save.current, "keep newer original")
        gate.write(s, to: url, automatic: false)
        check(!gate.failed, "later launches continue saving")
        try otherSaves(folder.appendingPathComponent("other"), s)
    }

    /// Files that are whole, but not for this moment: from another map, from a later version, or closed to the game for a while.
    private static func otherSaves(_ folder: URL, _ s: Game.Save) throws {
        let fm = FileManager.default, url = folder.appendingPathComponent("save.json"), previous = TownSaving.previous(url)
        let gate = TownSaving()
        func open() -> Game.Save? { gate.open(url, world: "Paris 6", layout: 1) }
        func put(_ save: Game.Save, _ money: Int, _ url: URL, world: String = "Paris 6", version: Int = Game.Save.current) throws {
            var save = save
            save.money = money
            save.world = world
            save.version = version
            try JSONEncoder().encode(save).write(to: url)
        }
        func write(_ money: Int, _ times: Int = 1) {
            var save = s
            save.money = money
            for i in 0..<times {
                save.money = money + i
                gate.write(save, to: url, automatic: false)
            }
        }
        func access(_ url: URL, _ mode: Int) throws { try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
        /// what lies in the folder beside the two current files: the reason in its name and the money in it
        func aside() throws -> [String: Data] {
            var found = [String: Data]()
            for name in try fm.contentsOfDirectory(atPath: folder.path) where name.contains("-") && !name.hasPrefix(".") {
                let reason = name.split(separator: ".").last.map { $0.split(separator: "-").dropLast(5).joined(separator: "-") } ?? ""
                found[reason] = try Data(contentsOf: folder.appendingPathComponent(name))
            }
            return found
        }
        func fresh() throws {
            if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        func money(_ url: URL) throws -> Int { try JSONDecoder().decode(Game.Save.self, from: Data(contentsOf: url)).money }

        // The title screen of another edition moves nothing.
        try fresh()
        try put(s, 500, url)
        try put(s, 400, previous)
        check(gate.open(url, world: "Lyon", layout: 1) == nil && gate.recovery == .elsewhere && !gate.protected, "save of another map")
        check(try aside().isEmpty && open()?.money == 500 && gate.recovery == nil, "looking at it changes nothing")
        try put(s, 300, url, world: "Lyon")
        let lyon = try Data(contentsOf: url)
        check(
            open()?.money == 400 && gate.recovery == .previous && TownSaving.preview(url, world: "Paris 6", layout: 1)?.money == 400,
            "own copy instead")
        write(401)
        check(try aside() == ["other-map": lyon] && money(url) == 401 && money(previous) == 400, "the other map is kept under its own name")

        // An older app overwrote the first file with its smaller map.
        try fresh()
        try put(s, 80, url, world: "Paris 1")
        try put(s, 900, previous)
        let old = try Data(contentsOf: url)
        check(
            TownSaving.preview(url, world: "Paris 6", layout: 1)?.money == 900 && open()?.money == 900 && gate.recovery == .previous,
            "progress on this map first")
        check(try aside().isEmpty && Data(contentsOf: url) == old, "opening it changes nothing")
        write(901)
        check(try aside() == ["other-map": old] && money(url) == 901 && money(previous) == 900, "both maps are kept")
        try fresh()
        try put(s, 80, url, world: "Paris 1")
        try put(s, 70, previous, world: "Paris 1")
        check(open()?.money == 80 && gate.recovery == nil, "the first start after the smaller map")
        write(81)
        check(try aside().isEmpty && money(url) == 81 && money(previous) == 80, "and its usual second copy")

        // A later version may use another map or other fields.
        let later = [
            "{\"version\":2,\"money\":700,\"world\":\"Paris 7\",\"layout\":3,\"x\":1,\"y\":2}",
            "{\"version\":2,\"money\":{\"euros\":700},\"world\":\"Paris 6\"}"
        ]
        for (i, json) in later.enumerated() {
            for second in [false, true] {
                try fresh()
                let bytes = Data(json.utf8)
                try bytes.write(to: url)
                if second { try put(s, 600, previous) }
                check(open()?.money == (second ? 600 : nil) && gate.protected, "later version \(i)")
                write(601, 2)
                check(try Data(contentsOf: url) == bytes && aside().isEmpty, "is left alone")
                check(!gate.confirm(["overwrite"], paused: true) && gate.confirm(["overwrite"], paused: true), "until the player decides")
                write(602, 2)
                check(
                    try !gate.failed && aside() == ["newer": bytes] && money(url) == 603 && money(previous) == 602, "and is kept even then")
            }
        }

        // Closed at the start, open again while the game runs.
        for second in [false, true] {
            try fresh()
            try put(s, 5000, url)
            if second { try put(s, 4900, previous) }
            let bytes = try Data(contentsOf: url)
            try access(url, 0)
            check(open()?.money == (second ? 4900 : nil) && gate.recovery == (second ? .previous : .unreadable), "closed save")
            write(80)
            check(gate.failed, "a closed file is not replaced")
            try access(url, 0o644)
            write(81)
            check(
                try !gate.failed && aside() == ["unread": bytes] && money(previous) == (second ? 4900 : 81),
                "what could not be read is kept")
            write(82)
            check(try aside() == ["unread": bytes] && money(url) == 82 && money(previous) == 81, "then saving goes on as usual")
        }
        try fresh()
        try put(s, 50, url)
        try put(s, 40, previous)
        try access(previous, 0)
        check(open()?.money == 50 && gate.recovery == nil, "closed second copy")
        write(51)
        check(try !gate.failed && money(url) == 51 && money(previous) == 50, "does not stop the first")

        // Failures stay visible in the pause menu, not only in one short notice.
        try access(folder, 0o500)
        write(52)
        check(gate.failed && gate.takeFailure() && gate.warning == TownSaving.failure, "closed folder")
        write(53)
        check(gate.failed && !gate.takeFailure() && gate.warning == TownSaving.failure, "the pause menu keeps saying it")
        try access(folder, 0o755)
        write(54)
        check(try !gate.failed && gate.warning == nil && money(url) == 54 && money(previous) == 51, "until it works again")
    }

    /// The page itself in both languages, at the usual and at the smallest window, and one street at each quality.
    static func settingsLooks() {
        let language = french, scale = sharp
        defer { french = language }
        func picture(_ name: String, _ w: Int, _ h: Int, _ size: CGSize, _ quality: Settings.Quality, hud: Bool) {
            g.hud.size = size
            g.atmosphere(0)
            g.models.settle(g.vehicles, g.scene.cam.pos)
            g.hud.update(Float(0.0001))
            r.shadows(quality.shadow)
            r.resize(w, h, quality.scale(scale))
            // The renderer works out the sky, and the lamps are listed from it: one picture first when the hour has jumped.
            r.save(g.scene, time: g.time, hud: nil, to: out + "/" + name + ".jpg", frames: 1)
            g.atmosphere(0)
            r.save(g.scene, time: g.time, hud: hud ? g.hud : nil, to: out + "/" + name + ".jpg", frames: 40)
        }
        for (name, fr) in [("fr", true), ("en", false)] {
            french = fr
            g.page.open = true
            for (kind, w, h) in [("usual", 1280, 800), ("small", 900, 560)] {
                g.tick(1 / 60)
                picture("settings_\(name)_\(kind)", w * 2, h * 2, CGSize(width: w, height: h), .full, hud: true)
            }
            g.page.open = false
        }
        begin()
        for (place, p, look, hour) in [("sulpice", V2(1073, 588), Float(0.6), Float(11)), ("odeon", V2(1471, 430), 1.2, 22)] {
            put(p, look)
            g.sky.hour = hour
            g.sky.stale = true
            sim(4)
            for q in Settings.Quality.allCases { picture("\(place)_\(q)", 2784, 1604, CGSize(width: 1280, height: 800), q, hud: false) }
        }
    }
}

extension SelfTest {
    /// macOS may ask for a picture on two threads at once, see `OnePicture`
    static func onePictureTest() {
        let gate = OnePicture()
        check(gate.begin(10) == 0.016, "the first picture has no picture before it")
        check(gate.begin(11) == nil, "no second picture while one is worked out")
        gate.end()
        check(gate.begin(10) == nil && gate.begin(9) == nil, "no picture whose moment has been shown")
        check(gate.begin(10.5) == 0.5, "a picture left out changes nothing for the next")
        gate.end()
        // four threads ask as fast as they can, each for later and later pictures
        let count = NSLock(), crowd = OnePicture()
        var inside = 0, most = 0, done = 0, clock = 0.0
        DispatchQueue.concurrentPerform(iterations: 4) { _ in
            for _ in 0..<2000 {
                count.lock()
                clock += 1
                let t = clock
                count.unlock()
                guard crowd.begin(t) != nil else { continue }
                count.lock()
                inside += 1
                most = max(most, inside)
                done += 1
                count.unlock()
                usleep(1)
                count.lock()
                inside -= 1
                count.unlock()
                crowd.end()
            }
        }
        check(most == 1 && done > 0, "never two pictures at once: \(most) at most, \(done) of 8000 worked out")
    }
}

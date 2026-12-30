import AppKit

/// The title or pause screen stays underneath so Back always returns to the right place.
struct SettingsPage {
    enum Row: Int, CaseIterable {
        case quality, fullScreen, fps, opening, total, surroundings, vehicles, voices, music, interface, mouse, inverted, controller, shake,
            language, reset, back

        var group: String? {
            switch self {
            case .quality: return L("Image", "Picture")
            case .total: return L("Son", "Sound")
            case .mouse: return L("Commandes", "Controls")
            case .language: return L("Langue", "Language")
            default: return nil
            }
        }
        var y: CGFloat {
            let gaps = [Row.total, .mouse, .language, .reset].filter { $0.rawValue <= rawValue }.count
            return 213 - CGFloat(rawValue * 30 + gaps * 15)
        }
        func text(_ s: Settings) -> (String, String) {
            func level(_ n: Int) -> String { L("\(n * 10) %", "\(n * 10)%") }
            func toggle(_ on: Bool) -> String { on ? L("Oui", "On") : L("Non", "Off") }
            switch self {
            case .quality:
                let value =
                    s.quality == .full ? L("Maximale", "Full") : s.quality == .balanced ? L("Équilibrée", "Balanced") : L("Rapide", "Fast")
                return (L("Qualité", "Quality"), s.automatic ? L("Auto", "Automatic") + " (\(value.lowercased()))" : value)
            case .fullScreen: return (L("Plein écran", "Full screen"), toggle(s.fullScreen))
            case .fps: return (L("Images par seconde", "Frames per second"), toggle(s.fps))
            case .opening: return (L("Ouverture du studio", "Studio opening"), toggle(s.opens))
            case .total: return (L("Volume général", "Master volume"), level(s.total))
            case .surroundings: return (L("Ambiance", "Background sounds"), level(s.surroundings))
            case .vehicles: return (L("Véhicules", "Vehicles"), level(s.vehicles))
            case .voices: return (L("Voix et bruits de pas", "Voices and footsteps"), level(s.voices))
            case .music: return (L("Musique et radio", "Music and radio"), level(s.music))
            case .interface: return (L("Signaux du jeu", "Game signals"), level(s.interface))
            case .mouse: return (L("Sensibilité de la souris", "Mouse sensitivity"), level(s.mouse))
            case .inverted: return (L("Inverser haut et bas", "Invert vertical look"), toggle(s.inverted))
            case .controller: return (L("Sensibilité de la manette", "Controller sensitivity"), level(s.controller))
            case .shake: return (L("Secousses de la caméra", "Camera shake"), toggle(s.shake))
            case .language:
                let value = s.language == .system ? L("Comme le Mac", "Same as Mac") : s.language == .fr ? "Français" : "English"
                return (L("Langue du jeu", "Game language"), value)
            case .reset: return (L("Réglages d’origine", "Restore defaults"), "")
            case .back: return (L("Retour", "Back"), "")
            }
        }
    }
    var open = false, row = Row.quality
    var previousReport: URL?
    var changed: ((Settings, Settings) -> Void)?

    static func pauseAction(_ hits: Set<String>, paused: Bool, settings: Bool) -> Bool {
        paused && !settings && !hits.isDisjoint(with: ["free"])
    }

    static func key(_ code: UInt16) -> String? {
        switch code {
        case 3: return "free"
        case 9: return "overwrite"
        case 126: return "up"
        case 125: return "down"
        case 123: return "left"
        case 124: return "right"
        case 1: return "settings"
        case 36, 76: return "return"
        case 53: return "esc"
        default: return nil
        }
    }

    mutating func handle(_ hits: Set<String>, _ s: inout Settings) {
        if !open {
            if hits.contains("settings") {
                open = true
                row = .quality
            } else if hits.contains("language") {
                s.language = french ? .en : .fr
            }
            return
        }
        if hits.contains("esc") || hits.contains("settings") {
            open = false
            return
        }
        let rows = Row.allCases
        if hits.contains("down") || hits.contains("up") {
            row = rows[(row.rawValue + (hits.contains("down") ? 1 : rows.count - 1)) % rows.count]
            return
        }
        let enter = hits.contains("return")
        guard enter || hits.contains("left") || hits.contains("right") else { return }
        let delta = hits.contains("left") ? -1 : 1
        func move<T: Equatable>(_ v: inout T, _ list: [T]) {
            if let i = list.firstIndex(of: v) { v = list[(i + delta + list.count) % list.count] }
        }
        func change(_ n: inout Int, _ range: ClosedRange<Int> = 0...10) {
            n = min(range.upperBound, max(range.lowerBound, n + delta))
        }
        switch row {
        case .quality:
            var pick = s.automatic ? nil : Optional(s.quality)
            move(&pick, [nil, .full, .balanced, .fast])
            s.quality = pick ?? Settings.start
            s.chosen = pick != nil
        case .fullScreen: s.fullScreen.toggle()
        case .fps: s.fps.toggle()
        case .opening: s.opening = !s.opens
        case .total: change(&s.total)
        case .surroundings: change(&s.surroundings)
        case .vehicles: change(&s.vehicles)
        case .voices: change(&s.voices)
        case .music: change(&s.music)
        case .interface: change(&s.interface)
        case .mouse: change(&s.mouse, 1...30)
        case .inverted: s.inverted.toggle()
        case .controller: change(&s.controller, 1...30)
        case .shake: s.shake.toggle()
        case .language: move(&s.language, Settings.Language.allCases)
        case .reset:
            if enter {
                s = Settings()
                if Settings.start != s.quality { (s.quality, s.chosen) = (Settings.start, false) }
            }
        case .back: if enter { open = false }
        }
    }

    private static let arrows: [(x: CGFloat, direction: CGFloat)] = [(205, -1), (405, 1)]

    /// The point at the centre of this sheet is the origin used by click().
    func draw(_ c: CGContext, _ settings: Settings) {
        let w: CGFloat = 950, h: CGFloat = 740
        c.setFillColor(Paper.white)
        c.addPath(Paper.polygon([(0, 0), (w, 0), (w + h * Paper.angle, h), (0, h)]))
        c.fillPath()
        c.translateBy(x: w / 2, y: h / 2)
        Cut.word(L("Réglages", "Settings"), 60, .large).draw(c, -415, -324, Paper.rose)
        var x: CGFloat = 24
        let help = L("↑ ↓|Choisir|← →|Modifier|Échap / B|Retour", "↑ ↓|Select|← →|Adjust|Esc / B|Back")
        for (i, part) in help.components(separatedBy: "|").enumerated() {
            if i % 2 == 0 {
                let key = Cut.word(part, 15)
                key.draw(c, x, -298, Paper.ink)
                x += key.width + 8
            } else {
                let label = Paper.line(part, Paper.plain(19), Paper.ink)
                Paper.put(label, c, x, -284)
                x += Paper.width(label) + 23
            }
        }
        for item in Row.allCases {
            let (name, value) = item.text(settings), y = -item.y, on = item == row
            if on {
                c.setFillColor(Paper.rose)
                c.addPath(Paper.polygon([(-225, y - 15), (425 - 30 * Paper.angle, y - 15), (425, y + 15), (-225, y + 15)]))
                c.fillPath()
            }
            if let group = item.group { Cut.word(group, 21).draw(c, -415, y - 11, Paper.ink) }
            Paper.text(Paper.proper(name, french: french), c, -209, y + 7, 22, Paper.ink, bold: on, wide: 390)
            if value.isEmpty { continue }
            if on {
                c.setFillColor(Paper.ink)
                for (at, s) in Self.arrows {
                    c.addPath(Paper.polygon([(at + 6 * s, y), (at - 5 * s, y - 8), (at - 5 * s, y + 8)]))
                    c.fillPath()
                }
            }
            Paper.text(Paper.proper(value, french: french), c, 305, y + 7, 21, Paper.ink, bold: on, wide: 172, centre: true)
        }
    }

    static func scale(_ size: CGSize) -> CGFloat { min(size.width / 950, size.height / 740, 1.7) }
    mutating func click(_ point: CGPoint, _ size: CGSize) -> String? {
        let k = Self.scale(size), x = (point.x - size.width / 2) / k, y = (point.y - size.height / 2) / k
        // A click meant for Back must not reset every setting, so nothing happens along the edge the two rows share.
        if abs(y - (Row.reset.y + Row.back.y) / 2) <= 4 { return nil }
        guard (-225...425).contains(x), let target = Row.allCases.first(where: { abs($0.y - y) <= 15 }) else { return nil }
        let selected = target == row
        row = target
        if target == .back || target == .reset { return "return" }
        guard selected, let arrow = Self.arrows.first(where: { abs($0.x - x) <= 15 }) else { return nil }
        return arrow.direction < 0 ? "left" : "right"
    }
}

extension Game {
    func menuInput(_ hits: Set<String>) -> Set<String> {
        guard mode == .menu || mode == .paused else { return hits }
        if !page.open && mode == .menu && hits.contains("radio"), let report = page.previousReport {
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([report]) }
            return []
        }
        let old = settings, wasOpen = page.open
        page.handle(hits, &settings)
        if old != settings {
            french = settings.language.isFrench
            audio.mixer.volume = Volume(settings)
            settings.save()
            page.changed?(old, settings)
        }
        if wasOpen || page.open { return ["cancel"] }
        let hits = menu.handle(hits, self)
        if page.open { return ["cancel"] }
        if !hits.isEmpty { freeIssue = nil }
        if SettingsPage.pauseAction(hits, paused: mode == .paused, settings: page.open), City.town != nil {
            freeIssue = freeMe()
            if freeIssue == nil { mode = .play }
            return ["cancel"]
        }
        return hits
    }
}

import Foundation

/// One preferences record per edition. Levels are tenths, with 10 meaning the original gain or speed.
struct Settings: Codable, Equatable {
    enum Quality: String, Codable, CaseIterable {
        case full, balanced, fast

        // Keep the adaptive steps and the full size HUD. Lighting and reflection rays follow the inner picture.
        func scale(_ original: Float) -> Float {
            switch self {
            case .full: return original
            case .balanced: return original * 0.82
            case .fast: return original * 0.68
            }
        }
        var shadow: Int {
            switch self {
            case .full: return 2048
            case .balanced: return 1536
            case .fast: return 1024
            }
        }
    }
    enum Language: String, Codable, CaseIterable {
        case system, fr, en
        var isFrench: Bool { self == .system ? Locale.preferredLanguages.first?.hasPrefix("fr") == true : self == .fr }
    }

    var quality = Quality.full, fullScreen = false, fps = false
    /// Did the player pick the quality? nil in records from before the game could choose: anything but the usual quality was picked then.
    var chosen: Bool?
    var automatic: Bool { chosen.map { !$0 } ?? (quality == .full) }
    /// where the automatic choice begins on this Mac
    static var start = Quality.full
    var total = 10, surroundings = 10, vehicles = 10, voices = 10, music = 10
    /// signals of the game and of the menus; nil in records from before they had a row of their own
    private var signals: Int?
    var interface: Int {
        get { signals ?? 10 }
        set { signals = newValue }
    }
    var mouse = 10, inverted = false, controller = 10, shake = true
    var language = Language.system
    /// the studio opening; nil in records from before there was one
    var opening: Bool?
    var opens: Bool { opening ?? true }

    func look(_ x: Float, _ y: Float, _ rx: Float, _ ry: Float, _ dt: Float, aiming: Bool) -> (Float, Float) {
        let k: Float = (aiming ? 0.0016 : 0.0026) * (Float(mouse) / 10), pad = Float(controller) / 10
        let ax = x * k + rx * pad * dt * 2.9, ay = y * k - ry * pad * dt * 1.9
        return (ax, inverted ? -ay : ay)
    }

    func vibration(_ strength: Float) -> Float { shake ? strength * strength * 0.5 : 0 }

    static var isolated: Bool {
        Game.saveOverride != nil || CommandLine.arguments.contains("--test") || CommandLine.arguments.contains("--selfie")
    }
    static func decode(_ data: Data?) -> Settings {
        guard let data, let s = try? JSONDecoder().decode(Settings.self, from: data),
            [s.total, s.surroundings, s.vehicles, s.voices, s.music, s.interface].allSatisfy({ (0...10).contains($0) }),
            (1...30).contains(s.mouse), (1...30).contains(s.controller)
        else { return Settings() }
        return s
    }
    private static var testData: Data?
    static func read() -> Settings {
        decode(isolated ? testData : UserDefaults.standard.data(forKey: "settings"))
    }
    func save() {
        let data = try? JSONEncoder().encode(self)
        if Settings.isolated { Settings.testData = data } else { UserDefaults.standard.set(data, forKey: "settings") }
    }
}

import AppKit
import Metal

/// Keep the decisions independent of Metal so tests can describe a Mac without opening a device.
struct StartCheck {
    var macOS = 14, metal = true, apple7 = true, tier2 = true, tracing = true, apple9 = true
    var memory: UInt64 = 16 << 30
    var missing: String?

    enum Problem: Equatable {
        case system, metal, family, rays, memory, file(String), programs, resources, timeout, loading
        var message: (String, String) {
            let update = L(
                "Utilisez un Mac avec puce Apple et macOS 14 ou plus récent.",
                "Use a Mac with Apple silicon and macOS 14 or later.")
            let reinstall = L("Réinstallez PANAME.", "Reinstall PANAME.")
            let retry = L("Fermez les autres applications et relancez PANAME.", "Close other applications and reopen PANAME.")
            switch self {
            case .system: return (L("Cette version de macOS est trop ancienne.", "This version of macOS is too old."), update)
            case .metal: return (L("Ce Mac ne peut pas afficher le jeu.", "This Mac can’t display the game."), update)
            case .family: return (L("Ce Mac ne peut pas faire fonctionner PANAME.", "This Mac can’t run PANAME."), update)
            case .rays:
                return (
                    L("Ce Mac ne peut pas afficher les effets de lumière du jeu.", "This Mac can’t display the game’s lighting."), update
                )
            case .memory:
                return (
                    L("Ce Mac a moins de 8 Go de mémoire.", "This Mac has less than 8 GB of memory."),
                    L("Utilisez un Mac avec au moins 8 Go de mémoire.", "Use a Mac with at least 8 GB of memory.")
                )
            case .file:
                return (L("Un fichier du jeu manque ou est abîmé.", "A game file is missing or damaged."), reinstall)
            case .programs:
                return (
                    L("PANAME n’a pas pu préparer les images.", "PANAME couldn’t prepare the graphics."), reinstall
                )
            case .resources:
                return (L("Ce Mac manque de mémoire pour afficher le jeu.", "This Mac ran out of memory while drawing the game."), retry)
            case .timeout: return (L("Le chargement a pris trop de temps.", "Loading took too long."), retry)
            case .loading: return (L("PANAME n’a pas pu charger le jeu.", "PANAME could not load the game."), reinstall)
            }
        }
    }
    var problem: Problem? {
        if macOS < 14 { return .system }
        if !metal { return .metal }
        if !apple7 || !tier2 { return .family }
        if !tracing { return .rays }
        if memory < 8 << 30 { return .memory }
        return missing.map(Problem.file)
    }
    var slow: Bool { problem == nil && (!apple9 || memory == 8 << 30) }

    static func current(_ device: MTLDevice?) -> StartCheck {
        let mac = ProcessInfo.processInfo
        // M1 (Apple7) supports compute ray queries and tier 2 argument buffers. Apple9 adds hardware traversal.
        return StartCheck(
            macOS: mac.operatingSystemVersion.majorVersion, metal: device != nil,
            apple7: device?.supportsFamily(.apple7) == true, tier2: device?.argumentBuffersSupport == .tier2,
            tracing: device?.supportsRaytracing == true, apple9: device?.supportsFamily(.apple9) == true, memory: mac.physicalMemory)
    }

    static let files = ["scans.pack", "strides.pack", "town.plan", "default.metallib", "shops.txt", "tag.png"]
    static func missingFile(in directory: URL, sizes: [String: Int]) -> String? {
        for file in files {
            let u = directory.appendingPathComponent(file)
            guard let attributes = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                attributes.isRegularFile == true, let size = attributes.fileSize, size > 16, sizes[file] == size,
                let handle = try? FileHandle(forReadingFrom: u)
            else { return file }
            defer { try? handle.close() }
            if file == "shops.txt" {
                do { _ = try ShopWords.read(u) } catch {
                    fputs("\(error)\n", stderr)
                    return file
                }
                continue
            }
            if file == "tag.png" {
                guard size <= 200_000, let source = CGDataProvider(url: u as CFURL),
                    let image = CGImage(
                        pngDataProviderSource: source, decode: nil,
                        shouldInterpolate: true, intent: .defaultIntent), image.width == 2172, image.height == 724,
                    image.bitsPerPixel == 8, image.colorSpace?.model == .monochrome, let pixels = image.dataProvider?.data,
                    CFDataGetLength(pixels) >= image.height * image.bytesPerRow
                else { return file }
                continue
            }
            let magic = file.hasSuffix(".pack") ? ScanPack.magic : Data((file == "town.plan" ? "PLAN" : "MTLB").utf8)
            if (try? handle.read(upToCount: magic.count)) != magic { return file }
        }
        return nil
    }
}

/// The marker itself is the report. Only game events and numbers go here, never system logs, errors or paths.
final class SessionLog {
    private let marker: URL, report: URL, header: String, lock = NSLock()
    private var lines = [String](), last = "start", active = false
    init(beside save: URL, chip: String) {
        let folder = save.deletingLastPathComponent()
        marker = folder.appendingPathComponent("session.running")
        report = folder.appendingPathComponent("Paname-report.txt")
        let mac = ProcessInfo.processInfo
        header = """
            PANAME\(Game.version) (\(Game.trialNumber))
            macOS \(mac.operatingSystemVersionString)
            \(chip), \(mac.physicalMemory >> 30) GB
            """
    }
    func begin() -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        let unexpected = rename(marker.path, report.path) == 0
        active = true
        step("start")
        return unexpected ? report : nil
    }
    func step(_ name: String) { record("Loading " + name, stage: name) }

    func record(_ line: String, stage: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        // Refuse diagnostics from file APIs rather than attempting to strip pieces of a path.
        guard !line.contains("/"), !line.contains("@"), !line.contains("\n") else { return }
        if let stage { last = stage }
        lines.append(String(line.prefix(256)))
        if lines.count > 200 { lines.removeFirst() }
        let text = header + "\nLast loading step: " + last + "\n" + lines.joined(separator: "\n") + "\n"
        try? text.write(to: marker, atomically: true, encoding: .utf8)
    }
    func end() {
        lock.lock()
        defer { lock.unlock() }
        active = false
        try? FileManager.default.removeItem(at: marker)
    }
}

enum Startup {
    static var session: SessionLog?
    static var release: Bool { Town.wanted && Bundle.main.object(forInfoDictionaryKey: "PanameTown") != nil && !Settings.isolated }

    static func log(_ line: String) {
        print(line)
        session?.record(line)
    }
    static let version = Game.version + "-" + Game.trialNumber
    static var update: ((Progress) -> Void)?
    enum Progress {
        case programs(Int), people(Int), programDone, personDone
    }
    static func progress(_ event: Progress) {
        DispatchQueue.main.async { update?(event) }
    }

    static var unexpected: String {
        L("PANAME s’est arrêté brusquement.", "PANAME closed unexpectedly.")
    }
    static var showReport: String { L("R / Y   Voir le rapport", "R / Y   Show report") }
    static var preparing: String {
        L(
            "Votre Mac prépare les images du jeu pour cette version.",
            "Your Mac is preparing the graphics for this version.")
    }
    /// A Mac without rays in hardware or with little memory begins one level lower. From there the game finds its own way.
    static func chooseQuality(slow: Bool) {
        Settings.start = slow ? .balanced : .full
        guard !Settings.isolated, UserDefaults.standard.data(forKey: "settings") == nil else { return }
        var settings = Settings()
        settings.quality = Settings.start
        settings.chosen = false
        settings.save()
    }

    // Several loading workers may fail together. Leave them parked until the user closes the one alert.
    private static var showing = false
    static func fail(_ problem: StartCheck.Problem) -> Never {
        if CommandLine.arguments.contains("--test") { SelfTest.stop("loading failed") }
        if !Thread.isMainThread {
            DispatchQueue.main.async { if !showing { fail(problem) } }
            let wait = DispatchSemaphore(value: 0)
            while true { wait.wait() }
        }
        showing = true
        let alert = NSAlert()
        alert.messageText = problem.message.0
        alert.informativeText = problem.message.1
        alert.addButton(withTitle: L("Quitter", "Quit"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        session?.end()
        fflush(stdout)
        _exit(1)
    }
}

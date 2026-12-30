import Foundation
import QuartzCore

final class TownSaving {
    private var deadline: Double?
    var confirming: Bool { deadline != nil }
    private var elapsed = 0.0
    private let queue = DispatchQueue(label: "Paname.save", qos: .utility)
    private static let test = CommandLine.arguments.contains("--test") || CommandLine.arguments.contains("--selfie")

    func restart(_ hits: Set<String>, paused: Bool, now: Double = CACurrentMediaTime()) -> Bool {
        guard paused, hits.isEmpty || hits == ["n"] else {
            deadline = nil
            return false
        }
        if let end = deadline, now >= end { deadline = nil }
        if hits.isEmpty { return false }
        if confirming {
            deadline = nil
            return true
        }
        deadline = now + 5
        return false
    }

    // Leave an overdue save pending until the first safe picture.
    func due(_ g: Game, _ dt: Float) -> Bool {
        guard !g.testing, g.mode == .play else { return false }
        elapsed += Double(dt)
        guard elapsed >= (failed ? 5 : 60) else { return false }
        let p = g.player
        guard g.heat <= 0, g.lostT == 0, !p.gone, p.hp > 0, p.onGround, p.vy == 0, p.downT <= 0, p.tumble == nil,
            p.mount == nil, p.going == nil
        else { return false }
        // A game saved in a car reopens on foot.
        if let v = p.vehicle, v.airborne || v.fallen || v.dead || len(v.vel) > 0.1 { return false }
        elapsed = 0
        return true
    }

    func update(_ g: Game, _ dt: Float) {
        if takeFailure() { g.hud.toast(Self.failure) }
        if !Self.test && !protected && (City.town != nil || failed) && due(g, dt) { g.save(automatic: true) }
    }

    static var failure: String {
        L("Le jeu n’a pas pu sauvegarder et va réessayer.", "The game couldn’t save and will try again.")
    }
    private let lock = NSLock()
    private var problem = false, pending = false
    var failed: Bool { lock.withLock { problem } }

    private func report(_ failure: Bool) {
        lock.withLock {
            if failure && !problem { pending = true }
            problem = failure
        }
    }

    func takeFailure() -> Bool {
        lock.withLock {
            defer { pending = false }
            return pending
        }
    }

    enum Recovery {
        case previous, damaged, unreadable, elsewhere
        var message: String {
            switch self {
            case .previous: return L("Le jeu a chargé votre sauvegarde précédente.", "The game loaded your previous save.")
            case .damaged: return L("Le jeu n’a trouvé aucune sauvegarde utilisable.", "The game couldn’t open any of your saves.")
            case .unreadable: return L("Impossible de lire la sauvegarde.", "The game couldn’t read your save.")
            case .elsewhere: return L("Votre sauvegarde vient d’une autre carte.", "Your save is from another map.")
            }
        }
    }
    private(set) var recovery: Recovery?
    private var newer: Data?
    private var unread = false  // the save was there at the start, but could not be read; only used on the queue
    private(set) var protected = false
    private var overwriteUntil: Double?

    func confirm(_ hits: Set<String>, paused: Bool, now: Double = CACurrentMediaTime()) -> Bool {
        guard protected, paused, hits.subtracting(["cancel", "overwrite"]).isEmpty else {
            overwriteUntil = nil
            return false
        }
        if let end = overwriteUntil, now >= end { overwriteUntil = nil }
        guard hits.contains("overwrite") else {
            if !hits.isEmpty { overwriteUntil = nil }
            return false
        }
        if overwriteUntil != nil {
            protected = false
            overwriteUntil = nil
            return true
        }
        overwriteUntil = now + 5
        return false
    }

    var title: String? {
        if protected {
            let note = L(
                "Sauvegarde plus récente. Activez la sauvegarde dans le menu Pause.",
                "This save is newer. Turn saving on in the pause menu.")
            if recovery == .previous {
                return L(
                    "Sauvegarde précédente chargée, nouvelles sauvegardes désactivées.",
                    "Your previous save opened with saving turned off.")
            }
            return note
        }
        return recovery?.message
    }

    var warning: String? {
        // The short notice in the street is easy to miss, so the pause menu repeats it for as long as it is true.
        guard protected else { return failed ? Self.failure : nil }
        if overwriteUntil != nil {
            return L("Appuyez encore sur V ou Y pour remplacer la sauvegarde.", "Press V or Y again to replace the newer save.")
        }
        return L("Sauvegarde plus récente. V ou Y pour la remplacer.", "Newer save. Press V or Y to replace it.")
    }

    static func previous(_ url: URL) -> URL { url.deletingPathExtension().appendingPathExtension("previous") }

    private struct File {
        enum Kind: String { case ours, newer, elsewhere = "other-map", damaged }
        let data: Data
        let save: Game.Save?  // only if this version can play it
        let kind: Kind
    }
    private struct Edition: Decodable { let version: Int? }

    // A read error is not evidence of damage. Never move an inaccessible file.
    private static func read(_ url: URL, _ world: String?, _ layout: Int?) throws -> File? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        let save = try? JSONDecoder().decode(Game.Save.self, from: data)
        let fits = save.map { Game.accepts($0, world: world, layout: layout) } ?? false
        // A later version may use fields and maps unknown here. Its number still says that the file is not broken.
        let version = save?.version ?? (try? JSONDecoder().decode(Edition.self, from: data))?.version ?? 0
        let kind: File.Kind = version > Game.Save.current ? .newer : fits ? .ours : save != nil ? .elsewhere : .damaged
        return File(data: data, save: fits ? save : nil, kind: kind)
    }

    /// An older app writes its own map into the same file. The earlier progress on this map then only survives in the second file.
    private static func prefersBackup(_ save: Game.Save?, _ backup: Game.Save?, _ world: String?) -> Bool {
        guard let save, let backup else { return save == nil }
        return save.world != world && backup.world == world
    }

    // Preloading must not consume the recovery notice or change the files.
    static func preview(_ url: URL, world: String?, layout: Int?) -> Game.Save? {
        let save = (try? read(url, world, layout))?.save, backup = (try? read(previous(url), world, layout))?.save
        return prefersBackup(save, backup, world) ? backup : save
    }

    private static func putAside(_ url: URL, reason: String = "damaged") throws {
        let name = url.lastPathComponent + "." + reason + "-" + UUID().uuidString
        try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
    }

    func open(_ url: URL, world: String?, layout: Int?) -> Game.Save? {
        queue.sync {
            recovery = nil
            protected = false
            newer = nil
            unread = false
            overwriteUntil = nil
            var found: Game.Save?
            for path in [url, Self.previous(url)] {
                if let found, found.world == world { break }
                do {
                    guard let file = try Self.read(path, world, layout) else { continue }
                    if path != url && !Self.prefersBackup(found, file.save, world) { continue }
                    if file.kind == .newer {
                        newer = newer ?? file.data
                        protected = true
                    }
                    if let save = file.save {
                        if path != url { recovery = .previous }
                        found = save
                    } else if file.kind == .elsewhere {
                        // Looking at the title screen moves nothing. The first save sets this file aside.
                        recovery = .elsewhere
                    } else if file.kind == .damaged {
                        recovery = .damaged
                        try Self.putAside(path)
                    }
                } catch {
                    if found == nil { recovery = .unreadable }
                    if path == url { unread = true }
                }
            }
            return found
        }
    }

    private static func install(_ data: Data, at url: URL, for snapshot: Game.Save, beforeRename: () throws -> Void = {}) throws {
        let stage = url.deletingLastPathComponent().appendingPathComponent(".save-" + UUID().uuidString)
        do {
            try data.write(to: stage, options: .withoutOverwriting)
            guard let copy = try read(stage, snapshot.world, snapshot.layout), copy.data == data, copy.save != nil else {
                throw CocoaError(.fileWriteUnknown)
            }
            try beforeRename()
            if rename(stage.path, url.path) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } catch {
            if FileManager.default.fileExists(atPath: stage.path) { try FileManager.default.removeItem(at: stage) }
            throw error
        }
    }

    private func store(_ snapshot: Game.Save, at url: URL, approved: Data?) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(snapshot), backup = Self.previous(url), world = snapshot.world
        func read(_ url: URL) throws -> File? { try Self.read(url, world, snapshot.layout) }
        try Self.install(data, at: url, for: snapshot) {
            let primary = try read(url)
            var prior: File?
            do {
                prior = try read(backup)
            } catch {
                // The second copy must never keep the first from being written.
                try Self.putAside(backup, reason: "unreadable")
            }
            if let primary, primary.kind == .newer, primary.data != approved { throw CocoaError(.fileWriteNoPermission) }
            let replaced = Self.prefersBackup(primary?.save, prior?.save, world)
            if let primary, primary.save != nil, !unread, !replaced {
                if primary.data == prior?.data { return }
                // Keep a confirmed downgrade recoverable even after the next rotation.
                if let prior, prior.kind != .ours { try Self.putAside(backup, reason: prior.kind.rawValue) }
                try Self.install(primary.data, at: backup, for: snapshot)
            } else {
                if prior?.kind == .newer && approved == nil { throw CocoaError(.fileWriteNoPermission) }
                if let primary {
                    let reason = primary.kind == .ours ? File.Kind.elsewhere.rawValue : primary.kind.rawValue
                    try Self.putAside(url, reason: unread ? "unread" : reason)
                }
                if let prior, prior.save == nil { try Self.putAside(backup, reason: prior.kind.rawValue) }
                if prior?.save == nil { try Self.install(data, at: backup, for: snapshot) }
            }
        }
        unread = false
    }

    // A later new game or quit must finish after any outstanding autosave.
    func write(_ snapshot: Game.Save, to url: URL, automatic: Bool) {
        guard !protected else { return }
        elapsed = 0
        let approved = newer
        let work = { [self] in
            do {
                try store(snapshot, at: url, approved: approved)
                report(false)
            } catch {
                report(true)
            }
        }
        if automatic { queue.async { work() } } else { queue.sync { work() } }
    }
}

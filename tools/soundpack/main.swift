import Foundation

// Makes sounds.pack out of recordings and recipes. Run it with tools/soundpack.sh; the recipes are explained in sounds/README.md

enum Game {
    static let saveOverride: URL? = URL(fileURLWithPath: ".")
}

func stop(_ s: String) -> Never {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    exit(1)
}
let words = Array(CommandLine.arguments.dropFirst())
if words.first == "look", words.count == 2 || words.count == 4 {
    let a = words.count == 4 ? Double(words[2]) : 0, b = words.count == 4 ? Double(words[3]) : 600
    guard let a, let b, b > a else { stop("look <recording> [from] [to], in seconds") }
    do {
        for (s, e, d) in try Builder.look(URL(fileURLWithPath: words[1]), a, b) {
            print(String(format: "[%.3f, %.3f]  %.2f s, %.0f dB above the background", s, e, e - s, d))
        }
    } catch { stop("\(error)") }
    exit(0)
}
if words == ["names"] {
    print(Table.names.joined(separator: "\n"))
    exit(0)
}
// soundpack <recipes> <recordings> <sounds.pack>, or soundpack table <folder with table.csv> <recipes> <recordings or -> <sounds.pack>
let made = words.first == "table" ? words.dropFirst().first : nil, rest = made == nil ? words : Array(words.dropFirst(2))
guard rest.count == 3 else {
    stop(
        "soundpack <folder of recipes> <folder of recordings> <sounds.pack>\nsoundpack table <folder with table.csv> <folder of recipes> "
            + "<folder of recordings, or -> <sounds.pack>\nsoundpack look <recording> [from] [to]\nsoundpack names")
}
let folder = URL(fileURLWithPath: rest[0]), raw = rest[1], out = URL(fileURLWithPath: rest[2])
do {
    let table = try made.map { try Table(URL(fileURLWithPath: $0)) }
    let list =
        raw == "-"
        ? []
        : try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    if list.isEmpty && table == nil { stop("there are no recipes in \(folder.path)") }
    var b = try Builder(raw: URL(fileURLWithPath: raw == "-" ? made! : raw))
    defer { b.clean() }
    do {
        b.filled = table?.filled ?? []
        for u in list { try b.add(u) }
        if let table, let made { try b.add(table, in: URL(fileURLWithPath: made)) }
        try b.write(out)
    } catch {
        b.clean()
        stop("Stopped: \(error)")
    }
    let text = out.deletingLastPathComponent().appendingPathComponent("SOUND-CREDITS.txt")
    try b.credits.write(to: text, atomically: true, encoding: .utf8)
    print(b.lines.joined(separator: "\n"))
    for w in b.warnings { print("listen again: \(w)") }
    if let table {
        print("from the table: \(table.rows.count) names, \(table.rows.reduce(0) { $0 + $1.files.count }) files")
        if !table.empty.isEmpty { print("no file yet, today's sound stays: \(table.empty.joined(separator: ", "))") }
    }
    print("written: \(out.path) and \(text.path)")
} catch { stop("Stopped: \(error)") }

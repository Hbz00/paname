import Foundation

/// `table.csv` beside a folder of finished sounds: one row for each name of the game. Explained in sounds/README.md
/// What it names takes the place of the recipes; a row without a file changes nothing, so that the table can be filled bit by bit.
struct Table {
    static let columns = ["name", "files", "loudness", "distance", "loop", "pitch", "author", "licence", "page", "layer", "bar", "note"]
    struct Row { var line: Int, name: String, files: [URL], words: [String: String] }
    var rows: [Row] = []
    /// names whose files are not there yet
    var empty: [String] = []

    /// The names that no recipe fills any more. Sounds from afar, or a second layer, come on top of what is there.
    var filled: Set<String> {
        Set(rows.filter { $0.words["distance"]?.lowercased() != "far" && ($0.words["layer"] ?? "0") == "0" }.map(\.name))
    }

    /// all names the game knows: a short sound with its number (`walk.0`), or a long one (`city.quay.day`)
    static let names: [String] = {
        var l: [String] = []
        for s in Snd.allCases { for k in 0..<s.subs { l.append("\(s).\(k)") } }
        for p in ["boulevard", "street", "square", "quay", "garden", "courtyard"] {
            for t in ["day", "noon", "evening", "night"] { l.append("city.\(p).\(t)") }
        }
        l += [
            "rain.street", "rain.awning", "thunder", "birds.sparrows", "water.jet", "water.fountain", "water.river", "metro.entrance",
            "metro.grating", "cafe.terrace", "cafe.terrace.evening", "cafe.inside", "bells.light", "bells.heavy"
        ]
        for k in 0..<3 { l += ["radio.\(k)", "radio.\(k).jingle", "radio.\(k).speaker"] }
        return l + ["sting.opening", "sting.mission", "sting.done", "sting.failed"]
    }()
    /// `walk.0` as sound and number; `cup` alone means `cup.0`
    static func short(_ n: String) -> (Snd, Int)? {
        let p = n.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let s = Snd.named[p[0]], p.count < 3, let k = p.count == 2 ? Int(p[1]) : 0, (0..<s.subs).contains(k) else { return nil }
        return (s, k)
    }
    /// recorded or made with two channels; everything else sounds from one spot
    static func wide(_ n: String) -> Bool { ["city", "rain", "radio", "music", "sting"].contains { n.hasPrefix($0 + ".") } }
    /// it is played once and then it is over
    static func once(_ n: String) -> Bool {
        n.hasPrefix("thunder") || n.hasPrefix("bells.") || n.hasPrefix("sting.")
            || n.hasPrefix("radio.") && n.split(separator: ".").count > 2
    }

    /// comma-separated values; a field in quotes may hold commas, quotes (twice) and new lines. Each row with its line in the file
    static func cells(_ text: String) -> [(Int, [String])] {
        var out: [(Int, [String])] = [], row: [String] = [], cell = "", quoted = false, line = 1, first = 1
        let c = Array(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{feff}", with: "") + "\n")
        var i = 0
        while i < c.count {
            let x = c[i]
            i += 1
            if x == "\n" { line += 1 }
            if quoted {
                if x != "\"" {
                    cell.append(x)
                } else if i < c.count, c[i] == "\"" {
                    cell.append("\"")
                    i += 1
                } else {
                    quoted = false
                }
            } else if x == "\"" && cell.trimmingCharacters(in: .whitespaces).isEmpty {
                quoted = true
                cell = ""
            } else if x == "," || x == "\n" {
                row.append(cell.trimmingCharacters(in: .whitespacesAndNewlines))
                cell = ""
                if x == "\n" {
                    if row.contains(where: { !$0.isEmpty }) && !row[0].hasPrefix("#") { out.append((first, row)) }
                    row = []
                    first = line
                }
            } else {
                cell.append(x)
            }
        }
        return out
    }

    init(_ folder: URL) throws {
        let folder = folder.standardizedFileURL.resolvingSymlinksInPath(), url = folder.appendingPathComponent("table.csv")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw Fault("there is no table.csv in \(folder.path)") }
        let cells = Table.cells(text)
        guard let head = cells.first?.1 else { throw Fault("table.csv is empty") }
        if let bad = head.first(where: { !Table.columns.contains($0) }) {
            throw Fault("table.csv, first line: unknown column '\(bad)'. The columns are \(Table.columns.joined(separator: ","))")
        }
        guard head.contains("name"), head.contains("files"), Set(head).count == head.count else {
            throw Fault("table.csv needs the columns name and files, each column once")
        }
        // what stands in the row `*` counts for every row that leaves it out
        var all: [String: String] = [:], seen = Set<String>()
        for (line, row) in cells.dropFirst() {
            guard row.count <= head.count else {
                throw Fault("table.csv, line \(line): \(row.count) fields, but \(head.count) columns. Put a text with commas in quotes")
            }
            var w = Dictionary(uniqueKeysWithValues: zip(head, row)).filter { !$0.value.isEmpty }
            guard var name = w["name"] else { throw Fault("table.csv, line \(line): there is no name") }
            if name == "*" {
                all = w
                continue
            }
            for (k, v) in all where w[k] == nil && k != "name" { w[k] = v }
            if let (s, k) = Table.short(name) {
                name = "\(s).\(k)"
            } else if !Builder.known(reel: name) {
                let near = Table.names.filter { $0.hasPrefix(name.prefix(while: { $0 != "." }) + ".") }
                throw Fault(
                    "table.csv, line \(line): the game has no sound '\(name)'"
                        + (near.isEmpty ? "" : "; there is \(near.prefix(8).joined(separator: ", "))"))
            }
            let id = "\(name) \(w["distance"] ?? "") \(w["layer"] ?? "")"
            guard seen.insert(id).inserted else { throw Fault("table.csv, line \(line): '\(name)' is there twice") }
            let files = try (w["files"] ?? "").split(separator: ";").flatMap {
                try Table.find(String($0).trimmingCharacters(in: .whitespaces), folder, line)
            }
            if files.isEmpty { empty.append(name) } else { rows.append(Row(line: line, name: name, files: files, words: w)) }
        }
    }
    /// files of this name; `*` stands for anything
    private static func find(_ pattern: String, _ folder: URL, _ line: Int) throws -> [URL] {
        guard !pattern.isEmpty else { return [] }
        guard !pattern.hasPrefix("/"), !pattern.split(separator: "/").contains("..") else {
            throw Fault("table.csv, line \(line): '\(pattern)' lies outside the folder")
        }
        let whole = folder.appendingPathComponent(pattern), dir = whole.deletingLastPathComponent(), last = whole.lastPathComponent
        let list = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return list.filter { !$0.lastPathComponent.hasPrefix(".") && fnmatch(last, $0.lastPathComponent, 0) == 0 }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

extension Builder {
    /// puts the sounds of a table in; call it after the recipes, with `filled` set before them
    mutating func add(_ t: Table, in folder: URL) throws {
        look(in: folder)
        filled = []
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        for r in t.rows {
            do { try add(r, base) } catch let f as Fault { throw Fault("table.csv, line \(r.line), \(r.name): \(f)") }
        }
    }
    private mutating func add(_ r: Table.Row, _ base: String) throws {
        func number(_ k: String) throws -> Double? {
            guard let v = r.words[k] else { return nil }
            guard let x = Double(v), x.isFinite else { throw Fault("\(k) is a number, not '\(v)'") }
            return x
        }
        func word(_ k: String, _ of: [String]) throws -> String? {
            guard let v = r.words[k]?.lowercased() else { return nil }
            guard of.contains(v) else { throw Fault("\(k) is \(of.joined(separator: ", ")) or nothing, not '\(v)'") }
            return v
        }
        let loop = try word("loop", ["yes", "no", "exact"]), distance = try word("distance", ["near", "far"]), short = Table.short(r.name)
        for (i, u) in r.files.enumerated() {
            var e = Recipe.Entry("made")
            e.gain = "each"
            e.trim = try number("loudness")
            e.pitch = try number("pitch")
            if distance == "far" { e.far = true }
            let path = u.standardizedFileURL.resolvingSymlinksInPath().path
            guard path.hasPrefix(base) else { throw Fault("'\(u.lastPathComponent)' lies outside the folder") }
            let long = try Builder.seconds(u)
            if let (s, k) = short {
                e.sound = "\(s)"
                e.sub = Recipe.Numbers([k])
                e.layer = try number("layer").map { Int($0) }
                e.loop = loop.map { $0 != "no" } ?? s.lasting
                if e.loop! { e.cross = loop == "exact" ? 0 : min(0.1, long / 4) }
                e.cuts = [e.loop! ? [0, long] : try Builder.heard(u, long)]
            } else {
                // a second file for the same name is another version of it
                let own = i == 0 ? r.name : "\(r.name).\(i + 1)"
                guard i == 0 || i < 9 && Builder.known(reel: own) && Builder.plain(reel: own) == Builder.plain(reel: r.name) else {
                    throw Fault("takes one file\(r.name.hasPrefix("music") || r.name.hasPrefix("radio") ? "" : ", at most nine")")
                }
                e.reel = own
                e.start = 0
                e.end = long
                e.loop = loop.map { $0 != "no" } ?? !Table.once(r.name)
                if e.loop! { e.cross = loop == "exact" ? 0 : min(2, long / 4) }
                e.mono = !Table.wide(r.name)
                e.bar = try number("bar")
                if r.words["layer"] != nil { throw Fault("layer is for short sounds; the layers of music are music.<theme>.0 to .3") }
            }
            let source = Recipe.Source(
                file: String(path.dropFirst(base.count)), title: "Sounds by \(r.words["author"] ?? "")", author: r.words["author"],
                page: r.words["page"], licence: r.words["licence"])
            do {
                try autoreleasepool { try add(e, Recipe(sources: ["made": source], entries: []), "table.csv") }
            } catch let f as Fault { throw Fault("\(u.lastPathComponent): \(f)") }
        }
    }
    /// how long a file is, in seconds
    static func seconds(_ url: URL) throws -> Double {
        let ch = try load(url, 0, 1800, most: true)
        guard let n = ch.first?.count, n > 0 else { throw Fault("\(url.lastPathComponent) is empty") }
        return Double(n) / 44100
    }
    /// the part of a finished sound in which something is heard: silence before and after it would only cost memory
    static func heard(_ url: URL, _ long: Double) throws -> [Double] {
        let ch = try load(url, 0, long, most: true), n = ch[0].count, w = 220
        let e = stride(from: 0, to: max(1, n - w), by: w).map { s in
            ch.reduce(Float(0)) { m, x in x[s..<min(n, s + w)].reduce(m) { max($0, abs($1)) } }
        }
        let top = e.max() ?? 0
        guard top > 1e-4 else { throw Fault("there is nothing to hear in it") }
        let a = e.firstIndex { $0 > top * 0.003 }!, b = e.lastIndex { $0 > top * 0.001 }!
        return [max(0, Double((a - 4) * w) / 44100), min(long, Double((b + 6) * w) / 44100)]
    }
}

import Foundation

/// Use the same reader for the build, the offline check and the game.
enum ShopWords {
    private static let keys: Set<String> = {
        let fixed = """
            tabac tabac-detail tabac-glass tabac-extra disquaire disquaire-detail antiquaire primeur primeur-detail tailleur
            tailleur-detail vaisselle bistrot chocolatier chocolatier-detail ferme pharmacie pharmacie-detail cave mode
            boulangerie boulangerie-detail boulangerie-glass librairie librairie-detail fromagerie cordonnier cordonnier-detail
            fleuriste opticien cafe cafe-detail cafe-glass cafe-extra kiosk kiosk-side
            """
        var names = Set(fixed.split(whereSeparator: { $0.isWhitespace }).map(String.init))
        for n in 0...72 where ![1, 2, 7].contains(n) { names.insert(String(n)) }
        for n in 0..<16 { names.insert("paint\(n)") }
        for n in 0..<10 { names.insert("menu\(n)") }
        return names
    }()

    struct Problem: Error, CustomStringConvertible {
        let line: Int
        let reason: String
        var description: String { "shops.txt:\(line): \(reason)" }
    }

    static func read(_ url: URL) throws -> [String: [String]] {
        guard let data = try? Data(contentsOf: url) else { throw Problem(line: 1, reason: "cannot read the shop signs") }
        let lines = data.split(separator: 10, omittingEmptySubsequences: false)
        var signs = [String: [String]]()
        for (i, bytes) in lines.enumerated() {
            guard let line = String(bytes: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                throw Problem(line: i + 1, reason: "save as UTF-8")
            }
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            let key = fields[0]
            guard keys.contains(key) else { throw Problem(line: i + 1, reason: "unknown key '\(key)'") }
            guard signs[key] == nil else { throw Problem(line: i + 1, reason: "duplicate key '\(key)'") }
            let words = Array(fields.dropFirst())
            let limit = Int(key) == nil ? 1 : 8
            guard (1...limit).contains(words.count) else {
                throw Problem(line: i + 1, reason: "expected a key, | and 1 to \(limit) sign texts")
            }
            for word in words {
                guard word.unicodeScalars.count <= 48, word.rangeOfCharacter(from: .alphanumerics) != nil,
                    word.unicodeScalars.allSatisfy({
                        $0.value < 128 || "àâäçéèêëîïôöùûüÿœæÀÂÄÇÉÈÊËÎÏÔÖÙÛÜŸŒÆ·€’–-".unicodeScalars.contains($0)
                    }),
                    word.rangeOfCharacter(from: .controlCharacters) == nil
                else { throw Problem(line: i + 1, reason: "use 1 to 48 printable French characters with a letter or digit") }
            }
            signs[key] = words
        }
        if let missing = keys.subtracting(signs.keys).sorted().first {
            throw Problem(line: lines.count, reason: "end of file, missing key '\(missing)'")
        }
        return signs
    }

    private static let table: [String: [String]] = {
        let url = Bundle.main.url(forResource: "shops", withExtension: "txt") ?? URL(fileURLWithPath: "content/shops.txt")
        do { return try read(url) } catch {
            fputs("\(error)\n", stderr)
            return [:]
        }
    }()

    // A damaged development copy must still give the mesh builder visible letters.
    static func choices(_ key: String) -> [String] { table[key] ?? ["COMMERCE"] }
    static func text(_ key: String) -> String { choices(key)[0] }
}

#if CHECK_SHOPS
    @main enum CheckShops {
        static func main() {
            do { _ = try ShopWords.read(URL(fileURLWithPath: CommandLine.arguments[1])) } catch {
                fputs("\(error)\n", stderr)
                exit(1)
            }
        }
    }
#endif

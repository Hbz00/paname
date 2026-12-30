import Foundation

// The mixer only needs the default levels. Keep preferences isolated without linking the game.
enum Game {
    static let saveOverride: URL? = URL(fileURLWithPath: ".")
}

enum SoundScene {}

SoundTest.more = [("pack", PackTest.run), ("reels", MixTest.run), ("city", SceneTest.run), ("table", TableTest.run)]
if let f = CommandLine.arguments.dropFirst(2).first(where: { $0.hasPrefix("file:") }) {
    // sound <folder> file:<sounds.pack>: looks at a finished pack
    PackTest.real(String(f.dropFirst(5)))
} else if CommandLine.arguments.contains("names") {
    // sound <folder> names: every name of the game, how many versions of it are made in code, and how long they are, in seconds
    let b = Bank()
    b.fill()
    for n in Table.names {
        let l = Table.short(n).map { b.all($0.0, $0.1).map { Float($0.n) / $0.rate / SR } } ?? []
        print(String(format: "\(n)\t%d\t%.2f\t%.2f", l.count, l.min() ?? 0, l.max() ?? 0))
    }
} else {
    SoundTest.run(CommandLine.arguments[1], Array(CommandLine.arguments.dropFirst(2)))
}

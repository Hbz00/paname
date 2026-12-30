import Foundation

/// Memory of the program itself. macOS keeps the last 64 big blocks a program has given back, in case it wants some again; after loading that was half a gigabyte of old building drafts.
enum Heap {
    /// hands those blocks back to the system: a run of new blocks, never written to and so without weight, takes their places.
    static func tidy() {
        if let k = getenv("MallocLargeCache"), strcmp(k, "0") == 0 { return }
        let p = (0..<200).map { _ in malloc(2_300_000) }
        for q in p { free(q) }
    }
    /// Freed blocks of 32 KB to 2 MB, the drafts of every mesh, would stay with the program until the whole Mac runs short: half a gigabyte. The system's own thrifty way of handing out memory gives them back at once,
    /// but it is chosen when a program starts, so the game starts itself once more, in place, before it has done anything
    static func lean() {
        let k = "MallocSpaceEfficient", big = "MallocLargeCache"
        if getenv(k) != nil && getenv(big) != nil { return }
        guard setenv(k, "1", 0) == 0, setenv(big, "0", 0) == 0 else { return }
        var n = UInt32(PATH_MAX), path = [CChar](repeating: 0, count: Int(n))
        guard _NSGetExecutablePath(&path, &n) == 0 else { return }
        execv(path, CommandLine.unsafeArgv)
    }  // comes back only when that failed: then everything goes on as before
}
/// the same work for 0..<n, cut into pieces that all cores share; every piece writes only to its own places
func shareOut(_ n: Int, _ piece: Int, _ f: (Range<Int>) -> Void) {
    let k = (n + piece - 1) / piece
    if k < 2 {
        if n > 0 { f(0..<n) }
        return
    }
    DispatchQueue.concurrentPerform(iterations: k) { f($0 * piece..<min(n, ($0 + 1) * piece)) }
}

/// A stamp of the actual bytes. Two builds can have the same length and date.
struct BakeKey {
    var h: UInt64 = 0xcbf29ce484222325
    mutating func add(_ b: UnsafeRawBufferPointer) {
        h = (h ^ UInt64(b.count)) &* 0x100000001b3
        update(b)
    }
    mutating func update(_ b: UnsafeRawBufferPointer) {
        var a = h, i = 0
        while i + 8 <= b.count {
            a = (a ^ b.loadUnaligned(fromByteOffset: i, as: UInt64.self)) &* 0x100000001b3
            a ^= a >> 29
            i += 8
        }
        while i < b.count {
            a = (a ^ UInt64(b[i])) &* 0x100000001b3
            i += 1
        }
        h = a
    }
    mutating func add<T>(_ a: [T]) { a.withUnsafeBytes { add($0) } }
    /// where things lie that can be made again: the user's caches folder. A test keeps its own beside the program it tests, so that test copies do not overwrite each other's, but never inside a finished app
    static let folder: URL? = {
        let c = CommandLine.arguments, test = c.contains("--test") || c.contains("--selfie")
        if test, let e = Bundle.main.executableURL, !e.path.contains(".app/") {
            return e.deletingLastPathComponent().appendingPathComponent("kept")
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first.map {
            test ? $0.appendingPathComponent("Paname test") : $0
        }
    }()
    static let build: BakeKey? = {
        guard let e = Bundle.main.executableURL, let d = try? Data(contentsOf: e, options: .mappedIfSafe) else { return nil }
        var k = BakeKey()
        d.withUnsafeBytes { k.add($0) }
        return k
    }()
}

import Metal
import Foundation
import AppKit

/// Graphics work that gets lost. macOS cuts a piece of work off when it waits or runs for more than about five seconds, and ignores a queue for good once that has happened to it twice.
/// The upscaler of the system has a queue of its own that nobody can renew, and our pictures wait for it: after a loss everything made with the old queues is made anew, see `Renderer.renew`.
extension GPU {
    /// `age` counts our queues: what a picture of an earlier one reports late says nothing about the present one
    private(set) static var age = 0, fixes = 0
    private static var bad = false, owed: [(MTLCommandBuffer) -> Void] = []
    private static let key = NSLock(), out = DispatchGroup()
    private static func locked<T>(_ f: () -> T) -> T {
        key.lock()
        defer { key.unlock() }
        return f()
    }
    static func lose(_ a: Int) { locked { if a == age { bad = true } } }
    static var lost: Bool { locked { bad } }
    /// called under the same door as the return of pictures; the game takes a new queue just afterwards
    static func recover() {
        locked {
            bad = false
            age += 1
            fixes += 1
        }
    }

    struct Flights {
        private var old: [Int: Int] = [:]
        var pending: (light: Float?, ms: Double, slow: Bool)?
        mutating func abandon(_ a: Int, _ n: Int) -> Bool {
            if n > 0 {
                if old.count >= 2 { return false }
                old[a] = n
            }
            pending = nil
            return true
        }
        mutating func finish(_ a: Int, _ age: Int, _ l: Float, _ ms: Double?, _ slow: Bool) -> Bool {
            if a != age {
                if let n = old[a] { old[a] = n > 1 ? n - 1 : nil }
                return false
            }
            if let ms = ms { pending = (l.isFinite && l > 0 ? l : pending?.light, ms, slow || pending?.slow == true) }
            return true
        }
    }
    static func stop(_ why: String) -> Never {
        Startup.log("graphics: \(why)")
        fflush(stdout)
        if CommandLine.arguments.contains("--test") { SelfTest.stop(why) }
        if why.contains("timed out") { Startup.fail(.timeout) }
        if why.contains("resources") || why.contains("targets") { Startup.fail(.resources) }
        Startup.fail(.loading)
    }
    static func program<T>(_ result: T?) -> T {
        guard let result else { Startup.fail(.programs) }
        return result
    }
    static func need<T>(_ x: T?) -> T {
        guard let x = x else { stop("out of graphics resources") }
        return x
    }
    static func submit(_ cb: MTLCommandBuffer) -> DispatchGroup {
        let g = DispatchGroup()
        g.enter()
        cb.addCompletedHandler { _ in g.leave() }
        cb.commit()
        return g
    }

    static func arrived(_ g: DispatchGroup, by end: DispatchTime, late: @escaping () -> Void) -> Bool {
        if g.wait(timeout: end) == .success { return true }
        g.notify(queue: .global(), execute: late)
        return false
    }

    /// Work that is done once and kept, such as the surfaces painted at the start: handed in at once, and done again if it got lost.
    static func once(_ f: @escaping (MTLCommandBuffer) -> Void) {
        if Drill.eats("once") {
            locked { owed.append(f) }
            return
        }
        let cb = need(queue.makeCommandBuffer())
        f(cb)
        out.enter()
        cb.addCompletedHandler { c in
            if c.error != nil { locked { owed.append(f) } }
            out.leave()
        }
        cb.commit()
    }
    /// Some callers read the results straight back. Never return to them with unfinished work.
    @discardableResult static func settle(optional: Bool = false) -> Bool {
        let end = DispatchTime.now() + 60
        for k in 0...6 {
            guard out.wait(timeout: end) == .success else { stop("work for the start timed out") }
            let l = locked { () -> [(MTLCommandBuffer) -> Void] in
                defer { owed = [] }
                return owed
            }
            if l.isEmpty { return true }
            if k == 6 {
                if optional {
                    queue = need(dev.makeCommandQueue())
                    return false
                }
                stop("work for the start repeatedly lost")
            }
            Startup.log("graphics: \(l.count) pieces of work for the start got lost, done again")
            if k > 1 { usleep(200_000) }
            queue = need(dev.makeCommandQueue())
            for f in l { once(f) }
        }
        return false
    }
}

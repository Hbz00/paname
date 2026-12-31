import Foundation
import Metal
import QuartzCore

/// How much memory each step of loading takes. Speaks only when MEM=1 is set, for tests.
enum Memory {
    static let on = ProcessInfo.processInfo.environment["MEM"] != nil, t0 = CACurrentMediaTime()
    static func foot() -> (now: Double, peak: Double) {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        return (Double(i.phys_footprint) / 1e6, Double(i.ledger_phys_footprint_peak) / 1e6)
    }
    /// What fills the program at one moment, in MB. The driver of the chip keeps memory of its own while pictures are drawn: a fixed part that every program
    /// pays that traces rays, and one for the corners in view that only grows. It differs from Mac to Mac and from run to run, so `own` is what two builds are compared by
    struct Fill {
        var foot = 0.0, chip = 0.0, pages = 0.0, used = 0.0, tracing = 0.0, heap = 0.0
        /// what the game has asked for itself, on the chip and in the program
        var own: Double { chip + heap }
        var text: String {
            String(
                format: "%.0f MB, of it the game's own %.0f: chip %.0f (town %.0f, %.0f used; its tracing %.0f), program %.0f", foot, own,
                chip,
                pages, used, tracing, heap)
        }
    }
    static func fill() -> Fill {
        Fill(
            foot: foot().now, chip: Double(GPU.dev.currentAllocatedSize) / 1e6, pages: Double(Pages.shared.held) / 1e6,
            used: Double(Pages.shared.used) / 1e6, tracing: (City.town?.tracing ?? 0) / 1e6, heap: Double(mstats().bytes_total) / 1e6)
    }
    static func mem(_ s: String) {
        if !on { return }
        let f = foot(), h = mstats(), (used, count) = GPU.space
        print(
            String(
                format: "%6.2f s mem %@ footprint %5.0f peak %5.0f | chip %5.0f, geometry %6.1f in %d stores | heap used %5.0f of %5.0f",
                CACurrentMediaTime() - t0, s.padding(toLength: 16, withPad: " ", startingAt: 0), f.now, f.peak,
                Double(GPU.dev.currentAllocatedSize) / 1e6, Double(used) / 1e6, count, Double(h.bytes_used) / 1e6,
                Double(h.bytes_total) / 1e6))
        fflush(stdout)
        if ProcessInfo.processInfo.environment["WAIT"] == s { sleep(40) }
    }
    /// Says what fills the memory each time it has grown by another 200 MB. Runs beside the game until it ends.
    static func watch() {
        if !on { return }
        Thread.detachNewThread {
            var most = 0.0
            while true {
                usleep(20_000)
                let f = foot().now
                if f < most + 200 { continue }
                most = f
                let h = mstats(), p = Pages.shared
                print(
                    String(
                        format:
                            "%6.2f s peak %5.0f | chip %5.0f, of it town pages %5.0f (%5.0f used), first store %5.0f, tracing %4.0f in %d builds | heap %5.0f of %5.0f",
                        CACurrentMediaTime() - t0, f, Double(GPU.dev.currentAllocatedSize) / 1e6, Double(p.held) / 1e6,
                        Double(p.used) / 1e6, Double(GPU.space.0) / 1e6, Double(Tracer.shared.bytes) / 1e6, Tracer.shared.busy,
                        Double(h.bytes_used) / 1e6, Double(h.bytes_total) / 1e6))
                fflush(stdout)
            }
        }
    }
    static func list(_ s: String, _ g: [Geo]) {
        if !on { return }
        var seen = Set<Int>(), b = 0, t = 0
        for x in g where seen.insert(x.gid).inserted {
            b += x.blas?.size ?? 0
            t += x.tris
        }
        print(String(format: "mem   tracing %@ %6.1f MB, %d things, %d thousand triangles", s, Double(b) / 1e6, seen.count, t / 1000))
    }
}

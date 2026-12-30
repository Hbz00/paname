import AppKit
import CoreGraphics
import Foundation
import QuartzCore

/// The studio slide on its original 1280 × 720 stage.
final class Whoever {
    typealias P = Cut.P

    // Sound cues in order: W, eyes, slide, name, settle, You, work, here, now, stop, blink,
    // last drop, dive, street and end. The short opening starts on settle.
    static let home = 1.879, dive = 4.47, street = 5.54, end = 6.4
    static var heard: ((String) -> Void)?
    static let cues: [(at: Double, name: String)] = [
        (0.05, "opening.w"), (0.402, "opening.eyes"), (1.012, "opening.slide"), (1.65, "opening.name"),
        (home, "opening.settle"), (1.973, "opening.you"), (2.297, "opening.work"), (2.681, "opening.here"),
        (3.011, "opening.now"), (3.34, "opening.stop"), (3.75, "opening.blink"), (4.413, "opening.drop"),
        (dive, "opening.dive"), (street, "opening.street"), (end, "opening.end")
    ]

    var size: CGSize
    init(_ size: CGSize) { self.size = size }

    private static let rest = Cut.path(Cut.studio.dropFirst().flatMap { $0 })
    private static let eye = Cut.path([Cut.eyes[1]])
    private let queue = DispatchQueue(label: "Whoever.paint", qos: .userInitiated)
    private lazy var paint = Paint()
    func prepare() {
        queue.async { _ = self.paint }
    }

    private func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = min(1, max(0, (t - a) / (b - a)))
        return u * u * u * (10 + u * (6 * u - 15))
    }

    /// Only the bottom vertex of each lid moves. At rest the eyes use the original contours.
    private func w(_ c: CGContext, _ t: Double) {
        let r = 64 * curve(t, 0.05, 0.331, 0.334, 0, 0.124, 1)
        if r < 64 {
            c.addPath(Cut.path([[P(-2, 36.22 - r), P(109, 47.89 - r), P(109, 47.89 + r), P(-2, 36.22 + r)]]))
            c.clip()
        }
        let b = t - 3.75
        let open =
            t < 0.65 ? curve(t, 0.402, 0.584, 0.17, 0.34, 0.12, 1) : 1 - ramp(b, 0, 0.061) + curve(b, 0.106, 0.238, 0.19, 0.67, 0.16, 1)
        var parts = [Cut.studio[0][0]]
        if open > 0.001 {
            for lid in Cut.eyes {
                let a = lid[0], b = lid[1], p = lid[2]
                let line = a.y + (b.y - a.y) * (p.x - a.x) / (b.x - a.x)
                parts.append([a, b, P(p.x, line + (p.y - line) * open)])
            }
        }
        c.addPath(Cut.path(parts))
        c.fillPath(using: .evenOdd)
    }

    private func slide(_ c: CGContext, _ t: Double, _ edge: Double) {
        c.setFillColor(Paper.white)
        if t >= 0.65 && edge > 101 {
            c.saveGState()
            if edge < 525 {
                let lean = 51 * (-0.2 + 0.305104235 * ramp(edge, 136, 256))
                c.addPath(Cut.path([[P(0, -1), P(edge - lean, -1), P(edge + lean, 101), P(0, 101)]]))
                c.clip()
            }
            c.addPath(Self.rest)
            c.fillPath(using: .evenOdd)
            c.restoreGState()
        }
        w(c, t)
        if t >= 4.5 {
            c.setBlendMode(.clear)
            c.addPath(Self.eye)
            c.fillPath()
        }
    }

    /// The street underneath stays live through the right eye and takes the whole frame before the end.
    @discardableResult func draw(_ c: CGContext, _ t: Double) -> Bool {
        let track = curve(t, Self.dive, Self.street, 0.5, 0, 0.48, 1)
        guard track < 0.99999 else { return t < Self.end }
        c.saveGState()
        defer { c.restoreGState() }
        c.setFillColor(Paper.ink)
        c.fill(CGRect(origin: .zero, size: size))
        let k = min(size.width / 1280, size.height / 720)
        c.translateBy(x: size.width / 2 - 640 * k, y: size.height / 2 - 360 * k)
        c.scaleBy(x: k, y: k)

        let lead = curve(t, 1.012, 1.829, 0.467, 0, 0.22, 1)
        let settle = curve(t, 0.93, 1.699, 0.459, 0, 0.18, 1)
        let press = curve(t, 1.088, Self.home, 0.41, 0, 0.26, 1)
        let breathe = ramp(t, 0.805, 1.015) * (1 - lead)
        let dolly = 1 - curve(t, 0.025, 0.93, 0.12, 0.69, 0.32, 1)
        let s = 3.32 - 1.4 * settle + 0.55 * dolly + 0.038 * breathe
        let x = 640 - 389.76 * lead - 53 * s + 5.2 * breathe, y = 360 - 44 * press - 50 * s
        let edge = 754 + 427 * curve(t, 1.132, 1.775, 0.402, 0, 0.286, 0.776)

        let centre = P(x, y) + Cut.eyes[1].reduce(P.zero, +) * (s / 3)
        // very wide and very tall windows go deeper, until the eye is larger than they are
        let deep = 51.5 * max(1, size.width / k / 1600, size.height / k / 1024)
        let zoom = (1 - 0.022 * ramp(t, 4.14, 4.52)) * pow(deep, pow(track, 1.13))
        func pan(_ end: Double) -> Double {
            let u = min(1, track / end)
            return u * u * (3 - 2 * u)
        }
        c.translateBy(x: centre.x + (640 - centre.x) * pan(0.74), y: centre.y + (360 - centre.y) * pan(0.82))
        c.rotate(by: -2.8 * .pi / 180 * sin(track * .pi))
        c.scaleBy(x: zoom, y: zoom)
        c.translateBy(x: -centre.x, y: -centre.y)

        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: s, y: s)
        slide(c, t, (edge - x) / s)
        c.restoreGState()
        if t >= 1.97 && track < 0.67 {
            let tag = queue.sync { paint }
            tag?.draw(c, t)
        }
        return true
    }
}

/// Evaluate the two timing handles of a cubic Bézier at a given time.
private func curve(_ t: Double, _ a: Double, _ b: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
    if t <= a { return 0 }
    if t >= b { return 1 }
    func cubic(_ p: Double, _ v: Double, _ w: Double) -> Double {
        p * (3 * (1 - p) * ((1 - p) * v + p * w) + p * p)
    }
    let f = (t - a) / (b - a)
    var lo = 0.0, hi = 1.0
    for _ in 0..<21 {
        let mid = (lo + hi) / 2
        if cubic(mid, x1, x2) > f { hi = mid } else { lo = mid }
    }
    return cubic((lo + hi) / 2, y1, y2)
}

/// Both languages use the original English art. The pen paths give each pixel a time. All the edges and splashes come from the original alpha.
private final class Paint {
    typealias P = Cut.P
    private struct Segment {
        let start: P, delta: P, at: Double, duration: Double
    }
    private struct Pixel {
        let index: Int32, at: Float, opacity: UInt8
    }
    private struct Run {
        let x: Double, root: Double, bottom: Double, start: Double, end: Double, radius: Double
    }
    private static let runs = [
        Run(x: 868, root: 284, bottom: 361, start: 2.65, end: 3.39, radius: 5.8),
        Run(x: 1817, root: 271, bottom: 417, start: 3.135, end: 4.212, radius: 7.1),
        Run(x: 2003, root: 284, bottom: 443, start: 3.361, end: 4.413, radius: 8.4)
    ]
    private let image: CGImage, mask: CGContext
    private var wet = [Pixel]()

    private static func strokes() -> [Segment] {
        var segments = [Segment]()
        func stroke(_ start: Double, _ end: Double, _ path: [P]) {
            let steps = zip(path, path.dropFirst()).map { $1 - $0 }
            let seconds = (end - start) / steps.reduce(0) { $0 + hypot($1.x, $1.y) }
            var time = start
            for (point, step) in zip(path, steps) {
                let duration = seconds * hypot(step.x, step.y)
                segments.append(Segment(start: point, delta: step, at: time, duration: duration))
                time += duration
            }
        }
        stroke(1.973, 2.008, [P(49, 148), P(96, 188), P(150, 221)])
        stroke(2.008, 2.070, [P(232, 91), P(150, 213), P(51, 394)])
        stroke(
            2.070, 2.160,
            [
                P(277, 157), P(237, 173), P(195, 213), P(176, 259), P(184, 286), P(203, 297), P(230, 289), P(273, 255), P(303, 214),
                P(300, 182), P(289, 160), P(270, 156)
            ])
        stroke(2.16, 2.245, [P(344, 149), P(316, 217), P(308, 280), P(317, 291), P(342, 280), P(394, 244), P(421, 129)])
        stroke(2.297, 2.394, [P(552, 123), P(542, 293), P(607, 175), P(627, 269), P(702, 102)])
        stroke(
            2.394, 2.470,
            [
                P(758, 141), P(701, 178), P(672, 234), P(676, 259), P(689, 272), P(722, 263), P(759, 228), P(777, 178), P(770, 150),
                P(746, 140)
            ])
        stroke(2.47, 2.5, [P(813, 131), P(773, 284)])
        stroke(2.50, 2.56, [P(779, 131), P(848, 115), P(885, 117), P(898, 128), P(885, 154), P(804, 209), P(880, 254)])
        stroke(2.562, 2.591, [P(936, 105), P(866, 283)])
        stroke(2.591, 2.645, [P(1013, 119), P(896, 211), P(1015, 257)])
        stroke(2.681, 2.702, [P(1149, 118), P(1119, 286)])
        stroke(2.704, 2.724, [P(1229, 96), P(1197, 267)])
        stroke(2.725, 2.745, [P(1095, 230), P(1218, 182)])
        stroke(2.747, 2.789, [P(1341, 125), P(1251, 157), P(1232, 282), P(1334, 233)])
        stroke(2.79, 2.803, [P(1227, 217), P(1314, 187)])
        stroke(2.805, 2.831, [P(1357, 143), P(1343, 274)])
        stroke(2.833, 2.89, [P(1323, 141), P(1402, 116), P(1440, 121), P(1450, 139), P(1426, 167), P(1346, 207), P(1448, 258)])
        stroke(2.893, 2.946, [P(1570, 116), P(1478, 150), P(1461, 284), P(1579, 227)])
        stroke(2.947, 2.96, [P(1446, 216), P(1550, 179)])
        stroke(3.011, 3.097, [P(1654, 283), P(1686, 124), P(1751, 256), P(1794, 85)])
        stroke(
            3.098, 3.170,
            [
                P(1864, 124), P(1824, 150), P(1787, 203), P(1783, 238), P(1804, 258), P(1839, 244), P(1878, 209), P(1897, 158),
                P(1889, 129), P(1866, 121)
            ])
        stroke(3.17, 3.285, [P(1933, 103), P(1907, 265), P(1984, 153), P(2004, 271), P(2067, 123), P(2113, 38)])
        stroke(3.326, 3.34, [P(2081, 239), P(2086, 251)])
        return segments
    }

    private static func instant(_ p: P, _ near: [Segment]) -> Float {
        var best = Double.infinity, time = 0.0
        for s in near {
            let d = s.delta, q = p - s.start
            let u = min(1, max(0, (q.x * d.x + q.y * d.y) / (d.x * d.x + d.y * d.y)))
            let r = q - d * u, distance = r.x * r.x + r.y * r.y
            if distance < best {
                best = distance
                time = s.at + s.duration * u
            }
        }
        return Float(time + 0.000052 * sqrt(best))
    }

    init?() {
        let url = Bundle.main.url(forResource: "tag", withExtension: "png") ?? URL(fileURLWithPath: "content/tag.png")
        guard let source = CGDataProvider(url: url as CFURL),
            let image = CGImage(pngDataProviderSource: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
            image.width == 2172, image.height == 724, image.bitsPerPixel == 8,
            let data = image.dataProvider?.data, CFDataGetLength(data) >= image.height * image.bytesPerRow,
            let alpha = CFDataGetBytePtr(data),
            let mask = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        self.image = image
        self.mask = mask
        let paths = Self.strokes()
        // The pen score starts at row 136. Find nearby segments once per column.
        withExtendedLifetime(data) {
            for i in 0..<image.width {
                let x = Double(i)
                let near = paths.filter { s in
                    let a = s.start.x, b = a + s.delta.x
                    return x >= min(a, b) - 65 && x <= max(a, b) + 65
                }
                let root = Self.runs.first { abs(x - $0.x) < 19 }?.root ?? .infinity
                for j in 0..<image.height {
                    let opacity = alpha[j * image.bytesPerRow + i], y = Double(j - 136)
                    if opacity == 0 || y >= root { continue }
                    let index = Int32(j * mask.bytesPerRow + i)
                    wet.append(Pixel(index: index, at: Self.instant(P(x, y), near), opacity: opacity))
                }
            }
        }
    }

    private func cover(_ c: CGContext, _ alpha: CGImage) {
        c.saveGState()
        c.translateBy(x: 0, y: 724)
        c.scaleBy(x: 1, y: -1)
        let box = CGRect(x: 0, y: 0, width: 2172, height: 724)
        c.clip(to: box, mask: alpha)
        c.fill(box)
        c.restoreGState()
    }

    /// Carry the original bead at the tip of the growing column.
    private func drop(_ c: CGContext, _ run: Run, _ t: Double) {
        guard t > run.start else { return }
        let travel = curve(t, run.start, run.end, 0.419, 0.04, 0.345, 1)
        let length = (run.bottom - run.root) * travel
        let root = run.root + 136, bottom = run.bottom + 136
        let radius = run.radius * (0.69 + 0.31 * travel)
        if length > radius {
            c.saveGState()
            let height = travel >= 0.999 ? bottom + 7 - root : length - radius
            c.clip(to: CGRect(x: run.x - 19, y: root, width: 38, height: height))
            cover(c, image)
            c.restoreGState()
        }
        let size = radius * min(1, length / (radius * 1.5))
        guard travel < 0.999, size > 0.001 else { return }
        c.saveGState()
        c.clip(to: CGRect(x: run.x - 18, y: root, width: 36, height: length + 1))
        c.translateBy(x: run.x, y: root + length - size)
        c.scaleBy(x: size / run.radius, y: size / run.radius)
        c.translateBy(x: -run.x, y: -bottom + run.radius)
        cover(c, image)
        c.restoreGState()
    }

    func draw(_ c: CGContext, _ t: Double) {
        c.translateBy(x: 641, y: 490)
        c.scaleBy(x: 0.28, y: 0.28)
        c.translateBy(x: -1086, y: -330)
        c.setFillColor(Paper.white)
        if t >= 4.413 { return cover(c, image) }
        guard let pixels = mask.data?.assumingMemoryBound(to: UInt8.self) else { return }
        for p in wet {
            let a = min(1, max(0, (Float(t) - p.at + 0.002) * 180))
            pixels[Int(p.index)] = UInt8(Float(p.opacity) * a)
        }
        if let alpha = mask.makeImage() { cover(c, alpha) }
        for run in Self.runs { drop(c, run, t) }
    }
}

/// Shows the opening over the window. While the game is not ready the finished name waits with open eyes.
final class WhoeverView: NSView {
    var from = 0.0, ready = false, done: (() -> Void)?
    weak var load: LoadView?
    private let film = Whoever(.zero)
    private var now = 0.0, last: CFTimeInterval = 0, waited = 0.0, link: CADisplayLink?, keys: Any?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    func begin() {
        now = from
        film.prepare()
        wantsLayer = true
        link = displayLink(target: self, selector: #selector(next(_:)))
        link?.add(to: .main, forMode: .common)
        // any key goes on; what the menu bar understands stays with the menu bar
        keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            guard let self, !e.modifierFlags.contains(.command) else { return e }
            finish()
            return nil
        }
    }
    override func mouseDown(with e: NSEvent) { finish() }
    override func rightMouseDown(with e: NSEvent) { finish() }
    override func otherMouseDown(with e: NSEvent) { finish() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    func finish() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        if let keys { NSEvent.removeMonitor(keys) }
        removeFromSuperview()
        done?()
    }
    @objc private func next(_ l: CADisplayLink) {
        let t = l.targetTimestamp, dt = last == 0 ? 0 : min(0.1, t - last), was = last == 0 ? now - 0.001 : now
        last = t
        // just before the dive: is there a street to dive into?
        let gate = Whoever.dive - 0.02
        if !ready && now + dt >= gate {
            now = max(now, gate)
            let before = waited
            waited += dt
            // During a long hold LoadView asks for a redraw only as the work advances.
            if was == now && !(before <= 1 && waited > 1) { return }
        } else {
            now += dt
        }
        for q in Whoever.cues where q.at > was && q.at <= now { Whoever.heard?(q.name) }
        if now >= Whoever.end { return finish() }
        needsDisplay = true
    }
    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        film.size = bounds.size
        c.clear(bounds)
        film.draw(c, now)
        // a long wait says what it is about
        if !ready, waited > 1, let load {
            let k = max(0.5, min(bounds.height / 1080, bounds.width / 1728))
            c.scaleBy(x: k, y: k)
            load.work(c, bounds.height / k - (load.first ? 214 : 158), onInk: true)
        }
    }
}

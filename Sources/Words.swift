import CoreGraphics
import Foundation
import simd

/// Cut letters behind roofs and people. The cache holds the colours and coverage in one texture.
struct Words: Hashable {
    var lines: [String]
    /// Films set their own margins as fractions of the picture width.
    struct Placement: Hashable {
        var left = 0.044, top = 0.046, wide = 0.9125
    }
    var place: Placement?
    var far: Float = 60
    var people = false
    /// Films may choose a different key ink.
    var paper: Int?
    var dark: Float = 0

    var hasMark: Bool { lines.contains { Cut.Word.Mark(rawValue: $0.uppercased()) != nil } }

    func draw(_ c: CGContext, _ size: CGSize, inScene: Bool = false) {
        func tone(_ ink: CGColor) -> CGColor { inScene ? Paper.exposed(ink) : ink }
        let colour = tone(paper.map { Paper.rgb($0) } ?? Paper.white)
        let title = Cut.titleFrame(size)
        var x = title.minX, y = title.minY, width = title.width
        if let place {
            x = size.width * place.left
            y = size.width * place.top
            width = size.width * place.wide
        }
        guard width > 0 else { return }
        for (i, text) in lines.enumerated() {
            let word = Cut.word(text, wide: width)
            if word.path.isEmpty { continue }
            if i > 0 { y -= word.bounds.minY }
            if let mark = word.mark {
                // Both the paper and the mark sit at the same depth behind the roofs.
                let margin = word.height * 0.075
                c.setFillColor(tone(mark == .game ? Paper.white : Paper.ink))
                c.fill(CGRect(x: x, y: y, width: word.width, height: word.height).insetBy(dx: -margin, dy: -margin))
                word.draw(c, x, y, tone(mark == .game ? Paper.rose : Paper.white), corner: tone(Paper.ink))
            } else {
                word.draw(c, x, y, colour)
            }
            y += word.bounds.maxY + size.width * 0.0078
        }
    }
}

/// The left half of the page is set once. Metal draws the live portrait on the right.
struct Plate: Equatable {
    var far: Float?
    var head = V4(0.71, 0.2, 0.06, 0.15)
    var lines: [String], small: String?
    var chapter: String, note: String

    var key: String { ([chapter] + lines + [small ?? "", note, String(far == nil)]).joined(separator: "|") }

    func draw(_ c: CGContext, _ size: CGSize) {
        c.setFillColor(Paper.rose)
        c.fill(CGRect(origin: .zero, size: size))
        let scale = min(size.width / 1920, size.height / 1080)
        c.translateBy(x: size.width * 0.05, y: (size.height - 1080 * scale) / 2)
        c.scaleBy(x: scale, y: scale)
        let wide: CGFloat = far == nil ? 1630 : 736
        let font = Paper.bold(46)
        let notes = Paper.wrap(note, font, wide: wide)
        let bottom = 990 - CGFloat(max(0, notes.count - 1)) * 55
        let gap: CGFloat = 13
        // Use the full page when nobody is close enough for a portrait.
        let words = far == nil && lines.joined().count < 10 ? [lines.joined(separator: " ")] : lines
        let cut = words.map { Cut.word($0, 100, .large) }
        let room = bottom - 205 - 76 - CGFloat(cut.count - 1) * gap
        let scaleLimit = room / cut.reduce(0) { $0 + $1.bounds.height }
        let title = cut.map { $0.scaled(by: min(scaleLimit, wide / $0.width)) }
        // Let a single long French word sit lower than a two-line title.
        let spare = room - title.reduce(0) { $0 + $1.bounds.height }
        c.translateBy(x: 0, y: spare * (far == nil ? 0.5 : 0.36))

        let tag = Paper.line(chapter, Paper.bold(55), Paper.white)
        let end = Paper.width(tag) + 80
        let extra = small.map { Paper.width(Paper.line($0, Paper.plain(31), Paper.white)) + 35 } ?? 0
        let edge = min(wide, end + extra)
        c.setFillColor(Paper.ink)
        c.addPath(Paper.polygon([(0, 69), (edge, 69), (edge + 91 * Paper.angle, 160), (0, 160)]))
        c.fillPath()
        Paper.put(tag, c, 40, 132)
        if let small { Paper.text(small, c, end, 125, 31, Paper.white, wide: edge - end - 35) }

        var y: CGFloat = 205
        for line in title {
            line.draw(c, 0, y - line.bounds.minY, Paper.ink)
            y += line.bounds.height + gap
        }
        for (i, line) in notes.enumerated() {
            Paper.put(Paper.line(line, font, Paper.ink), c, 0, min(bottom, y + 66) + CGFloat(i) * 55)
        }
    }
}

extension Paper {
    // The white sheet needs more light than the 8-bit texture holds. PaperPass restores it before the camera response.
    static let exposure: Float = 2.42

    static func exposed(_ colour: CGColor) -> CGColor {
        func linear(_ v: Float) -> Float { v < 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let p = colour.components!
        let light = V3(linear(Float(p[0])), linear(Float(p[1])), linear(Float(p[2])))
        let want = simd_clamp(light, V3(repeating: 0.002), V3(repeating: 0.985))
        var c = want * 0.4
        for _ in 0..<80 {
            let f = simd_max(film(c * 4), V3(repeating: 1e-5)), q = want / f
            c *= V3(pow(q.x, 0.6), pow(q.y, 0.6), pow(q.z, 0.6))
            c = simd_clamp(c, V3(repeating: 1e-6), V3(repeating: 60))
        }
        c /= exposure
        return CGColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
    }
    static func film(_ c: V3) -> V3 {
        let A = simd_float3x3(V3(0.8425, 0.0423, 0.0424), V3(0.0784, 0.8785, 0.0784), V3(0.0792, 0.0792, 0.8791)),
            B = simd_float3x3(V3(1.1969, -0.0529, -0.0530), V3(-0.0980, 1.1519, -0.0980), V3(-0.0990, -0.0990, 1.1511)),
            lum = V3(0.2126, 0.7152, 0.0722), q = A * c
        func curve(_ v: Float) -> Float {
            let x = clampf((log2(max(v, 1e-10)) + 12.47393) / 16.5, 0, 1), x2 = x * x, x4 = x2 * x2
            let a = 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4
            return max(0, a - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232)
        }
        var x = V3(curve(q.x), curve(q.y), curve(q.z))
        let l = simd_dot(x, lum), sat: Float = 1.10 * 1.06
        x = V3(repeating: l) + (x - V3(repeating: l)) * sat
        x = V3(pow(max(x.x, 0), 1.75), pow(max(x.y, 0), 1.75), pow(max(x.z, 0), 1.75)) * 1.10
        x = simd_clamp(B * x, V3(repeating: 0), V3(repeating: 1))
        x = V3(pow(x.x, 2.2), pow(x.y, 2.2), pow(x.z, 2.2))
        let t = clampf((simd_dot(x, lum) - 0.02) / 0.43, 0, 1), s = t * t * (3 - 2 * t)
        return x * simd_mix(V3(0.965, 1, 1.055), V3(1.022, 1, 0.965), V3(repeating: s))
    }
}

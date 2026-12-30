import CoreText
import Foundation

/// White ink only. The backing and the relief are made by the front builder.
struct StreetInk {
    static let width = 4096, height = 2048
    static let districts = [5, 6, 7, 14]
    static let limit = 256 - districts.count
    static func uv(_ slot: Int, _ x: Float, _ y: Float) -> V2 {
        (V2(Float(slot % 16), Float(slot / 16)) + V2(x, y)) / 16
    }

    struct Report {
        var lines: [Int: [String]] = [:]
        var bad = 0, bytes = 0, drawMS = 0.0, waitMS = 0.0
    }
    var report = Report()
    var pixels: [UInt8]

    init(_ names: [String]) {
        let start = DispatchTime.now().uptimeNanoseconds
        pixels = [UInt8](repeating: 0, count: Self.width * Self.height)
        let font = CTFontCreateWithName("AvenirNextCondensed-Bold" as CFString, 64, nil)
        func line(_ text: String) -> CTLine {
            CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: text,
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
                    ]))
        }
        // Break at a space, keeping the two lines close in length.
        func split(_ text: String) -> [String] {
            if text.count <= 10 { return [text] }
            let spaces = text.indices.filter { text[$0] == " " }
            func cost(_ i: String.Index) -> Int {
                abs(2 * text.distance(from: text.startIndex, to: i) + 1 - text.count)
            }
            guard let i = spaces.min(by: { cost($0) < cost($1) }) else { return [text] }
            return [String(text[..<i]), String(text[text.index(after: i)...])]
        }
        pixels.withUnsafeMutableBytes { raw in
            let c = CGContext(
                data: raw.baseAddress, width: Self.width, height: Self.height, bitsPerComponent: 8,
                bytesPerRow: Self.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            c.setFillColor(gray: 1, alpha: 1)
            c.setShouldSmoothFonts(false)
            c.setAllowsFontSubpixelPositioning(true)
            func draw(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ angle: CGFloat = 0) {
                let l = line(text), b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
                guard b.width > 0, b.height > 0 else {
                    report.bad += 1
                    return
                }
                let sx = min(width / b.width, height / b.height)
                let sy = min(height / b.height, sx * 1.32)
                if !sx.isFinite || b.width * sx > width + 0.01 || b.height * sy > height + 0.01 || CTFontGetCapHeight(font) * sy < 13 {
                    report.bad += 1
                }
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.rotate(by: angle)
                c.scaleBy(x: sx, y: sy)
                c.textMatrix = .identity
                c.textPosition = CGPoint(x: -b.midX, y: -b.midY)
                CTLineDraw(l, c)
                c.restoreGState()
            }
            for i in names.indices where !names[i].isEmpty {
                guard i < Self.limit else {
                    report.bad += 1
                    continue
                }
                let lines = split(names[i].uppercased())
                report.lines[i] = lines
                let x = CGFloat(i % 16 * 256 + 128), y = CGFloat(Self.height - i / 16 * 128 - 64)
                if lines.count == 1 {
                    draw(lines[0], x, y, 228, 68)
                } else {
                    draw(lines[0], x, y + 26, 228, 44)
                    draw(lines[1], x, y - 26, 228, 44)
                }
            }
            for (i, district) in Self.districts.enumerated() {
                let letters = "\(district)e Arr", x = CGFloat((Self.limit + i) % 16 * 256 + 128)
                let narrow = letters.count > 6
                for (j, ch) in letters.enumerated() where ch != " " {
                    let a = (CGFloat(j) - CGFloat(letters.count - 1) / 2) * (narrow ? 0.090 : 0.105)
                    let y = narrow ? 65 + 380 * (cos(a) - 1) : 62 + 360 * (cos(a) - 1)
                    draw(String(ch), x + 260 * sin(a), y, narrow ? 21 : 26, narrow ? 52 : 55, -a)
                }
            }
            c.flush()
            // Allow for the chord of the six-piece arch in the cheaper model.
            for slot in Self.limit..<256 {
                let origin = (Self.height - 128) * Self.width + slot % 16 * 256
                for j in 0..<128 {
                    let y = 0.095 * (Double(j) + 0.5) / 128
                    for i in 0..<256 where raw[origin + j * Self.width + i] != 0 {
                        let x = ((Double(i) + 0.5) / 128 - 1) * 0.84
                        if y < 0.11 * x * x + 0.0022 || y > 0.094 { report.bad += 1 }
                    }
                }
            }
        }
        report.drawMS = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }
}

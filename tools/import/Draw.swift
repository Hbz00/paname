import Foundation
import CoreGraphics
import CoreText
import ImageIO

/// Pictures from above, north up.
final class Pic {
    let c: CGContext, lo: MM, s: Double, W: Int, H: Int
    init(_ lo: MM, _ hi: MM, _ width: Int, paper: Int = 0xffffff) {
        self.lo = lo
        s = Double(width) / Double(hi.x - lo.x)
        W = width
        H = Int(Double(hi.y - lo.y) * s)
        c = CGContext(
            data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(Pic.ink(paper))
        c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        c.setLineCap(.round)
        c.setLineJoin(.round)
    }
    static func ink(_ h: Int, _ al: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: al)
    }
    func at(_ p: MM) -> CGPoint { CGPoint(x: Double(p.x - lo.x) * s, y: Double(H) - Double(p.y - lo.y) * s) }
    func fill(_ rings: [[MM]], _ k: Int, _ al: CGFloat = 1) {
        c.beginPath()
        for r in rings where r.count > 2 {
            c.addLines(between: r.map(at))
            c.closePath()
        }
        c.setFillColor(Pic.ink(k, al))
        c.fillPath(using: .winding)
    }
    func tri(_ a: MM, _ b: MM, _ d: MM, _ k: Int) {
        c.beginPath()
        c.move(to: at(a))
        c.addLine(to: at(b))
        c.addLine(to: at(d))
        c.closePath()
        c.setFillColor(Pic.ink(k))
        c.setStrokeColor(Pic.ink(k))
        c.setLineWidth(0.4)
        c.drawPath(using: .fillStroke)
    }
    func line(_ p: [MM], _ k: Int, _ w: CGFloat, closed: Bool = false, _ al: CGFloat = 1) {
        if p.count < 2 { return }
        c.setStrokeColor(Pic.ink(k, al))
        c.setLineWidth(w)
        c.beginPath()
        c.addLines(between: p.map(at))
        if closed { c.closePath() }
        c.strokePath()
    }
    func dot(_ p: MM, _ r: Double, _ k: Int, _ al: CGFloat = 1) {
        let q = at(p)
        c.setFillColor(Pic.ink(k, al))
        c.fillEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
    }
    func text(_ t: String, _ p: MM, _ size: CGFloat, _ k: Int) {
        let f = CTFontCreateWithName("Helvetica" as CFString, size, nil),
            a = NSAttributedString(
                string: t,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): f,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): Pic.ink(k)
                ])
        c.textPosition = at(p)
        CTLineDraw(CTLineCreateWithAttributedString(a), c)
    }
    /// numbers in metres along the edges
    func scale(_ step: Int, _ k: Int = 0x202020) {
        var x = (lo.x / step) * step
        while Double(x - lo.x) * s < Double(W) {
            if x >= lo.x {
                line([MM(x, lo.y), MM(x, lo.y + Int(8 / s))], k, 1)
                text("x\(x / 1000)", MM(x + Int(3 / s), lo.y + Int(14 / s)), 11, k)
            }
            x += step
        }
        var y = (lo.y / step) * step
        while Double(y - lo.y) * s < Double(H) {
            if y >= lo.y {
                line([MM(lo.x, y), MM(lo.x + Int(8 / s), y)], k, 1)
                text("z\(y / 1000)", MM(lo.x + Int(10 / s), y + Int(4 / s)), 11, k)
            }
            y += step
        }
    }
    func save(_ path: String) {
        let u = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, c.makeImage()!, nil)
        CGImageDestinationFinalize(d)
    }
    static let inks: [Ground: Int] = [
        .road: 0x6c727c, .walk: 0xd6d3cc, .yard: 0xc9d8b8, .lawn: 0x8fc27a, .sand: 0xe6d3a3, .setts: 0xb9a7c9, .stairs: 0xe0604a,
        .water: 0x7fb2d9, .quay: 0xe3d6a6, .open: 0xbfe0ea, .house: 0xdcb48c, .square: 0xc6a75e, .isle: 0xf2e27a, .mixed: 0xa99fcb,
        .cross: 0xf4f4f4, .none: 0xffffff,
        .hedge: 0x39713c, .flowerBed: 0xd46786, .sport: 0xc78362, .cemetery: 0xb2bcac, .gardenSteps: 0xce8c54
    ]
}

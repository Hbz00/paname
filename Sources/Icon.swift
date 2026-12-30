import AppKit
import CoreGraphics

/// The P takes more of the tile at Finder’s smallest sizes.
enum Icon {
    static func draw(_ px: Int) -> CGImage {
        tex(px, px, alpha: true) { c in
            let small = px <= 64
            let side = CGFloat(px) / 32
            c.scaleBy(x: side, y: side)
            let inset: CGFloat = small ? 1 : 3.125
            let tile = CGRect(x: 0, y: 0, width: 32, height: 32).insetBy(dx: inset, dy: inset)
            c.addPath(CGPath(roundedRect: tile, cornerWidth: 5.8, cornerHeight: 5.8, transform: nil))
            c.clip()
            c.setFillColor(Paper.white)
            c.fill(tile)
            let h: CGFloat = small ? 24 : 18
            c.translateBy(x: 16 - h * 0.29, y: 16 - h / 2)
            c.scaleBy(x: h / 100, y: h / 100)
            c.setFillColor(Paper.rose)
            c.addPath(Cut.initial)
            c.fillPath(using: .evenOdd)
        }
    }
    static func write(_ dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for p in [16, 32, 128, 256, 512] {
            for k in [1, 2] {
                let rep = NSBitmapImageRep(cgImage: draw(p * k))
                try? rep.representation(using: .png, properties: [:])?.write(
                    to: URL(fileURLWithPath: "\(dir)/icon_\(p)x\(p)\(k == 2 ? "@2x" : "").png"))
            }
        }
    }
}

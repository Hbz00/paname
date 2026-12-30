import AppKit

func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

/// a drawn picture. It is drawn into memory of our own that goes back to the system with the picture: the memory CoreGraphics takes by itself was never given back
func tex(_ w: Int, _ h: Int, alpha: Bool = false, _ draw: (CGContext) -> Void) -> CGImage {
    let info = CGBitmapInfo(rawValue: alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue),
        space = GPU.need(CGColorSpace(name: CGColorSpace.sRGB)), n = w * h * 4
    guard let px = mmap(nil, n, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0), px != MAP_FAILED else { Startup.fail(.resources) }
    do {
        let c = GPU.need(
            CGContext(data: px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info.rawValue))
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)  // y down
        draw(c)
        c.flush()
    }
    return GPU.need(
        CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: info,
            provider: GPU.need(
                CGDataProvider(
                    dataInfo: nil, data: px, size: n, releaseData: { _, p, n in munmap(UnsafeMutableRawPointer(mutating: p), n) })),
            decode: nil,
            shouldInterpolate: true, intent: .defaultIntent))
}
extension CGContext {
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) {
        setFillColor(c)
        fill(CGRect(x: x, y: y, width: w, height: h))
    }
    func ell(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) {
        setFillColor(c)
        fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }
    func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ w: CGFloat, _ c: CGColor) {
        setStrokeColor(c)
        setLineWidth(w)
        strokeLineSegments(between: [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1)])
    }
    func text(
        _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: CGColor, font: String = "Futura-Medium", center: Bool = true,
        maxW: CGFloat = 9999
    ) {
        var f = NSFont(name: font, size: size) ?? NSFont.boldSystemFont(ofSize: size)
        var str = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(cgColor: c) ?? .white])
        var w = str.size().width
        if w > maxW {
            f = NSFont(descriptor: f.fontDescriptor, size: size * maxW / w) ?? f
            str = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(cgColor: c) ?? .white])
            w = str.size().width
        }
        let line = CTLineCreateWithAttributedString(str)
        saveGState()
        translateBy(x: center ? x - w / 2 : x, y: y)
        scaleBy(x: 1, y: -1)
        textPosition = .zero
        CTLineDraw(line, self)
        restoreGState()
    }
    func noise(_ w: Int, _ h: Int, _ n: Int, _ rng: inout RNG, _ size: ClosedRange<Float>, _ cols: [CGColor]) {
        for _ in 0..<n {
            let s = CGFloat(rng.r(size.lowerBound, size.upperBound))
            r(CGFloat(rng.f()) * CGFloat(w), CGFloat(rng.f()) * CGFloat(h), s, s, rng.pick(cols))
        }
    }
}

final class Textures {
    var rng = RNG(7)
    /// Facade seen from afar: 4 x 4 bays drawn over the real wall texture. Mode 0 colour, 1 lit rooms, 2 height (red) and roughness (green).
    /// Window proportions match the modelled bays in Facades.swift.
    func facade(_ st: Int, _ wall: CGImage?, _ mode: Int) -> CGImage {
        let S: CGFloat = 1024, B: CGFloat = 256, k = Kit.style[st]
        var r = RNG(UInt64(40 + st))
        return tex(1024, 1024) { c in
            if mode == 0 {
                if let w = wall {
                    let t = 1 / (0.3125 as CGFloat) / 2.75 * B
                    var y: CGFloat = 0
                    while y < S {
                        var x: CGFloat = 0
                        while x < S {
                            c.draw(w, in: CGRect(x: x, y: y, width: t, height: t))
                            x += t
                        }
                        y += t
                    }
                }
            } else {
                c.r(0, 0, S, S, mode == 1 ? col(0, 0, 0) : col(0.6, 0.43, 0.5))
            }
            for j in 0..<4 {
                for i in 0..<4 {
                    let px = B / 2.75, py = B / CGFloat(k.fh), w = CGFloat(k.ow) * px, h = CGFloat(k.oh) * py,
                        x = CGFloat(i) * B + (B - w) / 2, y = CGFloat(j + 1) * B - CGFloat(k.sill + k.oh) * py, on = r.chance(0.44),
                        warm = r.f()
                    switch mode {
                    case 0:
                        if st == 0 {
                            c.r(x - 17, y - 16, w + 34, h + 20, col(1, 1, 1, 0.16))
                            c.r(x - 24, y - 30, w + 48, 13, col(1, 1, 1, 0.22))
                            c.r(x - 24, y - 17, w + 48, 5, col(0, 0, 0, 0.34))
                            c.r(x - 20, y + h, w + 40, 7, col(1, 1, 1, 0.2))
                            c.r(x - 20, y + h + 7, w + 40, 4, col(0, 0, 0, 0.3))
                        } else {
                            let sc = Kit.shutter[(j * 4 + i) % 4 == 0 ? 1 : 0]
                            for sx in [x - w * 0.52 - 4, x + w + 4] {
                                c.r(
                                    sx, y, w * 0.52, h,
                                    CGColor(
                                        colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!,
                                        components: [CGFloat(sc.x), CGFloat(sc.y), CGFloat(sc.z), 1])!)
                                c.r(sx + w * 0.52, y + 5, 4, h, col(0, 0, 0, 0.35))
                            }
                            c.r(x - 5, y + h, w + 10, 6, col(1, 1, 1, 0.2))
                        }
                        c.r(x, y, w, h, col(0.80, 0.79, 0.76))
                        let
                            g = CGGradient(
                                colorsSpace: nil, colors: [col(0.05, 0.06, 0.07), col(0.17, 0.18, 0.19)] as CFArray, locations: [0, 1])!,
                            pw = (w - 20) / 2
                        for q in 0..<2 {
                            c.saveGState()
                            c.clip(to: CGRect(x: x + 6 + CGFloat(q) * (pw + 8), y: y + 6, width: pw, height: h - 12))
                            c.drawLinearGradient(g, start: CGPoint(x: 0, y: y), end: CGPoint(x: 0, y: y + h), options: [])
                            c.restoreGState()
                        }
                        c.r(x + 6, y + h * 0.33, w - 12, 3, col(0.80, 0.79, 0.76))
                        c.r(x + 6, y + h * 0.66, w - 12, 3, col(0.80, 0.79, 0.76))
                        c.r(x, y, w, 12, col(0, 0, 0, 0.55))
                        c.r(x, y, 6, h, col(0, 0, 0, 0.35))
                        let ry = y + h - 54
                        c.r(x - 3, ry, w + 6, 3, col(0.05, 0.05, 0.05))
                        var xx = x
                        while xx < x + w {
                            c.r(xx, ry, 2, 54, col(0.05, 0.05, 0.05, 0.9))
                            xx += 9
                        }
                        c.r(CGFloat(i) * B, CGFloat(j + 1) * B - 9, B, 7, col(1, 1, 1, 0.18))
                        c.r(CGFloat(i) * B, CGFloat(j + 1) * B - 2, B, 3, col(0, 0, 0, 0.22))
                    case 1:
                        if on {
                            c.r(x + 6, y + 6, w - 12, h - 12, col(1, 0.60 + CGFloat(warm) * 0.15, 0.30 + CGFloat(warm) * 0.2))
                            c.r(x + 6, y + 6, w * 0.2, h - 12, col(0.55, 0.30, 0.14))
                            c.r(x + w * 0.8 - 6, y + 6, w * 0.2, h - 12, col(0.55, 0.30, 0.14))
                            c.r(x + w / 2 - 4, y, 8, h, col(0.02, 0.01, 0.01))
                        }
                    default:
                        if st == 0 { c.r(x - 20, y - 22, w + 40, h + 30, col(0.72, 0.43, 0)) }
                        c.r(x, y, w, h, col(0.12, 0.05, 0))
                    }
                }
            }
        }
    }

    /// ground floors seen from afar: left half a shop front (painted timber takes the vertex colour), right half a carriage door
    func street(_ mode: Int) -> CGImage {
        tex(1024, 512) { c in
            let g: (CGFloat) -> CGColor = { col($0, $0, $0) }
            c.r(0, 0, 1024, 512, mode == 0 ? g(0.86) : (mode == 1 ? g(0) : col(0.6, 0.45, 0)))
            if mode == 0 {
                for x in [CGFloat(0), 512] {
                    c.r(x, 0, 24, 512, g(0.93))
                    c.r(x + 488, 0, 24, 512, g(0.93))
                }
                c.r(24, 0, 464, 84, g(0.97))
                c.r(24, 82, 464, 7, g(0.45))
                c.r(24, 440, 464, 72, g(0.72))
                for i in 0..<4 { c.r(38 + CGFloat(i) * 114, 452, 96, 48, g(0.88)) }
            }
            func pane(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                switch mode {
                case 0: c.r(x, y, w, h, g(0.10))
                case 1:
                    let q = CGGradient(
                        colorsSpace: nil, colors: [col(1, 0.74, 0.46), col(0.62, 0.40, 0.22)] as CFArray, locations: [0, 1])!
                    c.saveGState()
                    c.clip(to: CGRect(x: x, y: y, width: w, height: h))
                    c.drawLinearGradient(q, start: CGPoint(x: 0, y: y), end: CGPoint(x: 0, y: y + h), options: [])
                    c.restoreGState()
                default: c.r(x, y, w, h, col(0.15, 0.05, 0))
                }
            }
            pane(40, 96, 160, 338)
            pane(312, 96, 160, 338)
            pane(214, 96, 84, 60)
            pane(220, 166, 72, 330)
            if mode == 0 {
                c.r(640, 60, 256, 452, g(0.62))
                c.ell(640, 0, 256, 160, g(0.62))
                let d = col(0.10, 0.24, 0.20)
                c.r(660, 100, 216, 412, d)
                c.ell(660, 20, 216, 180, d)
                c.r(766, 60, 5, 452, col(0.02, 0.05, 0.04))
                for x in [CGFloat(676), 784] {
                    for y in [CGFloat(130), 260, 390] {
                        c.r(x, y, 76, 100, col(0.13, 0.30, 0.25))
                        c.r(x + 8, y + 8, 60, 84, d)
                    }
                }
                for y in stride(from: CGFloat(60), to: 512, by: 64) {
                    c.r(536, y, 96, 3, g(0.55))
                    c.r(904, y, 96, 3, g(0.55))
                }
            } else if mode == 2 {
                c.r(660, 100, 216, 412, col(0.35, 0.25, 0))
                c.ell(660, 20, 216, 180, col(0.35, 0.25, 0))
            }
        }
    }

    static let shops: [(String, CGColor, CGColor)] = [
        (ShopWords.text("paint0"), col(0.42, 0.22, 0.12), col(0.98, 0.87, 0.6)),
        (ShopWords.text("paint1"), col(0.5, 0.08, 0.1), col(1, 0.9, 0.7)),
        (ShopWords.text("paint2"), col(0.1, 0.24, 0.4), col(1, 0.93, 0.7)),
        (ShopWords.text("paint3"), col(0.09, 0.28, 0.2), col(0.95, 0.85, 0.55)),
        (ShopWords.text("paint4"), col(0.92, 0.94, 0.92), col(0.05, 0.55, 0.3)),
        (ShopWords.text("paint5"), col(0.6, 0.1, 0.1), col(1, 1, 1)),
        (ShopWords.text("paint6"), col(0.3, 0.42, 0.3), col(1, 0.85, 0.88)),
        (ShopWords.text("paint7"), col(0.13, 0.13, 0.15), col(0.95, 0.78, 0.4)),
        (ShopWords.text("paint8"), col(0.33, 0.06, 0.14), col(0.95, 0.85, 0.65)),
        (ShopWords.text("paint9"), col(0.75, 0.75, 0.78), col(0.15, 0.15, 0.2)),
        (ShopWords.text("paint10"), col(0.12, 0.3, 0.45), col(1, 1, 1)),
        (ShopWords.text("paint11"), col(0.2, 0.17, 0.12), col(0.85, 0.72, 0.4)),
        (ShopWords.text("paint12"), col(0.15, 0.38, 0.22), col(1, 0.95, 0.8)),
        (ShopWords.text("paint13"), col(0.93, 0.9, 0.85), col(0.1, 0.1, 0.1)),
        (ShopWords.text("paint14"), col(0.85, 0.45, 0.12), col(0.1, 0.08, 0.1)),
        (ShopWords.text("paint15"), col(0.1, 0.1, 0.22), col(1, 0.8, 0.3)),
        ("", col(0.86, 0.83, 0.77), col(0.1, 0.25, 0.2)), ("", col(0.86, 0.83, 0.77), col(0.32, 0.1, 0.1)),
        ("", col(0.86, 0.83, 0.77), col(0.12, 0.16, 0.3)), ("", col(0.86, 0.83, 0.77), col(0.22, 0.15, 0.1))
    ]

    /// leaded glass seen from outside: 0 dark panes, 1 the same lit from within, 2 every pane at its own tilt
    func vitrail(_ mode: Int) -> CGImage {
        tex(512, 512) { c in
            var r = RNG(77)
            let n = 14, s = CGFloat(512) / CGFloat(n)
            var jit: [CGPoint] = []
            for y in 0...n {
                for x in 0...n {
                    let e = x % n == 0 || y % n == 0
                    jit.append(
                        CGPoint(x: CGFloat(x) * s + (e ? 0 : CGFloat(r.r(-9, 9))), y: CGFloat(y) * s + (e ? 0 : CGFloat(r.r(-9, 9)))))
                }
            }
            c.r(0, 0, 512, 512, col(0.03, 0.03, 0.035))
            let hue: [V3] = [
                V3(0.05, 0.13, 0.55), V3(0.05, 0.13, 0.55), V3(0.07, 0.22, 0.62), V3(0.62, 0.05, 0.06), V3(0.70, 0.42, 0.06),
                V3(0.06, 0.36, 0.20), V3(0.60, 0.56, 0.45)
            ]
            for y in 0..<n {
                for x in 0..<n {
                    let q = [jit[y * (n + 1) + x], jit[y * (n + 1) + x + 1], jit[(y + 1) * (n + 1) + x + 1], jit[(y + 1) * (n + 1) + x]]
                    let cut = r.chance(0.35)
                    for h in 0..<(cut ? 2 : 1) {
                        let k = cut ? (h == 0 ? [q[0], q[1], q[2]] : [q[0], q[2], q[3]]) : q
                        let v = r.pick(hue), l = r.r(0.7, 1.25), ang = r.r(0, 6.28)
                        c.saveGState()
                        c.beginPath()
                        c.addLines(between: k)
                        c.closePath()
                        if mode == 2 {
                            c.clip()
                            let mid = CGPoint(x: (q[0].x + q[2].x) / 2, y: (q[0].y + q[2].y) / 2), dx = CGFloat(cos(ang)) * s * 0.8,
                                dy = CGFloat(sin(ang)) * s * 0.8, lo = CGFloat(0.5 - 0.16 * l), hi = CGFloat(0.5 + 0.16 * l)
                            let g = CGGradient(
                                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [col(lo, lo, lo), col(hi, hi, hi)] as CFArray,
                                locations: [0, 1])!
                            c.drawLinearGradient(
                                g, start: CGPoint(x: mid.x - dx, y: mid.y - dy), end: CGPoint(x: mid.x + dx, y: mid.y + dy),
                                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                        } else {
                            let o = mode == 0 ? (v * 0.28 + V3(0.09, 0.10, 0.12)) * l : v * l * 1.2
                            c.setFillColor(col(CGFloat(o.x), CGFloat(o.y), CGFloat(o.z)))
                            c.fillPath()
                        }
                        c.restoreGState()
                        c.beginPath()
                        c.addLines(between: k)
                        c.closePath()
                        c.setLineWidth(5)
                        c.setStrokeColor(mode == 2 ? col(0.75, 0.75, 0.75) : (mode == 0 ? col(0.13, 0.13, 0.14) : col(0, 0, 0)))
                        c.strokePath()
                    }
                }
            }
        }
    }
    /// wrought iron, two repeats across
    func railing() -> CGImage {
        tex(1024, 512, alpha: true) { c in
            c.clear(CGRect(x: 0, y: 0, width: 1024, height: 512))
            let k = col(0.16, 0.16, 0.17)
            c.r(0, 0, 1024, 34, k)
            c.r(0, 470, 1024, 26, k)
            c.r(0, 84, 1024, 14, k)
            c.setStrokeColor(k)
            for i in 0..<8 {
                let x = CGFloat(i) * 128
                c.r(x, 0, 15, 496, k)
                c.setLineWidth(12)
                for (y, s) in [(CGFloat(196), CGFloat(1)), (372, -1)] {
                    c.strokeEllipse(in: CGRect(x: x + 30, y: y - 50, width: 82, height: 100))
                    c.setLineWidth(9)
                    c.strokeEllipse(in: CGRect(x: x + 52, y: y - 24, width: 38, height: 48))
                    c.setLineWidth(12)
                    c.ell(x + 61, y + s * 62 - 10, 20, 20, k)
                }
                c.ell(x + 56, 272, 30, 30, k)
                c.ell(x - 3, 40, 21, 34, k)
                c.strokeEllipse(in: CGRect(x: x + 46, y: 40, width: 50, height: 38))
            }
        }
    }
    /// names over the shops, 4 x 4
    func signSheet(_ lit: Bool) -> CGImage {
        tex(2048, 1024) { c in
            for i in 0..<16 {
                let s = Textures.shops[i], x = CGFloat(i % 4) * 512, y = CGFloat(i / 4) * 256,
                    face = ["Didot-Bold", "Futura-Bold", "Baskerville-Bold", "AvenirNextCondensed-Heavy"][i % 4]
                c.r(x, y, 512, 256, lit ? col(0, 0, 0) : s.1)
                if !lit {
                    c.setStrokeColor(s.2.copy(alpha: 0.55)!)
                    c.setLineWidth(5)
                    c.stroke(CGRect(x: x + 16, y: y + 42, width: 480, height: 172))
                    c.text(s.0, x + 260, y + 168, 104, col(0, 0, 0, 0.35), font: face, maxW: 420)
                }
                c.text(s.0, x + 256, y + 164, 104, s.2, font: face, maxW: 420)
            }
        }
    }
    /// police lettering, number plates, taxi and bus signs
    func carSheet() -> CGImage {
        tex(1024, 512) { c in
            c.r(0, 0, 1024, 512, col(0.95, 0.95, 0.95))
            c.text("POLICE", 256, 205, 150, col(0.05, 0.13, 0.42), font: "HelveticaNeue-CondensedBlack", maxW: 480)
            c.r(512, 0, 512, 256, col(0.96, 0.96, 0.96))
            c.r(512, 0, 60, 256, col(0.05, 0.2, 0.65))
            c.r(964, 0, 60, 256, col(0.05, 0.2, 0.65))
            c.text("PN-075-OU", 768, 170, 120, col(0.05, 0.05, 0.05), font: "HelveticaNeue-CondensedBold", maxW: 370)
            c.r(0, 256, 512, 256, col(0.98, 0.98, 0.96))
            c.text("TAXI", 256, 420, 90, col(0.1, 0.1, 0.1), font: "HelveticaNeue-CondensedBlack", maxW: 470)
            c.r(512, 256, 512, 256, col(0.05, 0.05, 0.06))
            c.text("97 PORTE SAINT-AUBIN", 768, 415, 80, col(1, 0.7, 0.2), font: "Menlo-Bold", maxW: 480)
        }
    }
    /// white shapes painted on the road, 4 x 2: straight on, left, right, straight or right, bicycle, two chevrons, LIVRAISON, BUS
    func roadSigns() -> CGImage {
        tex(2048, 1024, alpha: true) { c in
            c.clear(CGRect(x: 0, y: 0, width: 2048, height: 1024))
            let w = col(0.93, 0.93, 0.90)
            c.setFillColor(col(0.93, 0.93, 0.90, 0.004))
            c.fill(CGRect(x: 0, y: 0, width: 2048, height: 1024))
            func at(_ i: Int, _ f: () -> Void) {
                c.saveGState()
                c.translateBy(x: CGFloat(i % 4) * 512, y: CGFloat(i / 4) * 512)
                f()
                c.restoreGState()
            }
            func poly(_ p: [(CGFloat, CGFloat)]) {
                c.beginPath()
                c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
                c.closePath()
                c.setFillColor(w)
                c.fillPath()
            }
            func hook(_ s: CGFloat) {
                func X(_ x: CGFloat) -> CGFloat { 256 + (x - 256) * s }
                c.beginPath()
                c.move(to: CGPoint(x: X(226), y: 330))
                c.addLine(to: CGPoint(x: X(226), y: 250))
                c.addQuadCurve(to: CGPoint(x: X(350), y: 128), control: CGPoint(x: X(226), y: 128))
                c.addLine(to: CGPoint(x: X(350), y: 182))
                c.addQuadCurve(to: CGPoint(x: X(286), y: 250), control: CGPoint(x: X(286), y: 182))
                c.addLine(to: CGPoint(x: X(286), y: 330))
                c.closePath()
                c.setFillColor(w)
                c.fillPath()
                poly([(X(340), 80), (X(470), 155), (X(340), 230)])
            }
            at(0) { poly([(226, 500), (226, 190), (150, 190), (256, 12), (362, 190), (286, 190), (286, 500)]) }
            at(1) {
                c.r(226, 300, 60, 200, w)
                hook(-1)
            }
            at(2) {
                c.r(226, 300, 60, 200, w)
                hook(1)
            }
            at(3) {
                poly([(196, 500), (196, 180), (130, 180), (222, 12), (314, 180), (248, 180), (248, 500)])
                c.r(240, 300, 80, 46, w)
                poly([(312, 240), (430, 323), (312, 406)])
            }
            at(4) {
                c.setStrokeColor(w)
                c.setLineWidth(26)
                for x in [CGFloat(128), 384] { c.strokeEllipse(in: CGRect(x: x - 84, y: 236, width: 168, height: 168)) }
                c.setLineCap(.round)
                c.setLineJoin(.round)
                c.beginPath()
                c.addLines(between: [
                    CGPoint(x: 128, y: 320), CGPoint(x: 190, y: 190), CGPoint(x: 330, y: 190), CGPoint(x: 236, y: 320),
                    CGPoint(x: 128, y: 320)
                ])
                c.strokePath()
                c.beginPath()
                c.addLines(between: [CGPoint(x: 236, y: 320), CGPoint(x: 176, y: 150)])
                c.strokePath()
                c.beginPath()
                c.addLines(between: [CGPoint(x: 384, y: 320), CGPoint(x: 318, y: 120), CGPoint(x: 372, y: 112)])
                c.strokePath()
                c.line(140, 146, 214, 146, 28, w)
            }
            at(5) {
                for y in [CGFloat(60), 270] {
                    poly([(256, y), (430, y + 130), (430, y + 200), (256, y + 76), (82, y + 200), (82, y + 130)])
                }
            }
            at(6) { c.text("LIVRAISON", 256, 330, 170, w, font: "HelveticaNeue-CondensedBold", maxW: 490) }
            at(7) { c.text("BUS", 256, 430, 330, w, font: "HelveticaNeue-CondensedBold", maxW: 440) }
        }
    }
    /// flat things lying on the ground, 4 x 4: fallen leaves, cigarette ends, tickets, drips
    func stains() -> CGImage {
        var r = RNG(515)
        return tex(1024, 1024, alpha: true) { c in
            c.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            func at(_ i: Int, _ f: () -> Void) {
                c.saveGState()
                c.translateBy(x: CGFloat(i % 4) * 256 + 128, y: CGFloat(i / 4) * 256 + 128)
                f()
                c.restoreGState()
            }
            for k in 0..<8 {
                at(k) {  // plane leaves, green gold to brown, with ribs, holes and a stalk
                    let hue =
                        [
                            (0.52, 0.42, 0.13), (0.44, 0.27, 0.10), (0.60, 0.47, 0.16), (0.33, 0.20, 0.09), (0.41, 0.40, 0.14),
                            (0.50, 0.33, 0.11), (0.29, 0.19, 0.10), (0.56, 0.36, 0.12)
                        ][k] as (CGFloat, CGFloat, CGFloat)
                    c.rotate(by: CGFloat(r.r(-0.3, 0.3)))
                    let
                        tips: [(CGFloat, CGFloat)] = [
                            (-2.05, 0.56), (-1.18, 0.86), (-0.52, 0.94), (0, 1.0), (0.55, 0.92), (1.20, 0.84), (2.10, 0.54)
                        ],
                        S: CGFloat = 112
                    var pts: [CGPoint] = []
                    for (n, t) in tips.enumerated() {
                        let a = t.0 + CGFloat(r.r(-0.07, 0.07)), l = t.1 * S * CGFloat(r.r(0.90, 1.05))
                        for (da, dl) in [(-0.21, 0.66), (-0.13, 0.80), (-0.10, 0.74), (0, 1), (0.10, 0.74), (0.13, 0.80), (0.21, 0.66)]
                            as [(CGFloat, CGFloat)]
                        { pts.append(CGPoint(x: sin(a + da) * l * dl, y: -cos(a + da) * l * dl)) }
                        if n < 6 {
                            let b = (t.0 + tips[n + 1].0) / 2
                            pts.append(CGPoint(x: sin(b) * S * 0.44, y: -cos(b) * S * 0.44))
                        }
                    }
                    pts.append(CGPoint(x: 0, y: 20))
                    c.beginPath()
                    c.addLines(between: pts)
                    c.closePath()
                    c.saveGState()
                    c.clip()
                    c.setFillColor(col(hue.0, hue.1, hue.2))
                    c.fill(CGRect(x: -128, y: -128, width: 256, height: 256))
                    for _ in 0..<70 {
                        let s = CGFloat(r.r(3, 22)), q = r.chance(0.6)
                        c.ell(
                            CGFloat(r.r(-110, 100)), CGFloat(r.r(-110, 100)), s, s * CGFloat(r.r(0.5, 1.4)),
                            q
                                ? col(hue.0 * 0.45, hue.1 * 0.40, hue.2 * 0.5, 0.20)
                                : col(min(1, hue.0 * 1.35), min(1, hue.1 * 1.35), hue.2 * 1.2, 0.22))
                    }
                    for (a, l) in tips {
                        c.line(0, 12, sin(a) * l * S * 0.93, -cos(a) * l * S * 0.93, 3.4, col(hue.0 * 1.3, hue.1 * 1.25, hue.2 * 1.4, 0.85))
                        for q in 1..<5 {
                            let f = CGFloat(q) / 5.5, x = sin(a) * l * S * f, y = -cos(a) * l * S * f
                            for sd in [CGFloat(-1), 1] {
                                c.line(
                                    x, y, x + sin(a + sd * 0.75) * 22 * (1.15 - f), y - cos(a + sd * 0.75) * 22 * (1.15 - f), 1.5,
                                    col(hue.0 * 1.2, hue.1 * 1.2, hue.2 * 1.3, 0.6))
                            }
                        }
                    }
                    c.restoreGState()
                    c.line(0, 14, CGFloat(r.r(-18, 18)), 104, 4.5, col(0.40, 0.27, 0.12))
                }
            }
            at(8) {
                c.r(-100, -14, 142, 28, col(0.88, 0.87, 0.83))
                c.r(42, -14, 58, 28, col(0.78, 0.50, 0.20))
                c.r(-108, -13, 14, 26, col(0.12, 0.11, 0.10))
                for _ in 0..<12 { c.ell(CGFloat(r.r(44, 94)), CGFloat(r.r(-12, 8)), 4, 3, col(0.62, 0.36, 0.12)) }
                c.r(-100, 6, 200, 8, col(0, 0, 0, 0.18))
            }
            at(9) {
                c.r(-70, -110, 140, 220, col(0.90, 0.89, 0.85))
                for k in 0..<13 { c.r(-56, -90 + CGFloat(k) * 15, CGFloat(r.r(40, 112)), 4, col(0.25, 0.25, 0.27, 0.8)) }
                c.line(-70, 20, 70, -6, 3, col(0.6, 0.6, 0.57))
            }
            at(10) {
                c.r(-62, -30, 124, 60, col(0.82, 0.62, 0.78))
                c.r(-62, -4, 124, 9, col(0.35, 0.24, 0.20))
                c.text("M", -40, 20, 30, col(0.2, 0.2, 0.25))
            }
            for k in 11..<16 {
                at(k) {
                    for q in 0..<(k < 13 ? 26 : 9) {
                        let a = CGFloat(r.r(0, 6.283)), d = CGFloat(r.f() * r.f()) * 100,
                            s = CGFloat(k < 13 ? r.r(4, 16) : r.r(18, 64)) * (1 - d / 180)
                        c.ell(
                            cos(a) * d - s / 2, sin(a) * d - s / 2, s, s * CGFloat(r.r(0.7, 1.2)),
                            col(0.05, 0.045, 0.04, k < 13 ? 0.75 : 0.30))
                        _ = q
                    }
                }
            }
        }
    }
    /// four event posters side by side
    func posters() -> CGImage {
        var g = RNG(88)
        return tex(2048, 1024) { c in
            let paper = col(0.93, 0.90, 0.83)
            func poly(_ p: [(CGFloat, CGFloat)], _ k: CGColor) {
                c.beginPath()
                c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
                c.closePath()
                c.setFillColor(k)
                c.fillPath()
            }
            func fade(_ a: CGColor, _ b: CGColor) {
                c.drawLinearGradient(
                    CGGradient(colorsSpace: nil, colors: [a, b] as CFArray, locations: [0, 1])!, start: .zero, end: CGPoint(x: 0, y: 1024),
                    options: [])
            }
            func sheet(_ i: Int, _ f: () -> Void) {
                c.saveGState()
                c.translateBy(x: CGFloat(i) * 512, y: 0)
                c.r(0, 0, 512, 1024, paper)
                c.clip(to: CGRect(x: 18, y: 18, width: 476, height: 988))
                f()
                c.restoreGState()
            }
            sheet(0) {
                fade(col(0.03, 0.05, 0.16), col(0.20, 0.17, 0.36))
                for _ in 0..<90 {
                    let s = CGFloat(g.r(1.5, 5))
                    c.ell(CGFloat(g.f()) * 512, CGFloat(g.f()) * 560, s, s, col(1, 0.95, 0.8, 0.8))
                }
                let m = col(0.98, 0.80, 0.36)
                c.ell(140, 250, 250, 250, m)
                c.ell(205, 225, 235, 235, col(0.10, 0.10, 0.25))
                let k = col(0.02, 0.02, 0.06)
                poly(
                    [
                        (0, 1024), (0, 760), (70, 700), (150, 700), (150, 640), (190, 640), (190, 720), (290, 720), (360, 660), (512, 700),
                        (512, 1024)
                    ], k)
                for (x, y, s) in [(CGFloat(110), CGFloat(700), CGFloat(1)), (380, 668, 1.35)] {
                    c.ell(x - 34 * s, y - 86 * s, 68 * s, 92 * s, k)
                    c.ell(x - 26 * s, y - 128 * s, 52 * s, 50 * s, k)
                    poly([(x - 25 * s, y - 108 * s), (x - 20 * s, y - 146 * s), (x - 2 * s, y - 122 * s)], k)
                    poly([(x + 25 * s, y - 108 * s), (x + 20 * s, y - 146 * s), (x + 2 * s, y - 122 * s)], k)
                    c.setStrokeColor(k)
                    c.setLineWidth(11 * s)
                    c.setLineCap(.round)
                    c.beginPath()
                    c.move(to: CGPoint(x: x + 24 * s, y: y - 8 * s))
                    c.addCurve(
                        to: CGPoint(x: x + 82 * s, y: y - 92 * s), control1: CGPoint(x: x + 92 * s, y: y + 6 * s),
                        control2: CGPoint(x: x + 40 * s, y: y - 70 * s))
                    c.strokePath()
                    c.ell(x - 15 * s, y - 110 * s, 9 * s, 7 * s, m)
                    c.ell(x + 6 * s, y - 110 * s, 9 * s, 7 * s, m)
                }
                c.text("LA NUIT", 256, 130, 116, m, font: "Futura-CondensedExtraBold", maxW: 430)
                c.text("DES CHATS", 256, 205, 74, paper, font: "Futura-CondensedExtraBold", maxW: 430)
                c.text("THÉÂTRE DES TOITS", 256, 900, 40, m, font: "Futura-Medium", maxW: 420)
                c.text("du 3 au 28 · tous les soirs 20 h", 256, 950, 26, paper, font: "Futura-Medium", maxW: 420)
            }
            sheet(1) {
                c.r(0, 0, 512, 1024, col(0.74, 0.12, 0.08))
                for k in 0..<16 where k % 2 == 0 {
                    let a = CGFloat(k) / 16 * 2 * .pi, b = CGFloat(k + 1) / 16 * 2 * .pi
                    poly(
                        [(256, 520), (256 + cos(a) * 900, 520 + sin(a) * 900), (256 + cos(b) * 900, 520 + sin(b) * 900)],
                        col(0.86, 0.24, 0.13))
                }
                for k in 0..<8 {
                    let x0 = 76 + CGFloat(k) * 45
                    poly([(256, 320), (x0, 560), (x0 + 45, 560)], k % 2 == 0 ? paper : col(0.12, 0.27, 0.38))
                    poly(
                        [(x0, 560), (x0 + 45, 560), (x0 + 45 - (CGFloat(k) - 3) * 4, 760), (x0 - (CGFloat(k) - 4) * 4, 760)],
                        k % 2 == 0 ? col(0.86, 0.82, 0.74) : col(0.09, 0.21, 0.30))
                }
                c.line(256, 320, 256, 250, 7, paper)
                poly([(256, 250), (330, 272), (256, 294)], col(0.96, 0.74, 0.25))
                poly([(212, 760), (256, 600), (300, 760)], col(0.05, 0.05, 0.09))
                c.text("CIRQUE", 256, 140, 128, paper, font: "Futura-CondensedExtraBold", maxW: 430)
                c.text("MIRABELLE", 256, 218, 74, col(0.98, 0.78, 0.30), font: "Futura-CondensedExtraBold", maxW: 430)
                c.r(0, 800, 512, 206, col(0.10, 0.22, 0.31))
                c.text("SOUS CHAPITEAU", 256, 868, 48, paper, font: "Futura-CondensedExtraBold", maxW: 420)
                c.text("mercredi · samedi · dimanche", 256, 916, 28, paper, maxW: 420)
                c.text("enfants 8 F · adultes 15 F", 256, 958, 28, col(0.98, 0.78, 0.30), maxW: 420)
            }
            sheet(2) {
                c.r(0, 0, 512, 1024, col(0.90, 0.80, 0.62))
                let red = col(0.45, 0.06, 0.09)
                for s in [CGFloat(-1), 1] {
                    for k in 0..<7 {
                        let x = 256 + s * (256 - CGFloat(k) * 26)
                        c.beginPath()
                        c.move(to: CGPoint(x: x, y: 0))
                        c.addQuadCurve(to: CGPoint(x: x + s * CGFloat(k) * 22, y: 760), control: CGPoint(x: x - s * 60, y: 420))
                        c.addLine(to: CGPoint(x: x + s * 90, y: 760))
                        c.addLine(to: CGPoint(x: x + s * 90, y: 0))
                        c.closePath()
                        c.setFillColor(k % 2 == 0 ? red : col(0.60, 0.11, 0.12))
                        c.fillPath()
                    }
                }
                for k in 0..<6 { c.ell(CGFloat(k) * 86 - 6, -60, 96, 120, k % 2 == 0 ? red : col(0.60, 0.11, 0.12)) }
                c.ell(186, 400, 140, 170, col(0.16, 0.11, 0.10))
                c.ell(200, 372, 112, 112, col(0.93, 0.78, 0.62))
                poly([(150, 760), (200, 540), (312, 540), (362, 760)], col(0.16, 0.11, 0.10))
                c.ell(236, 440, 40, 28, red)
                c.line(200, 690, 340, 560, 10, col(0.96, 0.74, 0.25))
                c.r(0, 760, 512, 264, col(0.16, 0.11, 0.10))
                c.text("OPÉRA", 256, 850, 108, col(0.96, 0.74, 0.25), font: "Didot-Bold", maxW: 420)
                c.text("DE POCHE", 256, 910, 52, paper, font: "Didot-Bold", maxW: 420)
                c.text("trois voix, un piano, une valise", 256, 958, 26, paper, font: "Didot", maxW: 420)
            }
            sheet(3) {
                fade(col(0.03, 0.33, 0.34), col(0.02, 0.17, 0.22))
                for k in stride(from: 9, to: 0, by: -1) {
                    let r = CGFloat(k) * 46
                    c.ell(256 - r, 560 - r, 2 * r, 2 * r, [col(0.95, 0.72, 0.33), col(0.84, 0.36, 0.20), col(0.05, 0.38, 0.38)][k % 3])
                }
                let k = col(0.03, 0.10, 0.14)
                for (x, s) in [(CGFloat(190), CGFloat(1)), (318, -1)] {
                    c.ell(x - 26, 420, 52, 58, k)
                    poly([(x - 40, 490), (x + 40, 490), (x + 30, 640), (x - 30, 640)], k)
                    poly(
                        [
                            (x - 30, 636), (x + 30, 636), (x + s * -60, 780), (x + s * -86, 768), (x - s * 4, 676), (x + s * 34, 790),
                            (x + s * 6, 792)
                        ], k)
                    c.setStrokeColor(k)
                    c.setLineWidth(20)
                    c.setLineCap(.round)
                    c.beginPath()
                    c.move(to: CGPoint(x: x + s * 32, y: 506))
                    c.addLine(to: CGPoint(x: x + s * 88, y: 448))
                    c.strokePath()
                }
                for q in 0..<9 {
                    let x = CGFloat(q) * 60 + 16
                    c.line(x, 262 + abs(x - 256) * -0.08, x + 60, 262 + abs(x - 196) * -0.08, 3, paper)
                    c.ell(x - 10, 262, 34, 42, [col(0.95, 0.72, 0.33), paper, col(0.84, 0.36, 0.20)][q % 3])
                }
                c.text("BAL DES", 256, 128, 104, paper, font: "Futura-CondensedExtraBold", maxW: 430)
                c.text("POMPISTES", 256, 214, 88, col(0.95, 0.72, 0.33), font: "Futura-CondensedExtraBold", maxW: 430)
                c.text("PLACE DE LA GARE · 21 H", 256, 900, 38, paper, maxW: 420)
                c.text("orchestre · buvette · entrée libre", 256, 948, 28, col(0.95, 0.72, 0.33), maxW: 420)
            }
            c.noise(2048, 1024, 5000, &g, 1...3, [col(0, 0, 0, 0.10), col(1, 1, 1, 0.08)])
        }
    }
    /// everything printed or enamelled on street furniture, in one 2048 sheet; Craft.cut picks the parts
    func objects() -> CGImage {
        var g = RNG(909)
        return tex(2048, 2048) { c in
            let w = col(0.93, 0.93, 0.90), blue = col(0.035, 0.115, 0.30), green = col(0.05, 0.27, 0.17), ink = col(0.09, 0.09, 0.10),
                red = col(0.74, 0.06, 0.05)
            c.r(0, 0, 2048, 2048, w)
            func at(_ x: CGFloat, _ y: CGFloat, _ ww: CGFloat, _ h: CGFloat, _ f: () -> Void) {
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.clip(to: CGRect(x: 0, y: 0, width: ww, height: h))
                f()
                c.restoreGState()
            }
            func poly(_ p: [(CGFloat, CGFloat)], _ k: CGColor) {
                c.beginPath()
                c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
                c.closePath()
                c.setFillColor(k)
                c.fillPath()
            }
            let names = [
                ("BOULEVARD", "SAINT-GERMAIN"), ("BOULEVARD", "SAINT-MICHEL"), ("RUE", "MONGE"), ("RUE DES", "MARMOUSETS"),
                ("RUE DE LA", "LUNE"), ("RUE DE LA", "FONTAINE"), ("", "46"), ("", "52")
            ]
            for (i, n) in names.enumerated() {
                at(CGFloat(i % 4) * 512, CGFloat(i / 4) * 256, 512, 256) {
                    c.r(0, 0, 512, 256, green)
                    c.r(16, 16, 480, 224, col(0.55, 0.62, 0.52))
                    c.r(20, 20, 472, 216, blue)
                    if n.0 != "" {
                        c.text("5e Arrt", 256, 58, 32, w, font: "Futura-Medium")
                        c.text(n.0, 256, 124, 58, w, font: "Futura-Medium", maxW: 430)
                        c.text(n.1, 256, 204, 78, w, font: "Futura-Medium", maxW: 440)
                    } else {
                        c.text(n.1, 256, 200, 190, w, font: "Futura-Medium")
                    }
                    for _ in 0..<14 {
                        let e = g.chance(0.5), x = CGFloat(e ? g.r(0, 512) : (g.chance(0.5) ? g.r(0, 14) : g.r(498, 512))),
                            y = CGFloat(e ? (g.chance(0.5) ? g.r(0, 12) : g.r(244, 256)) : g.r(0, 256)), s = CGFloat(g.r(3, 11))
                        c.ell(x - s / 2, y - s / 2, s, s, col(0.13, 0.08, 0.05))
                    }
                }
            }
            func cell(_ x: Int, _ y: Int, _ f: () -> Void) { at(CGFloat(x) * 256, CGFloat(y) * 256, 256, 256, f) }
            cell(0, 2) {
                c.r(0, 0, 256, 256, w)
                c.r(8, 8, 240, 240, col(0.03, 0.17, 0.52))
                c.text("P", 128, 206, 214, w, font: "HelveticaNeue-Bold")
            }
            cell(1, 2) {
                c.r(0, 0, 256, 256, w)
                c.ell(4, 4, 248, 248, red)
                c.r(44, 104, 168, 48, w)
            }
            cell(2, 2) {
                c.r(0, 0, 256, 256, w)
                c.r(8, 8, 240, 240, col(0.03, 0.17, 0.52))
                poly([(128, 30), (232, 220), (24, 220)], w)
                for k in 0..<4 { c.r(62 + CGFloat(k) * 36, 196, 22, 16, ink) }
                c.ell(120, 76, 24, 24, ink)
                for (a, b, d, e, l) in [
                    (130, 102, 124, 146, 20), (124, 146, 104, 192, 13), (126, 146, 150, 192, 13), (130, 110, 160, 134, 10),
                    (128, 110, 100, 136, 10)
                ] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
                    c.setLineCap(.round)
                    c.line(a, b, d, e, l, ink)
                }
                c.setLineCap(.butt)
            }
            cell(3, 2) {
                c.r(0, 0, 256, 256, w)
                c.ell(4, 4, 248, 248, red)
                c.ell(34, 34, 188, 188, col(0.03, 0.17, 0.52))
                c.line(62, 62, 194, 194, 28, red)
            }
            cell(4, 2) {
                c.r(0, 0, 256, 256, w)
                c.r(8, 8, 240, 240, col(0.03, 0.17, 0.52))
                c.setStrokeColor(w)
                c.setLineWidth(9)
                for x in [CGFloat(72), 184] { c.strokeEllipse(in: CGRect(x: x - 38, y: 118, width: 76, height: 76)) }
                c.setLineCap(.round)
                c.setLineJoin(.round)
                c.beginPath()
                c.addLines(between: [(72, 156), (100, 100), (160, 100), (118, 156), (72, 156)].map { CGPoint(x: $0.0, y: $0.1) })
                c.strokePath()
                c.line(184, 156, 154, 72, 9, w)
                c.line(154, 72, 178, 68, 9, w)
                c.line(118, 156, 94, 84, 9, w)
                c.line(80, 82, 110, 82, 10, w)
                c.setLineCap(.butt)
            }
            cell(5, 2) {
                c.r(0, 0, 256, 256, col(0.03, 0.17, 0.52))
                poly([(128, 26), (214, 122), (158, 122), (158, 226), (98, 226), (98, 122), (42, 122)], w)
            }
            cell(6, 2) {
                c.r(0, 0, 256, 256, w)
                c.r(4, 68, 248, 4, ink)
                c.r(4, 184, 248, 4, ink)
                c.text("PAYANT", 128, 122, 52, ink, font: "HelveticaNeue-Bold", maxW: 220)
                c.text("9 h – 20 h sauf dim.", 128, 164, 30, ink, font: "HelveticaNeue", maxW: 220)
            }
            cell(7, 2) {
                c.r(0, 0, 256, 256, w)
                c.r(4, 68, 248, 4, ink)
                c.r(4, 184, 248, 4, ink)
                c.text("SAUF", 128, 116, 40, ink, font: "HelveticaNeue-Bold", maxW: 220)
                c.text("LIVRAISONS", 128, 164, 44, ink, font: "HelveticaNeue-Bold", maxW: 226)
            }
            cell(0, 3) {
                c.r(0, 0, 256, 256, col(0.03, 0.17, 0.52))
                poly([(236, 128), (150, 200), (150, 154), (20, 154), (20, 102), (150, 102), (150, 56)], w)
            }
            cell(1, 3) {
                c.r(0, 0, 256, 256, w)
                c.ell(4, 4, 248, 248, red)
                c.ell(36, 36, 184, 184, w)
                c.text("30", 128, 170, 118, ink, font: "HelveticaNeue-CondensedBold")
            }
            // over the stairs of the underground
            at(512, 768, 512, 122) {
                c.r(0, 0, 512, 122, col(0.78, 0.68, 0.34))
                c.r(7, 7, 498, 108, col(0.05, 0.22, 0.13))
                c.r(12, 12, 488, 98, col(0.86, 0.77, 0.45))
                c.text("MÉTROPOLITAIN", 256, 82, 60, col(0.05, 0.22, 0.13), font: "Copperplate-Bold", maxW: 460)
            }
            cell(4, 3) {
                c.r(0, 0, 256, 256, w)
                c.r(6, 6, 244, 244, col(0.03, 0.17, 0.52))
                c.text("PIÉTONS", 128, 92, 60, w, font: "HelveticaNeue-CondensedBold", maxW: 220)
                c.text("appuyez", 128, 146, 44, w, font: "HelveticaNeue", maxW: 210)
                poly([(128, 230), (96, 176), (160, 176)], w)
            }
            cell(5, 3) {
                c.r(0, 0, 256, 256, col(0.80, 0.60, 0.10))
                c.r(38, 70, 180, 112, blue)
                c.line(38, 72, 128, 138, 9, col(0.80, 0.60, 0.10))
                c.line(218, 72, 128, 138, 9, col(0.80, 0.60, 0.10))
                c.text("LEVÉE 16 H", 128, 232, 34, blue, font: "HelveticaNeue-CondensedBold", maxW: 200)
            }
            cell(6, 3) {
                c.r(0, 0, 256, 256, col(0.85, 0.62, 0.05))
                poly([(128, 24), (240, 222), (16, 222)], ink)
                poly([(128, 50), (220, 210), (36, 210)], col(0.85, 0.62, 0.05))
                poly([(140, 78), (100, 150), (126, 150), (112, 200), (160, 128), (132, 128)], ink)
            }
            // magazine covers and front pages: invented titles
            let
                T = [
                    "CÔTÉ QUAI", "OURLET", "PÉNICHE", "MIDI 12", "MOUSTACHES", "BIELLES", "L'ÉCHO DU COIN", "SENTIERS", "POTAGER",
                    "COUSSINET", "CULASSE", "GUINCHE", "LE PETIT FAIT", "FOURNEAU", "GOUTTIÈRE", "FAUBOURG"
                ], L1 = ["LE GRAND RETOUR", "10 IDÉES SIMPLES", "NOTRE ENQUÊTE", "SPÉCIAL ÉTÉ", "LES BONNES ADRESSES", "TOUT SAVOIR"],
                L2 = [
                    "et si on ralentissait ?", "nos lecteurs racontent", "le guide complet", "page 24", "un dimanche au vert",
                    "les secrets d'atelier"
                ]
            func hs(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
                NSColor(hue: h - floor(h), saturation: s, brightness: b, alpha: a).cgColor
            }
            func shade(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ a: CGColor, _ b: CGColor) {
                for k in 0..<Int(h / 2) {
                    let t = CGFloat(k) / (h / 2), p = a.components!, q = b.components!
                    c.r(
                        x, y + CGFloat(k) * 2, w, 2.4,
                        CGColor(red: p[0] + (q[0] - p[0]) * t, green: p[1] + (q[1] - p[1]) * t, blue: p[2] + (q[2] - p[2]) * t, alpha: 1))
                }
            }
            for i in 0..<16 {
                at(CGFloat(i % 8) * 192, 1024 + CGFloat(i / 8) * 256, 192, 256) {
                    let news = i % 6 == 0, h = CGFloat(i) * 0.137
                    if news {
                        c.r(0, 0, 192, 256, col(0.84, 0.82, 0.76))
                        c.text(T[i], 96, 36, 30, ink, font: "Didot-Bold", maxW: 176)
                        c.r(8, 42, 176, 1.5, ink)
                        c.text("édition du matin", 96, 53, 9, ink)
                        c.r(8, 57, 176, 1, ink)
                        c.text(
                            ["LE QUAI ROUVRE", "MARCHÉ : ON VOTE", "ORAGE SUR LA VILLE"][i / 6], 96, 78, 18, ink, font: "Didot-Bold",
                            maxW: 172)
                        shade(10, 86, 112, 48, col(0.62, 0.61, 0.58), col(0.45, 0.44, 0.42))
                        for k in 0..<9 {
                            let bw = CGFloat(g.r(9, 18)), bh = CGFloat(g.r(12, 36))
                            c.r(10 + CGFloat(k) * 12, 140 - bh, bw, bh, col(0.20, 0.20, 0.20))
                        }
                        c.r(10, 134, 112, 10, col(0.30, 0.30, 0.29))
                        for k in 0..<13 { c.r(128, 87 + CGFloat(k) * 4.6, CGFloat(g.r(46, 54)), 1.8, col(0.30, 0.30, 0.30)) }
                        c.text("Suite en page 3", 40, 156, 9, ink)
                        for q in 0..<4 {
                            let x = 10 + CGFloat(q) * 44
                            c.r(x, 162, 34, 3.5, ink)
                            for k in 0..<17 {
                                c.r(x, 170 + CGFloat(k) * 4.6, k == 16 ? 20 : CGFloat(g.r(35, 40)), 1.8, col(0.32, 0.32, 0.31))
                            }
                        }
                    } else {
                        let hue = h * 1.3 + 0.05, sat = [CGFloat(0.42), 0.18, 0.55, 0.30][i % 4], top = hs(hue, sat, 0.80),
                            bot = hs(hue + 0.04, sat * 1.2, 0.46)
                        shade(0, 0, 192, 256, top, bot)
                        switch i % 5 {
                        case 1:  // a face with dark hair and a collar
                            let hair = hs(0.06, 0.55, [0.12, 0.30, 0.20][i % 3]), skin = hs(0.07, 0.36, 0.86), sh = hs(0.05, 0.46, 0.70)
                            c.ell(38, 60, 116, 134, hair)
                            c.r(38, 124, 116, 70, hair)
                            c.r(80, 168, 32, 40, sh)
                            c.ell(22, 194, 148, 110, hs(hue + 0.5, 0.45, 0.34))
                            poly([(80, 196), (112, 196), (96, 224)], skin)
                            c.ell(56, 78, 80, 106, skin)
                            c.ell(98, 90, 36, 84, hs(0.05, 0.42, 0.76, 0.5))
                            poly([(50, 116), (60, 74), (134, 74), (142, 118), (118, 88), (78, 92)], hair)
                            for x in [CGFloat(72), 105] {
                                c.ell(x, 122, 15, 8, w)
                                c.ell(x + 4, 122, 8, 8, ink)
                                c.r(x - 2, 112, 19, 3, hair)
                            }
                            poly([(94, 128), (100, 150), (90, 150)], sh)
                            poly([(82, 162), (92, 158), (96, 160), (100, 158), (110, 162), (96, 170)], hs(0.98, 0.72, 0.62))
                        case 2:  // hills under an evening sky
                            shade(0, 0, 192, 170, hs(0.60, 0.40, 0.62), hs(0.09, 0.45, 0.95))
                            c.ell(112, 92, 34, 34, hs(0.12, 0.35, 1))
                            for (k, y) in [(0, CGFloat(132)), (1, 158), (2, 190), (3, 222)] {
                                c.setFillColor(hs(0.55 - CGFloat(k) * 0.07, 0.35 + CGFloat(k) * 0.08, 0.62 - CGFloat(k) * 0.13))
                                c.beginPath()
                                c.move(to: CGPoint(x: 0, y: 256))
                                for x in stride(from: CGFloat(0), through: 192, by: 6) {
                                    c.addLine(
                                        to: CGPoint(
                                            x: x, y: y - 16 * sin(x * 0.031 + CGFloat(k) * 2.1 + h * 9) - 6 * sin(x * 0.09 + CGFloat(k))))
                                }
                                c.addLine(to: CGPoint(x: 192, y: 256))
                                c.fillPath()
                            }
                        case 3:  // a plate on a table
                            shade(0, 90, 192, 166, hs(0.08, 0.42, 0.50), hs(0.07, 0.50, 0.34))
                            c.ell(22, 96, 152, 118, ink)
                            c.ell(20, 90, 152, 118, col(0.93, 0.92, 0.88))
                            c.ell(38, 102, 116, 90, col(0.84, 0.83, 0.79))
                            for _ in 0..<26 {
                                let x = CGFloat(g.r(56, 116)), y = CGFloat(g.r(114, 158)), q = CGFloat(g.r(9, 24))
                                c.ell(
                                    x, y, q, q * 0.8,
                                    [hs(0.02, 0.8, 0.62), hs(0.27, 0.6, 0.42), hs(0.11, 0.7, 0.80), hs(0.30, 0.7, 0.28)][g.i(4)])
                            }
                        case 4:  // a cat, very close
                            let f = hs(0.08, [0.10, 0.55, 0.05][i % 3], [0.32, 0.62, 0.20][i % 3]), dk = hs(0.07, 0.4, 0.12)
                            poly([(34, 130), (40, 66), (88, 98)], f)
                            poly([(158, 130), (152, 66), (104, 98)], f)
                            poly([(44, 116), (47, 82), (74, 100)], hs(0.02, 0.35, 0.62))
                            poly([(148, 116), (145, 82), (118, 100)], hs(0.02, 0.35, 0.62))
                            c.ell(28, 90, 136, 122, f)
                            c.ell(16, 186, 160, 110, f)
                            for x in [CGFloat(54), 108] {
                                c.ell(x, 128, 30, 24, hs(0.17, 0.62, 0.78))
                                c.ell(x + 11, 128, 8, 24, ink)
                            }
                            c.ell(74, 158, 44, 30, w)
                            poly([(88, 156), (104, 156), (96, 166)], hs(0.99, 0.45, 0.66))
                            for q in 0..<3 {
                                let y = 168 + CGFloat(q) * 6
                                c.line(74, y, 22, y - 10 + CGFloat(q) * 9, 1.2, w)
                                c.line(118, y, 170, y - 10 + CGFloat(q) * 9, 1.2, w)
                            }
                            for q in 0..<4 { c.line(80 + CGFloat(q) * 11, 96, 84 + CGFloat(q) * 8, 116, 4, dk) }
                        default:  // an old car on a wet road
                            shade(0, 168, 192, 88, hs(0.60, 0.15, 0.40), hs(0.60, 0.15, 0.22))
                            let b = hs(hue + 0.45, 0.70, 0.58)
                            c.ell(14, 196, 164, 18, col(0, 0, 0, 0.5))
                            poly(
                                [(12, 176), (24, 156), (58, 150), (80, 124), (128, 124), (150, 150), (178, 158), (182, 196), (12, 196)], b)
                            poly([(68, 150), (84, 130), (102, 130), (102, 150)], hs(0.55, 0.25, 0.80))
                            poly([(108, 130), (125, 130), (140, 150), (108, 150)], hs(0.55, 0.25, 0.72))
                            c.r(12, 174, 170, 3, w)
                            for x in [CGFloat(32), 128] {
                                c.ell(x, 178, 34, 34, ink)
                                c.ell(x + 9, 187, 16, 16, col(0.7, 0.7, 0.7))
                            }
                            c.ell(168, 162, 11, 11, hs(0.14, 0.3, 1))
                        }
                        let fg = [w, hs(0.14, 0.75, 1), w, hs(0.0, 0.85, 0.72), ink][(i * 3) % 5]
                        c.text(T[i], 96, 46, 44, fg, font: i % 2 == 0 ? "Futura-CondensedExtraBold" : "Didot-Bold", maxW: 178)
                        c.r(0, 222, 192, 34, col(0, 0, 0, 0.35))
                        c.text(L1[i % 6], 72, 237, 13, w, font: "HelveticaNeue-CondensedBold", maxW: 130)
                        c.text(L2[(i * 5) % 6], 72, 250, 10, w, font: "HelveticaNeue", maxW: 130)
                        c.text(L1[(i + 3) % 6], i % 2 == 0 ? 40 : 150, 66, 9, w, font: "HelveticaNeue-Bold", maxW: 70)
                        c.r(150, 226, 34, 24, w)
                        for k in 0..<10 { c.r(152 + CGFloat(k) * 3, 228, k % 3 == 0 ? 2 : 1.2, 20, ink) }
                    }
                }
            }
            at(1536, 1024, 512, 96) {
                c.r(0, 0, 512, 96, col(0.030, 0.085, 0.060))
                c.text(ShopWords.text("kiosk"), 256, 70, 62, col(0.86, 0.72, 0.38), font: "Futura-Medium", maxW: 470)
            }
            at(1536, 1120, 512, 96) {
                c.r(0, 0, 512, 96, col(0.030, 0.085, 0.060))
                c.text(ShopWords.text("kiosk-side"), 256, 70, 62, col(0.86, 0.72, 0.38), font: "Futura-Medium", maxW: 470)
            }
            at(1536, 1216, 256, 320) {
                c.r(0, 0, 256, 320, col(0.90, 0.86, 0.36))
                c.text("VIDE-GRENIER", 128, 62, 44, ink, font: "Futura-CondensedExtraBold", maxW: 226)
                c.text("dimanche", 128, 104, 32, ink)
                c.r(48, 130, 160, 110, col(0.75, 0.25, 0.15))
                c.r(68, 150, 56, 90, col(0.30, 0.18, 0.10))
                c.ell(146, 160, 46, 46, w)
                c.text("rue de la Lune · 8 h", 128, 280, 25, ink, maxW: 226)
            }
            at(1792, 1216, 256, 320) {
                c.r(0, 0, 256, 320, w)
                c.text("CHAT PERDU", 128, 52, 44, red, font: "Futura-CondensedExtraBold", maxW: 226)
                c.r(40, 72, 176, 150, col(0.55, 0.55, 0.52))
                c.ell(84, 100, 88, 90, col(0.12, 0.11, 0.10))
                poly([(88, 122), (92, 84), (120, 104)], col(0.12, 0.11, 0.10))
                poly([(168, 122), (164, 84), (136, 104)], col(0.12, 0.11, 0.10))
                c.ell(104, 128, 14, 10, col(0.85, 0.75, 0.2))
                c.ell(138, 128, 14, 10, col(0.85, 0.75, 0.2))
                c.text("répond au nom de Gustave", 128, 254, 20, ink, maxW: 220)
                for k in 0..<8 { c.r(CGFloat(k) * 32 + 2, 274, 28, 46, col(0.88, 0.88, 0.85)) }
            }
            at(0, 1536, 270, 510) {
                c.r(0, 0, 270, 510, col(0.10, 0.13, 0.15))
                c.r(14, 14, 242, 60, col(0.03, 0.17, 0.52))
                c.text("P  STATIONNEMENT", 135, 54, 28, w, font: "HelveticaNeue-Bold", maxW: 220)
                c.r(30, 92, 210, 104, col(0.42, 0.50, 0.38))
                c.text("PAYANT 9H-20H", 135, 134, 24, ink, font: "Menlo-Bold", maxW: 190)
                c.text("15:36", 135, 176, 36, ink, font: "Menlo-Bold", maxW: 190)
                for k in 0..<12 {
                    c.r(48 + CGFloat(k % 3) * 38, 214 + CGFloat(k / 3) * 34, 30, 26, col(0.62, 0.63, 0.62))
                    c.text("\(k < 9 ? "\(k + 1)" : ["*", "0", "#"][k - 9])", 63 + CGFloat(k % 3) * 38, 234 + CGFloat(k / 3) * 34, 18, ink)
                }
                c.ell(182, 222, 44, 44, col(0.10, 0.45, 0.18))
                c.ell(182, 280, 44, 44, red)
                c.r(30, 372, 210, 40, ink)
                c.r(40, 386, 190, 10, col(0.4, 0.4, 0.4))
                c.text("CARTE · PIÈCES", 135, 436, 20, w, maxW: 200)
                c.r(30, 450, 210, 46, col(0.80, 0.80, 0.76))
                for k in 0..<4 { c.r(38, 458 + CGFloat(k) * 9, CGFloat(g.r(90, 190)), 4, ink) }
            }
            for (k, d) in [
                [
                    ShopWords.text("menu0"), ShopWords.text("menu1"), ShopWords.text("menu2"), ShopWords.text("menu3"),
                    ShopWords.text("menu4")
                ],
                [
                    ShopWords.text("menu5"), ShopWords.text("menu6"), ShopWords.text("menu7"), ShopWords.text("menu8"),
                    ShopWords.text("menu9")
                ]
            ].enumerated() {
                at(1024 + CGFloat(k) * 288, 1536, 288, 466) {
                    c.r(0, 0, 288, 466, col(0.045, 0.050, 0.048))
                    for _ in 0..<40 {
                        let s = CGFloat(g.r(30, 120))
                        c.ell(CGFloat(g.r(-20, 260)), CGFloat(g.r(-20, 440)), s, s * 0.5, col(0.6, 0.6, 0.6, 0.02))
                    }
                    let ch = col(0.86, 0.85, 0.80, 0.92)
                    c.text(d[0], 144, 76, 44, col(0.95, 0.80, 0.40, 0.95), font: "Chalkduster", maxW: 250)
                    c.line(40, 96, 248, 92, 3, ch)
                    for j in 1..<4 { c.text(d[j], 144, 96 + CGFloat(j) * 70, 34, ch, font: "Chalkduster", maxW: 246) }
                    c.text(d[4], 144, 404, 70, col(0.95, 0.80, 0.40, 0.95), font: "Chalkduster")
                }
            }
            c.noise(2048, 2048, 9000, &g, 1...3, [col(0, 0, 0, 0.12), col(0.3, 0.2, 0.1, 0.10)])
        }
    }
}

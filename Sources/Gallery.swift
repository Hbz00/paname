import AppKit
import simd

/// What hangs on the walls: posters, plates and paintings, a set of its own for every shop, all drawn here. One sheet of 2048 x 2048, eight across and six down.
enum Gallery {
    static let across = 8, down = 6, W: CGFloat = 256, H: CGFloat = 341
    /// the pictures of each shop; `wide` ones lie on their side in the sheet
    static let sets: [(String, [(name: String, wide: Bool)])] = [
        ("boulangerie", [("moulin", false), ("epis", false), ("diplome", true)]),
        ("fromagerie", [("chevre", false), ("alpage", true), ("fromages", false)]),
        ("cave", [("grappe", false), ("coteau", true), ("parcelles", false)]),
        ("librairie", [("encrier", false), ("nuit", false), ("alphabet", false)]),
        ("opticien", [("lettres", false), ("lunettes", false), ("oeil", true)]),
        ("cordonnier", [("soulier", true), ("cles", false), ("botte", false)]),
        ("pharmacie", [("lavande", false), ("mortier", false)]), ("chocolatier", [("cabosse", false), ("tasse", false)]),
        ("cafe", [("filtre", false), ("chat", false), ("toits", true)]),
        ("bistrot", [("lune", false), ("carafe", false), ("homard", true)]),
        ("vaisselle", [("carreaux", false), ("vases", false)]), ("tailleur", [("patron", false), ("draps", false)]),
        ("mode", [("croquis", false), ("formes", false)]), ("primeur", [("oranges", true), ("saisons", false), ("poires", false)]),
        ("antiquaire", [("riviere", true), ("dame", false), ("voiles", true), ("fruits", true)]),
        ("disquaire", [("ondes", false), ("trompette", false), ("soleil", false)]), ("tabac", [("timbres", false), ("course", true)]),
        ("fleuriste", [("pivoine", false), ("tulipes", false)])
    ]
    static let list: [(shop: String, name: String, wide: Bool)] = sets.flatMap { s in s.1.map { (s.0, $0.name, $0.wide) } }
    /// what is also sold as a picture postcard
    static let views = ["moulin", "alpage", "coteau", "toits", "riviere", "voiles", "nuit", "chevre", "oranges"].compactMap { n in
        list.firstIndex { $0.name == n }
    }
    static func of(_ shop: String) -> [Int] { list.indices.filter { list[$0].shop == shop } }
    /// corners as `Mesh.quad` wants them: bottom left, bottom right, top right, top left, for a picture seen upright
    static func uv(_ i: Int) -> (V2, V2, V2, V2) {
        let x = Float(i % across) * 256, y = Float(i / across) * 341, e: Float = 2, a = V2(x + e, y + e) / 2048,
            b = V2(x + 256 - e, y + 341 - e) / 2048
        return list[i].wide ? (a, V2(a.x, b.y), b, V2(b.x, a.y)) : (V2(a.x, b.y), b, V2(b.x, a.y), a)
    }

    static func sheet() -> CGImage {
        tex(2048, 2048) { c in
            c.r(0, 0, 2048, 2048, col(0.9, 0.88, 0.82))
            for (i, q) in list.enumerated() {
                c.saveGState()
                let o = CGPoint(x: CGFloat(i % across) * W, y: CGFloat(i / across) * H)
                c.clip(to: CGRect(x: o.x, y: o.y, width: W, height: H))
                c.translateBy(x: o.x, y: o.y)
                if q.wide {
                    c.translateBy(x: W, y: 0)
                    c.rotate(by: .pi / 2)
                }
                var b = Brush(c, q.wide ? H : W, q.wide ? W : H, UInt64(900 + i))
                draw(q.name, &b)
                b.grain()
                c.restoreGState()
            }
        }
    }

    /// strokes and shapes in a cell of w x h points, y down
    struct Brush {
        let c: CGContext, w: CGFloat, h: CGFloat
        var r: RNG
        init(_ c: CGContext, _ w: CGFloat, _ h: CGFloat, _ s: UInt64) {
            self.c = c
            self.w = w
            self.h = h
            r = RNG(s)
        }
        mutating func n(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat(r.r(Float(a), Float(b))) }
        func sky(_ a: CGColor, _ b: CGColor, _ y0: CGFloat = 0, _ y1: CGFloat? = nil) {
            let e = y1 ?? h
            c.saveGState()
            c.clip(to: CGRect(x: 0, y: y0, width: w, height: e - y0))
            c.drawLinearGradient(
                CGGradient(colorsSpace: nil, colors: [a, b] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: y0),
                end: CGPoint(x: 0, y: e), options: [])
            c.restoreGState()
        }
        func all(_ k: CGColor) { c.r(0, 0, w, h, k) }
        private func way(_ p: [CGPoint], _ closed: Bool, _ soft: Bool) {
            c.beginPath()
            c.move(to: p[0])
            let n = p.count
            if soft {
                for i in 0..<(closed ? n : n - 1) {
                    func q(_ k: Int) -> CGPoint { closed ? p[(k + n) % n] : p[min(max(k, 0), n - 1)] }
                    let a = q(i - 1), b = q(i), d = q(i + 1), e = q(i + 2)
                    c.addCurve(
                        to: d, control1: CGPoint(x: b.x + (d.x - a.x) / 6, y: b.y + (d.y - a.y) / 6),
                        control2: CGPoint(x: d.x - (e.x - b.x) / 6, y: d.y - (e.y - b.y) / 6))
                }
            } else {
                for q in p.dropFirst() { c.addLine(to: q) }
            }
            if closed { c.closePath() }
        }
        static func pts(_ v: [CGFloat]) -> [CGPoint] { stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) } }
        func shape(_ v: [CGFloat], _ k: CGColor, soft: Bool = true, edge: (CGFloat, CGColor)? = nil) {
            let p = Brush.pts(v)
            way(p, true, soft)
            c.setFillColor(k)
            c.fillPath()
            if let e = edge {
                way(p, true, soft)
                c.setStrokeColor(e.1)
                c.setLineWidth(e.0)
                c.setLineJoin(.round)
                c.strokePath()
            }
        }
        func stroke(_ v: [CGFloat], _ t: CGFloat, _ k: CGColor, soft: Bool = true, closed: Bool = false) {
            way(Brush.pts(v), closed, soft)
            c.setStrokeColor(k)
            c.setLineWidth(t)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.strokePath()
        }
        func disc(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat? = nil, _ k: CGColor) {
            let e = b ?? a
            c.ell(x - a, y - e, a * 2, e * 2, k)
        }
        func ring(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat? = nil, _ t: CGFloat, _ k: CGColor) {
            let e = b ?? a
            c.setStrokeColor(k)
            c.setLineWidth(t)
            c.strokeEllipse(in: CGRect(x: x - a, y: y - e, width: a * 2, height: e * 2))
        }
        func arc(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ from: CGFloat, _ to: CGFloat, _ t: CGFloat, _ k: CGColor) {
            c.beginPath()
            c.addArc(center: CGPoint(x: x, y: y), radius: a, startAngle: from, endAngle: to, clockwise: false)
            c.setStrokeColor(k)
            c.setLineWidth(t)
            c.setLineCap(.round)
            c.strokePath()
        }
        func frame(_ e: CGFloat, _ t: CGFloat, _ k: CGColor) {
            c.setStrokeColor(k)
            c.setLineWidth(t)
            c.stroke(CGRect(x: e, y: e, width: w - e * 2, height: h - e * 2))
        }
        func say(
            _ s: String, _ y: CGFloat, _ size: CGFloat, _ k: CGColor, _ font: String = "Futura-Medium", x: CGFloat? = nil,
            max m: CGFloat? = nil, center: Bool = true
        ) { c.text(s, x ?? w / 2, y, size, k, font: font, center: center, maxW: m ?? w - 28) }
        /// a leaf from its foot, along an angle, with its middle rib
        func leaf(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ l: CGFloat, _ b: CGFloat, _ k: CGColor, _ rib: CGColor? = nil) {
            let u = CGPoint(x: cos(a), y: sin(a)), v = CGPoint(x: -u.y, y: u.x)
            func p(_ t: CGFloat, _ s: CGFloat) -> [CGFloat] { [x + u.x * l * t + v.x * b * s, y + u.y * l * t + v.y * b * s] }
            shape(p(0, 0) + p(0.3, 0.42) + p(0.62, 0.40) + p(1, 0) + p(0.62, -0.36) + p(0.3, -0.42), k)
            if let q = rib {
                stroke(p(0, 0) + p(0.5, 0.03) + p(0.94, 0), max(0.7, b * 0.05), q)
                for t in [0.25, 0.42, 0.6, 0.76] as [CGFloat] {
                    stroke(p(t, 0) + p(t + 0.12, 0.28 * (1.15 - t * 0.7)), 0.6, q)
                    stroke(p(t, 0) + p(t + 0.12, -0.28 * (1.15 - t * 0.7)), 0.6, q)
                }
            }
        }
        /// old paper: a faint tone of its own, darker towards the edges
        mutating func paper(_ k: CGColor = col(0.93, 0.90, 0.80)) {
            all(k)
            for _ in 0..<26 { disc(n(0, w), n(0, h), n(8, 44), n(6, 30), col(0.62, 0.48, 0.26, 0.020)) }
        }
        mutating func grain() {
            for _ in 0..<420 {
                let a = n(0, 1)
                c.r(n(0, w), n(0, h), n(0.6, 2.2), n(0.6, 1.6), a < 0.5 ? col(0, 0, 0, 0.05) : col(1, 1, 1, 0.06))
            }
        }
        /// dabs of a loaded brush over a field, each a little off its colour
        mutating func dabs(
            _ m: Int, _ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ k: [CGColor], _ l: CGFloat = 16, _ t: CGFloat = 5,
            tilt: CGFloat = 0, alpha: CGFloat = 0.5
        ) {
            for _ in 0..<m {
                let x = n(x0, x1), y = n(y0, y1), a = tilt + n(-0.35, 0.35), q = n(0.5, 1) * l
                stroke(
                    [x, y, x + cos(a) * q * 0.5, y + sin(a) * q * 0.5 + n(-1, 1), x + cos(a) * q, y + sin(a) * q], n(0.6, 1) * t,
                    r.pick(k).copy(alpha: alpha)!)
            }
        }
        /// small writing nobody can read from here
        mutating func small(_ x: CGFloat, _ y: CGFloat, _ l: CGFloat, _ m: Int, _ k: CGColor, _ d: CGFloat = 6) {
            for i in 0..<m {
                var q = x
                let e = x + l * (i == m - 1 ? 0.6 : n(0.86, 1))
                while q < e {
                    let g = n(3, 11)
                    c.r(q, y + CGFloat(i) * d, min(g, e - q), 1.5, k)
                    q += g + 2.4
                }
            }
        }
    }

    private static let ink = col(0.13, 0.11, 0.10), sepia = col(0.36, 0.24, 0.13), cream = col(0.95, 0.91, 0.80),
        brick = col(0.70, 0.22, 0.13), night = col(0.07, 0.12, 0.24), gold = col(0.80, 0.62, 0.26), moss = col(0.27, 0.37, 0.17),
        leafy = col(0.36, 0.47, 0.22), sea = col(0.16, 0.36, 0.42)

    private static func draw(_ name: String, _ b: inout Brush) {
        let w = b.w, h = b.h, F = CGFloat.pi
        switch name {
        case "moulin":
            b.sky(col(0.93, 0.77, 0.46), col(0.97, 0.90, 0.68))
            b.disc(188, 78, 30, nil, col(0.98, 0.95, 0.80))
            b.shape([-10, 232, 60, 206, 140, 214, 270, 190, 270, 300, -10, 300], col(0.72, 0.58, 0.24))
            b.shape([88, 214, 98, 122, 142, 122, 152, 214], col(0.86, 0.80, 0.68), soft: false)
            b.shape([120, 122, 142, 122, 152, 214, 124, 214], col(0.62, 0.55, 0.46), soft: false)
            b.shape([94, 124, 120, 92, 146, 124], brick, soft: false)
            b.c.r(113, 184, 15, 30, sepia)
            for i in 0..<4 {
                let a = CGFloat(i) * F / 2 + 0.42, x = cos(a), y = sin(a)
                b.stroke([120, 118, 120 + x * 76, 118 + y * 76], 3, sepia, soft: false)
                for k in 0..<7 {
                    let t = 18 + CGFloat(k) * 9
                    b.stroke([120 + x * t, 118 + y * t, 120 + x * t - y * 16, 118 + y * t + x * 16], 1.4, sepia, soft: false)
                }
                b.stroke(
                    [120 + x * 18 - y * 16, 118 + y * 18 + x * 16, 120 + x * 73 - y * 16, 118 + y * 73 + x * 16], 1.6, sepia, soft: false)
            }
            for _ in 0..<150 {
                let x = b.n(-6, 262), y = b.n(226, 300)
                b.stroke(
                    [x, y + 22, x + 2, y + 4, x + b.n(-3, 5), y - 8], 1.5,
                    b.r.pick([col(0.88, 0.70, 0.28), col(0.62, 0.44, 0.14), col(0.95, 0.82, 0.46)]))
            }
            b.c.r(0, 288, w, 53, brick)
            b.say("FARINES DE LA GARENNE", 318, 17, cream, "Futura-Bold")
            b.say("moulues à la pierre", 333, 11, cream, "Baskerville-Italic")
        case "epis":
            b.paper()
            for (k, x) in [CGFloat(86), 128, 172].enumerated() {
                let s = CGFloat(k - 1)
                b.stroke([128 + s * 6, 296, x - s * 6, 210, x + s * 8, 120], 2, col(0.55, 0.45, 0.18))
                for i in 0..<11 {
                    let y = 128 - CGFloat(i) * 8, q = x + s * (8 + CGFloat(i)), t = 1 - CGFloat(i) * 0.045
                    for e in [CGFloat(-1), 1] {
                        b.leaf(q, y, -F / 2 + e * 0.62, 17 * t, 9, col(0.80, 0.62, 0.26), col(0.50, 0.35, 0.10))
                        b.stroke([q + e * 7, y - 11, q + e * 17, y - 40], 0.7, col(0.62, 0.48, 0.20))
                    }
                }
            }
            b.leaf(122, 262, -2.5, 84, 13, leafy, moss)
            b.leaf(130, 240, -0.55, 90, 12, leafy, moss)
            b.disc(60, 268, 6, 9, col(0.82, 0.66, 0.32))
            b.disc(76, 272, 6, 9, col(0.76, 0.58, 0.26))
            b.stroke([60, 260, 60, 276], 0.8, sepia)
            b.say("Le blé tendre", 318, 20, ink, "Baskerville-Italic")
            b.small(88, 326, 80, 1, sepia)
            b.frame(9, 1, sepia)
        case "diplome":
            b.paper(col(0.96, 0.93, 0.84))
            b.frame(10, 5, gold)
            b.frame(17, 1.2, sepia)
            b.say("Concours de la baguette", 62, 27, ink, "SnellRoundhand-Bold")
            b.say("DU QUARTIER", 84, 13, sepia, "Copperplate")
            b.say("Premier prix", 126, 30, brick, "Didot-Bold")
            b.say("AU BLÉ BLOND", 156, 19, ink, "Didot-Bold")
            b.small(100, 170, 140, 3, sepia, 7)
            for i in 0..<20 {
                let a = CGFloat(i) * F / 10
                b.disc(70 + cos(a) * 21, 206 + sin(a) * 21, 5, nil, brick)
            }
            b.disc(70, 206, 21, nil, col(0.80, 0.28, 0.17))
            b.ring(70, 206, 14, nil, 1, cream)
            b.shape([58, 224, 50, 250, 62, 243, 70, 226], brick, soft: false)
            b.shape([82, 224, 90, 250, 78, 243, 70, 226], brick, soft: false)
            b.stroke([210, 216, 226, 196, 232, 218, 246, 202, 262, 214, 292, 206], 1.6, night)
        case "chevre":
            b.sky(col(0.55, 0.74, 0.80), col(0.90, 0.92, 0.82))
            b.shape(
                [-10, 190, 50, 104, 84, 142, 132, 62, 196, 150, 220, 124, 270, 188, 270, 250, -10, 250], col(0.42, 0.52, 0.56), soft: false)
            b.shape([112, 96, 132, 62, 156, 96, 144, 106, 134, 94, 124, 108], cream, soft: false)
            b.shape([-10, 216, 90, 196, 180, 214, 270, 192, 270, 300, -10, 300], col(0.50, 0.60, 0.24))
            let g = cream
            b.shape(
                [
                    70, 214, 74, 184, 110, 172, 158, 176, 170, 158, 186, 138, 206, 136, 224, 150, 226, 158, 204, 166, 194, 184, 184, 214,
                    176, 222, 90, 224
                ], g)
            for x in [CGFloat(82), 98, 160, 174] {
                b.stroke([x, 212, x - 1, 238, x + 1, 262], 7, g)
                b.stroke([x + 1, 258, x + 1, 264], 7, ink)
            }
            b.stroke([196, 140, 190, 112, 172, 96], 5, sepia)
            b.stroke([204, 138, 202, 108, 188, 88], 5, sepia)
            b.stroke([214, 160, 214, 178, 210, 184], 4, g)
            b.shape([188, 142, 172, 146, 166, 154, 184, 152], col(0.80, 0.70, 0.54))
            b.disc(208, 147, 2.6, nil, ink)
            b.shape([70, 200, 62, 186, 66, 180, 78, 190], g)
            b.shape([100, 178, 134, 176, 150, 196, 128, 214, 102, 208], col(0.52, 0.32, 0.16))
            b.dabs(60, 0, w, 256, 292, [moss, leafy, col(0.68, 0.72, 0.34)], 12, 2.5, tilt: -1.5)
            b.c.r(0, 292, w, 49, col(0.10, 0.20, 0.16))
            b.say("CHÈVRES DU PLATEAU", 322, 19, cream, "GillSans-Bold")
        case "alpage":
            b.sky(col(0.36, 0.58, 0.76), col(0.90, 0.88, 0.76), 0, 150)
            b.shape([-10, 150, 60, 60, 100, 100, 160, 30, 226, 110, 270, 74, 360, 150], col(0.60, 0.66, 0.74), soft: false)
            b.shape([130, 66, 160, 30, 188, 64, 176, 76, 160, 60, 146, 78], cream, soft: false)
            b.shape([42, 84, 60, 60, 80, 80, 66, 90, 58, 82], cream, soft: false)
            b.shape([-10, 160, 90, 126, 200, 148, 360, 116, 360, 260, -10, 260], col(0.36, 0.50, 0.26))
            b.shape([-10, 200, 140, 172, 360, 202, 360, 260, -10, 260], col(0.55, 0.63, 0.28))
            b.c.r(222, 134, 50, 30, sepia)
            b.shape([212, 136, 246, 110, 284, 136], col(0.30, 0.18, 0.11), soft: false)
            b.c.r(232, 142, 9, 9, col(0.95, 0.80, 0.45))
            b.c.r(252, 142, 9, 9, col(0.95, 0.80, 0.45))
            for (x, y, s) in [(CGFloat(60), CGFloat(186), CGFloat(1)), (112, 196, 1.2), (168, 188, 0.9), (300, 204, 1.2)] {
                b.shape(
                    [
                        x - 13 * s, y, x - 10 * s, y - 9 * s, x + 11 * s, y - 9 * s, x + 14 * s, y, x + 10 * s, y + 3 * s, x - 11 * s,
                        y + 3 * s
                    ], col(0.62, 0.36, 0.20))
                b.disc(x + 16 * s, y - 8 * s, 4 * s, 3.4 * s, col(0.62, 0.36, 0.20))
                for e in [CGFloat(-9), -5, 6, 10] { b.stroke([x + e * s, y, x + e * s, y + 9 * s], 1.8 * s, sepia) }
                b.disc(x, y - 5 * s, 4 * s, 3 * s, cream)
            }
            b.dabs(170, 0, w, 206, 254, [moss, leafy, col(0.86, 0.80, 0.42), col(0.82, 0.86, 0.84)], 8, 2.4, tilt: -1.4)
            b.say("Tommes d'alpage", 40, 25, night, "HoeflerText-Black", x: 262, max: 150)
        case "fromages":
            b.paper(col(0.95, 0.93, 0.85))
            b.say("PÂTES & CROÛTES", 34, 20, ink, "HoeflerText-Black")
            b.c.r(30, 42, w - 60, 1.4, ink)
            let rind = [
                col(0.93, 0.90, 0.80), col(0.82, 0.50, 0.20), col(0.60, 0.50, 0.36), col(0.88, 0.76, 0.42), col(0.45, 0.33, 0.22),
                col(0.78, 0.76, 0.70), col(0.90, 0.66, 0.30), col(0.70, 0.62, 0.48), col(0.72, 0.18, 0.12)
            ]
            for i in 0..<9 {
                let x = 52 + CGFloat(i % 3) * 76, y = 92 + CGFloat(i / 3) * 86, k = rind[i], d = k.copy(alpha: 1)!
                switch i % 5 {
                case 0:
                    b.disc(x, y + 9, 26, 10, sepia.copy(alpha: 0.35)!)
                    b.c.r(x - 26, y - 8, 52, 17, d)
                    b.disc(x, y + 9, 26, 9, d)
                    b.disc(x, y - 8, 26, 9, cream)
                    b.ring(x, y - 8, 26, 9, 0.8, sepia)
                case 1:
                    b.shape(
                        [x - 30, y + 10, x + 22, y - 14, x + 30, y + 2, x + 30, y + 16, x - 30, y + 20], d, soft: false, edge: (0.8, sepia))
                    b.shape([x - 30, y + 10, x + 22, y - 14, x + 30, y + 2], col(0.97, 0.88, 0.62), soft: false)
                    for _ in 0..<5 { b.disc(x + b.n(-8, 22), y + b.n(1, 5), b.n(1, 3), nil, col(0.80, 0.62, 0.30)) }
                case 2:
                    b.shape([x - 14, y - 16, x + 14, y - 16, x + 24, y + 16, x - 24, y + 16], d, soft: false, edge: (0.8, sepia))
                    b.shape([x - 14, y - 16, x - 6, y - 21, x + 20, y - 21, x + 14, y - 16], cream, soft: false)
                case 3:
                    b.c.r(x - 30, y - 10, 60, 20, d)
                    b.disc(x + 30, y, 8, 10, cream)
                    b.disc(x - 30, y, 8, 10, d)
                    b.ring(x + 30, y, 8, 10, 0.8, sepia)
                default:
                    b.disc(x, y, 24, 20, d)
                    b.disc(x - 6, y - 6, 8, 5, cream.copy(alpha: 0.4)!)
                    b.c.r(x - 25, y - 1, 50, 2, cream)
                }
                b.small(x - 22, y + 30, 44, 1, ink)
            }
            b.frame(10, 1.4, ink)
        case "grappe":
            b.paper()
            b.stroke([60, 40, 110, 56, 150, 50, 206, 66], 7, sepia)
            b.stroke([140, 54, 136, 84, 132, 104], 4, col(0.42, 0.44, 0.20))
            for (x, y, a, l) in [(CGFloat(120), CGFloat(56), CGFloat(2.4), CGFloat(80)), (166, 56, 0.5, 86), (150, 52, 1.0, 74)] {
                for q in [CGFloat(-0.75), 0, 0.75] {
                    b.leaf(x, y, a + q, l * (q == 0 ? 1 : 0.76), l * 0.55, q == 0 ? leafy : col(0.32, 0.44, 0.20), moss)
                }
            }
            var y: CGFloat = 122
            for (i, m) in [4, 5, 5, 4, 5, 4, 3, 3, 2, 1].enumerated() {
                for k in 0..<m {
                    let x = 130 + (CGFloat(k) - CGFloat(m - 1) / 2) * 20 + (i % 2 == 0 ? 3 : -3) + b.n(-2, 2)
                    b.disc(x, y, 11.5, nil, col(0.16, 0.07, 0.20))
                    b.disc(x - 1, y - 1, 10, nil, b.r.pick([col(0.30, 0.12, 0.33), col(0.24, 0.12, 0.36), col(0.38, 0.13, 0.30)]))
                    b.disc(x - 4, y - 4, 3, 2.4, col(0.74, 0.66, 0.82, 0.7))
                }
                y += 16
            }
            b.stroke([164, 66, 186, 92, 178, 112, 196, 126, 190, 140], 1.4, leafy)
            b.say("Raisin noir", 318, 20, ink, "Baskerville-Italic")
            b.small(90, 326, 76, 1, sepia)
            b.frame(9, 1, sepia)
        case "coteau":
            b.sky(col(0.92, 0.62, 0.34), col(0.98, 0.88, 0.62), 0, 130)
            b.disc(258, 70, 24, nil, col(0.99, 0.94, 0.76))
            b.shape([-10, 120, 70, 88, 160, 108, 250, 84, 360, 112, 360, 270, -10, 270], col(0.42, 0.34, 0.40))
            b.shape([-10, 148, 120, 116, 240, 132, 360, 118, 360, 270, -10, 270], col(0.46, 0.46, 0.20))
            for i in 0..<15 {
                let t = CGFloat(i) / 14
                b.stroke(
                    [150 + t * 90, 134, 60 + t * 190, 190, -120 + t * 560, 262], 3 + t,
                    i % 2 == 0 ? col(0.60, 0.24, 0.14) : col(0.30, 0.36, 0.14))
            }
            b.c.r(64, 92, 30, 22, cream)
            b.shape([58, 94, 79, 78, 100, 94], brick, soft: false)
            b.c.r(94, 76, 11, 38, cream)
            b.shape([92, 78, 99.5, 58, 107, 78], night, soft: false)
            b.stroke([262, 236, 262, 214, 256, 196], 4, night)
            b.disc(254, 190, 5, nil, night)
            b.shape([250, 196, 262, 196, 268, 222, 250, 222], night)
            b.shape([266, 200, 282, 198, 280, 220, 268, 220], sepia, soft: false)
            b.say("VENDANGES", 42, 32, night, "Futura-Bold", x: 130, max: 210)
        case "parcelles":
            b.paper()
            b.say("Les Buttes", 40, 27, ink, "SnellRoundhand-Bold")
            let tones = [
                col(0.74, 0.52, 0.42), col(0.66, 0.66, 0.40), col(0.84, 0.74, 0.46), col(0.56, 0.62, 0.52), col(0.80, 0.62, 0.36),
                col(0.62, 0.42, 0.44)
            ]
            for j in 0..<6 {
                var x = CGFloat(26)
                let y = 62 + CGFloat(j) * 36
                while x < w - 34 {
                    let q = min(b.n(26, 60), w - 26 - x), s = CGFloat(j) * 3 - 8
                    b.shape(
                        [x, y + s * 0.3, x + q, y - s * 0.2, x + q + 4, y + 35 - s * 0.2, x + 4, y + 35 + s * 0.3], b.r.pick(tones),
                        soft: false, edge: (1.1, cream))
                    let m = Int(q / 6)
                    for k in 0..<m {
                        b.stroke(
                            [x + 5 + CGFloat(k) * 6, y + 4, x + 7 + CGFloat(k) * 6, y + 31], 0.6, sepia.copy(alpha: 0.45)!, soft: false)
                    }
                    x += q
                }
            }
            b.stroke([18, 140, 90, 170, 150, 160, 246, 206], 5, col(0.50, 0.66, 0.72))
            b.stroke([140, 58, 128, 130, 150, 210, 134, 288], 3, cream)
            b.shape([222, 60, 230, 86, 222, 80, 214, 86], ink, soft: false)
            b.say("N", 56, 11, ink, x: 222)
            for i in 0..<4 {
                b.c.r(40 + CGFloat(i) * 48, 298, 14, 9, tones[i])
                b.small(58 + CGFloat(i) * 48, 301, 24, 1, ink)
            }
            b.frame(10, 2, sepia)
        case "encrier":
            b.all(col(0.86, 0.79, 0.62))
            b.disc(128, 140, 84, nil, col(0.74, 0.30, 0.18))
            b.shape([82, 238, 90, 196, 104, 186, 104, 172, 152, 172, 152, 186, 166, 196, 174, 238], ink)
            b.c.r(98, 160, 60, 13, ink)
            b.shape([94, 206, 100, 198, 128, 194, 126, 228, 92, 228], col(0.30, 0.34, 0.44))
            b.stroke([140, 164, 168, 110, 206, 44], 3, cream)
            for i in 0..<16 {
                let t = CGFloat(i) / 15, x = 152 + t * 54, y = 142 - t * 100
                b.stroke([x, y, x + 16 - t * 6, y - 4 + t * 8], 3, cream)
                b.stroke([x, y, x - 14 + t * 5, y - 16 + t * 5], 3, cream)
            }
            b.say("L'ENCRIER", 284, 32, ink, "Didot-Bold")
            b.say("lectures à voix haute, le jeudi", 308, 13, ink, "Baskerville-Italic")
        case "nuit":
            b.sky(night, col(0.16, 0.26, 0.46))
            for _ in 0..<60 { b.disc(b.n(0, w), b.n(0, 190), b.n(0.5, 1.5), nil, cream) }
            b.disc(190, 64, 26, nil, col(0.97, 0.92, 0.70))
            b.disc(180, 58, 23, nil, col(0.09, 0.15, 0.30))
            var x: CGFloat = 0
            while x < w {
                let q = b.n(22, 44), t = b.n(180, 226)
                b.c.r(x, t, q, 200, col(0.03, 0.05, 0.11))
                b.c.r(x + 4, t - 8, 5, 9, col(0.03, 0.05, 0.11))
                for i in 0..<4 {
                    for j in 0..<2 where b.r.chance(0.30) {
                        b.c.r(x + 6 + CGFloat(j) * 13, t + 12 + CGFloat(i) * 22, 7, 11, col(0.97, 0.80, 0.40))
                    }
                }
                x += q
            }
            b.shape([70, 292, 74, 258, 128, 270, 128, 304], cream, soft: false)
            b.shape([186, 292, 182, 258, 128, 270, 128, 304], col(0.86, 0.80, 0.66), soft: false)
            b.small(82, 272, 38, 4, ink, 6)
            b.small(138, 274, 36, 4, ink, 6)
            b.say("Lire la nuit", 140, 36, cream, "Didot-Bold")
            b.say("ouvert jusqu'à minuit", 326, 13, cream, "Baskerville-Italic")
        case "alphabet":
            b.paper()
            let L = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
            let ks = [brick, night, moss, col(0.76, 0.52, 0.16)]
            for i in 0..<26 {
                let x = i < 20 ? 40 + CGFloat(i % 5) * 44 : 34 + CGFloat(i - 20) * 37.6, y = 60 + CGFloat(min(i / 5, 4)) * 54
                if i % 7 == 2 {
                    b.c.r(x - 18, y - 32, 36, 40, ks[i % 4])
                    b.say(String(L[i]), y, 34, cream, ["Didot-Bold", "Baskerville-Bold", "Futura-Bold", "HoeflerText-Black"][i % 4], x: x)
                } else {
                    b.say(
                        String(L[i]), y, 36, ks[(i * 3) % 4],
                        ["Didot-Bold", "Rockwell-Bold", "Futura-Bold", "HoeflerText-Black", "Cochin-Bold"][i % 5], x: x)
                }
            }
            b.say("caractères de bois", 326, 13, sepia, "Baskerville-Italic")
            b.frame(9, 1.4, ink)
        case "lettres":
            b.all(col(0.97, 0.97, 0.95))
            for (i, s) in ["Z U", "N C V", "K Z O D", "R S D K N", "H V O R N K", "C D N Z S V K"].enumerated() {
                let q = [CGFloat(62), 46, 34, 25, 18, 12][i]
                b.say(s, [66, 122, 166, 200, 228, 250][i] as CGFloat, q, ink, "HelveticaNeue-Bold")
                b.say("\(i + 1)", [66, 122, 166, 200, 228, 250][i] as CGFloat, 9, col(0.5, 0.5, 0.5), "HelveticaNeue", x: 238)
            }
            b.c.r(24, 268, w - 48, 5, col(0.12, 0.50, 0.30))
            b.c.r(24, 280, w - 48, 5, col(0.76, 0.16, 0.14))
            b.small(60, 300, 136, 3, col(0.4, 0.4, 0.4), 7)
        case "lunettes":
            b.all(col(0.20, 0.42, 0.44))
            let fr: [(CGColor, CGFloat, CGFloat)] = [
                (cream, 27, 27), (col(0.93, 0.66, 0.24), 31, 20), (col(0.84, 0.32, 0.22), 28, 24), (ink, 32, 25)
            ]
            for (i, f) in fr.enumerated() {
                let y = 56 + CGFloat(i) * 62
                for s in [CGFloat(-1), 1] {
                    let x = 128 + s * 40
                    if i % 2 == 0 {
                        b.ring(x, y, f.1, f.2, 5, f.0)
                    } else {
                        b.stroke(
                            [
                                x - f.1, y - f.2 * 0.8, x + f.1, y - f.2, x + f.1 * 0.9, y + f.2 * 0.6, x, y + f.2, x - f.1 * 0.9,
                                y + f.2 * 0.6
                            ], 6, f.0, closed: true)
                    }
                    b.disc(x - 8, y - 6, 9, 4, col(1, 1, 1, 0.16))
                    b.stroke([x + s * f.1, y - 6, x + s * (f.1 + 14), y - 12], 5, f.0)
                }
                b.stroke([128 - 40 + f.1, y - 4, 128, y - 10, 128 + 40 - f.1, y - 4], 5, f.0)
            }
            b.say("voir loin, voir près", 312, 18, cream, "Futura-Medium")
        case "oeil":
            b.paper(col(0.92, 0.93, 0.90))
            let x: CGFloat = 140, y: CGFloat = 128
            b.disc(x, y, 86, 82, col(0.94, 0.86, 0.80))
            b.ring(x, y, 86, 82, 3, col(0.60, 0.30, 0.24))
            b.ring(x, y, 80, 76, 2, col(0.80, 0.42, 0.24))
            b.disc(x - 8, y, 70, 68, col(0.86, 0.92, 0.94))
            b.shape([x - 80, y - 32, x - 104, y, x - 80, y + 32], col(0.80, 0.90, 0.95), edge: (1.6, sea))
            b.shape([x - 70, y - 26, x - 56, y, x - 70, y + 26, x - 82, y], col(0.97, 0.90, 0.62), edge: (1.2, sepia))
            b.stroke([x - 82, y - 42, x - 80, y - 14], 5, sea)
            b.stroke([x - 82, y + 42, x - 80, y + 14], 5, sea)
            b.stroke([x + 82, y + 8, x + 110, y + 18, x + 150, y + 20], 15, col(0.93, 0.76, 0.50))
            for i in 0..<6 {
                let a = CGFloat(i) * 0.36 - 0.9
                b.stroke([x + 80, y + 8, x + 60 * cos(a), y + 64 * sin(a)], 0.9, brick)
            }
            for (p, q) in [
                ((CGFloat(40), CGFloat(60)), (x - 92, y - 20)), ((70, 226), (x - 70, y + 14)), ((270, 60), (x + 76, y - 30)),
                ((286, 216), (x + 112, y + 20))
            ] {
                b.stroke([p.0, p.1, q.0, q.1], 0.8, ink, soft: false)
                b.small(p.0 - 14, p.1 - 6, 46, 1, ink)
            }
            b.say("L'ŒIL", 34, 20, ink, "Didot-Bold", x: 304)
        case "soulier":
            b.paper()
            b.shape(
                [40, 176, 44, 130, 62, 96, 96, 92, 112, 116, 150, 132, 212, 142, 270, 150, 296, 168, 298, 184, 44, 186],
                col(0.50, 0.24, 0.10), edge: (1.6, ink))
            b.shape([40, 184, 298, 182, 300, 194, 130, 196, 108, 194], ink, soft: false)
            b.c.r(42, 192, 58, 20, ink)
            b.stroke([62, 98, 84, 130, 74, 180], 1.4, cream)
            b.stroke([212, 142, 204, 164, 214, 184], 1.4, cream)
            b.stroke([112, 118, 130, 150, 176, 154, 206, 144], 1.4, cream)
            for i in 0..<5 {
                let t = CGFloat(i)
                b.stroke([104 + t * 13, 110 + t * 5, 122 + t * 12, 124 + t * 4.4], 3, cream)
            }
            for (i, p) in [
                (CGFloat(60), CGFloat(50), CGFloat(70), CGFloat(96)), (150, 58, 140, 122), (250, 84, 252, 146), (300, 226, 262, 194),
                (70, 236, 72, 212)
            ].enumerated() {
                b.stroke([p.0, p.1, p.2, p.3], 0.8, ink, soft: false)
                b.disc(p.2, p.3, 2, nil, ink)
                b.say(
                    ["tige", "laçage", "claque", "semelle", "talon"][i], p.1 + (p.1 > 200 ? 12 : -4), 13, ink, "Baskerville-Italic", x: p.0)
            }
            b.say("COUPE D'UN SOULIER", 28, 16, ink, "Rockwell-Bold", x: 230, max: 190)
            b.frame(8, 1.2, sepia)
        case "cles":
            b.all(col(0.16, 0.13, 0.11))
            for i in 0..<9 {
                let x = 50 + CGFloat(i % 3) * 78, y = 52 + CGFloat(i / 3) * 94,
                    k = [gold, col(0.72, 0.72, 0.72), col(0.70, 0.42, 0.24)][i % 3]
                if i % 3 == 1 { b.c.c_clover(x, y, 8, k) } else { b.ring(x, y, 11, i % 2 == 0 ? 11 : 8, 5, k) }
                b.stroke([x, y + 13, x, y + 62], 4.5, k, soft: false)
                b.c.r(x, y + 48, 12, 5, k)
                b.c.r(x, y + 57, i % 2 == 0 ? 15 : 9, 5, k)
                if i % 3 != 0 { b.c.r(x - 6, y + 17, 12, 3, k) }
            }
            b.say("clés à la minute", 326, 18, gold, "Rockwell-Bold")
        case "botte":
            b.all(col(0.88, 0.68, 0.30))
            b.disc(140, 130, 92, nil, col(0.94, 0.84, 0.58))
            b.shape([90, 40, 150, 38, 150, 140, 158, 172, 206, 196, 216, 218, 92, 220, 88, 170], col(0.34, 0.13, 0.07))
            b.c.r(88, 218, 130, 9, ink)
            b.c.r(88, 226, 34, 15, ink)
            b.shape([104, 46, 118, 46, 114, 150, 104, 190], col(0.60, 0.30, 0.16))
            b.stroke([92, 58, 150, 56], 2, cream)
            b.stroke([90, 190, 130, 178, 158, 174], 1.6, cream)
            b.say("Cousu main", 282, 36, col(0.34, 0.13, 0.07), "SnellRoundhand-Bold")
            b.say("RESSEMELAGE EN DEUX JOURS", 312, 13, ink, "Futura-Bold")
        case "lavande":
            b.paper(col(0.94, 0.94, 0.88))
            for k in 0..<7 {
                let s = CGFloat(k - 3), x = 128 + s * 24, t = 62 + abs(s) * 14
                b.stroke([128 + s * 5, 292, 128 + s * 12, 200, x, t + 60], 1.8, leafy)
                for i in 0..<9 {
                    let y = t + CGFloat(i) * 9
                    for e in [CGFloat(-1), 0, 1] {
                        b.disc(
                            x + e * 5 * (0.5 + CGFloat(i) * 0.09), y + abs(e) * 2, 4, 5,
                            b.r.pick([col(0.46, 0.36, 0.66), col(0.56, 0.44, 0.74), col(0.36, 0.28, 0.56)]))
                    }
                }
            }
            for s in [CGFloat(-1), 1] {
                for i in 0..<4 { b.leaf(128 + s * 4, 286 - CGFloat(i) * 16, -F / 2 + s * (0.9 - CGFloat(i) * 0.12), 58, 7, leafy, moss) }
            }
            b.stroke([112, 262, 128, 268, 146, 262], 4, col(0.78, 0.66, 0.44))
            b.say("Lavande vraie", 320, 19, ink, "Baskerville-Italic")
            b.frame(9, 1, moss)
        case "mortier":
            b.all(col(0.84, 0.90, 0.86))
            b.disc(128, 140, 88, nil, col(0.96, 0.97, 0.94))
            let g = col(0.06, 0.36, 0.22)
            b.stroke([140, 128, 178, 56], 13, g)
            b.disc(180, 52, 11, nil, g)
            b.shape([72, 126, 184, 126, 176, 176, 152, 200, 104, 200, 80, 176], g)
            b.c.r(66, 118, 124, 13, g)
            b.shape([108, 198, 148, 198, 164, 218, 92, 218], g, soft: false)
            b.leaf(92, 118, -2.0, 50, 22, leafy, cream)
            b.leaf(104, 118, -1.35, 58, 22, col(0.24, 0.50, 0.26), cream)
            b.say("Préparations", 270, 28, g, "Didot-Bold")
            b.say("depuis toujours, sur ordonnance", 294, 12, g, "AvenirNext-Medium")
        case "camomille":
            b.paper(col(0.94, 0.94, 0.88))
            for (x, y, s) in [(CGFloat(92), CGFloat(82), CGFloat(1.1)), (168, 70, 1), (130, 140, 1.2), (194, 140, 0.8), (62, 158, 0.75)] {
                b.stroke([128, 296, 128 + (x - 128) * 0.3, 220, x, y], 1.8, leafy)
                for i in 0..<14 { b.leaf(x, y, CGFloat(i) * F / 7, 25 * s, 10 * s, col(0.99, 0.99, 0.97), col(0.72, 0.74, 0.70)) }
                b.disc(x, y, 9 * s, 8 * s, col(0.92, 0.72, 0.16))
                for _ in 0..<12 { b.disc(x + b.n(-6, 6) * s, y + b.n(-5, 5) * s, 1, nil, col(0.70, 0.46, 0.08)) }
            }
            for i in 0..<14 {
                let y = 200 + CGFloat(i) * 6.4, e: CGFloat = i % 2 == 0 ? 1 : -1
                b.stroke([128, y, 128 + e * 18, y - 10, 128 + e * 30, y - 24], 1.3, leafy)
                b.stroke([128 + e * 16, y - 8, 128 + e * 30, y - 8], 1, leafy)
            }
            b.say("Camomille", 320, 19, ink, "Baskerville-Italic")
            b.frame(9, 1, moss)
        case "cabosse":
            b.paper()
            b.stroke([150, 30, 140, 60, 128, 78], 5, sepia)
            b.leaf(150, 40, 0.35, 92, 34, leafy, moss)
            b.leaf(144, 46, 2.7, 96, 34, col(0.42, 0.44, 0.20), moss)
            b.shape(
                [128, 74, 158, 104, 164, 160, 148, 214, 128, 240, 106, 214, 92, 160, 98, 104], col(0.72, 0.34, 0.13), edge: (1.6, sepia))
            for s in [CGFloat(-0.62), -0.2, 0.22, 0.64] { b.stroke([128, 78, 128 + s * 46, 150, 128, 236], 2.2, col(0.46, 0.18, 0.07)) }
            b.stroke([112, 108, 104, 150, 112, 196], 3, col(0.90, 0.60, 0.30, 0.7))
            for (x, y) in [(CGFloat(60), CGFloat(262)), (84, 270), (176, 266), (200, 258), (188, 280)] {
                b.disc(x, y, 11, 7, col(0.36, 0.17, 0.09))
                b.stroke([x - 8, y, x + 8, y - 1], 0.8, cream)
            }
            b.say("Fève de cacao", 318, 20, ink, "Baskerville-Italic")
            b.frame(9, 1, sepia)
        case "tasse":
            b.all(col(0.22, 0.09, 0.05))
            b.disc(128, 206, 88, 20, col(0.88, 0.72, 0.44))
            b.shape([72, 146, 184, 146, 176, 194, 152, 212, 104, 212, 80, 194], cream)
            b.ring(192, 170, 17, 16, 7, cream)
            b.disc(128, 146, 56, 12, cream)
            b.disc(128, 147, 50, 9, col(0.34, 0.15, 0.08))
            for (i, x) in [CGFloat(106), 128, 150].enumerated() {
                let o = CGFloat(i) * 6
                b.stroke([x, 128, x - 10, 108 - o, x + 8, 88 - o, x - 4, 62 - o], 4, col(0.95, 0.88, 0.74, 0.8))
            }
            b.say("Chocolat chaud", 266, 29, col(0.92, 0.76, 0.46), "BodoniSvtyTwoITCTT-Bold")
            b.say("À L'ANCIENNE", 290, 13, cream, "Futura-Medium")
            b.frame(10, 1.6, gold)
        case "filtre":
            b.all(col(0.80, 0.30, 0.16))
            b.disc(128, 128, 78, nil, col(0.93, 0.62, 0.32))
            b.shape([88, 74, 168, 74, 140, 118, 140, 126, 116, 126, 116, 118], cream, soft: false)
            b.c.r(80, 66, 96, 9, cream)
            b.stroke([128, 128, 128, 152], 2.4, col(0.22, 0.09, 0.05))
            b.shape([92, 158, 164, 158, 158, 208, 98, 208], cream, soft: false)
            b.ring(168, 180, 13, 14, 6, cream)
            b.c.r(97, 180, 62, 24, col(0.22, 0.09, 0.05))
            b.c.r(84, 212, 90, 6, cream)
            b.say("café filtre", 270, 38, cream, "Futura-Bold")
            b.say("au comptoir dès sept heures", 298, 13, cream, "Futura-Medium")
        case "chat":
            b.all(col(0.90, 0.72, 0.30))
            b.disc(170, 82, 44, nil, col(0.97, 0.90, 0.64))
            b.c.r(0, 236, w, 105, brick)
            let g = col(0.30, 0.31, 0.34)
            b.shape([92, 238, 86, 180, 104, 136, 112, 118, 150, 118, 158, 136, 178, 184, 172, 238], g)
            b.shape([98, 92, 96, 58, 114, 74, 144, 74, 162, 58, 162, 94, 150, 124, 112, 124], g)
            b.stroke([174, 226, 212, 228, 222, 196, 206, 176], 11, g)
            for s in [CGFloat(-1), 1] {
                b.disc(130 + s * 15, 94, 7, 6, col(0.86, 0.82, 0.32))
                b.disc(130 + s * 15, 94, 2, 5, ink)
                for i in 0..<3 { b.stroke([130 + s * 14, 108 + CGFloat(i) * 3, 130 + s * 44, 102 + CGFloat(i) * 7], 0.9, cream) }
            }
            b.shape([126, 104, 134, 104, 130, 109], col(0.86, 0.56, 0.52))
            b.say("Au Chat Gris", 284, 33, cream, "Copperplate-Bold")
            b.say("café · concerts · billard", 310, 13, cream, "Baskerville-Italic")
        case "toits":
            b.sky(col(0.72, 0.78, 0.82), col(0.94, 0.88, 0.78), 0, 160)
            var x: CGFloat = -10
            while x < w {
                let q = b.n(38, 66), t = b.n(92, 128)
                b.shape([x, 256, x, t + 26, x + 7, t, x + q - 7, t, x + q, t + 26, x + q, 256], col(0.46, 0.50, 0.56), soft: false)
                b.c.r(x, t + 26, q, 200, b.r.pick([col(0.90, 0.85, 0.73), col(0.86, 0.79, 0.66), col(0.93, 0.89, 0.80)]))
                for i in 0..<Int(q / 17) {
                    let u = x + 6 + CGFloat(i) * 17
                    b.c.r(u + 1, t + 7, 7, 13, col(0.20, 0.23, 0.28))
                    for j in 0..<4 {
                        b.c.r(u, t + 36 + CGFloat(j) * 29, 9, 17, col(0.30, 0.34, 0.40))
                        b.c.r(u - 1, t + 53 + CGFloat(j) * 29, 11, 1.6, ink)
                    }
                }
                b.c.r(x + 8, t - 14, 15, 15, col(0.62, 0.36, 0.24))
                for i in 0..<3 { b.c.r(x + 9 + CGFloat(i) * 5, t - 20, 3, 7, brick) }
                x += q
            }
            for _ in 0..<12 {
                let u = b.n(20, 320), y = b.n(22, 74)
                b.stroke([u - 5, y - 2, u, y, u + 5, y - 2], 1.1, ink)
            }
            b.stroke([0, 150, 120, 142, 341, 156], 0.8, ink)
        case "lune":
            b.sky(col(0.06, 0.09, 0.20), col(0.32, 0.18, 0.32))
            b.disc(128, 118, 74, nil, col(0.96, 0.86, 0.56))
            for (x, y, a) in [(CGFloat(104), CGFloat(92), CGFloat(13)), (150, 128, 18), (112, 146, 9), (160, 82, 7)] {
                b.disc(x, y, a, a * 0.85, col(0.86, 0.72, 0.42))
            }
            b.shape([30, 341, 50, 250, 88, 232, 98, 200, 116, 200, 126, 240, 206, 236, 232, 341], ink)
            b.disc(107, 188, 13, nil, ink)
            b.shape([84, 180, 132, 180, 122, 172, 118, 158, 96, 158, 94, 172], ink, soft: false)
            b.shape([136, 214, 150, 214, 147, 236, 139, 236], cream, soft: false)
            b.stroke([118, 212, 134, 224, 143, 222], 7, ink)
            b.say("BISTROT", 284, 34, cream, "Cochin-Bold")
            b.say("DES LUNES", 314, 27, col(0.96, 0.86, 0.56), "Cochin-Bold")
        case "carafe":
            b.all(col(0.10, 0.26, 0.24))
            b.shape([92, 90, 104, 90, 104, 132, 136, 176, 136, 226, 60, 226, 60, 176, 92, 132], col(0.70, 0.84, 0.80, 0.85))
            b.shape([72, 184, 124, 184, 134, 194, 132, 222, 64, 222, 62, 194], col(0.62, 0.10, 0.10))
            b.c.r(86, 82, 24, 9, col(0.70, 0.84, 0.80))
            b.shape(
                [154, 146, 206, 146, 200, 184, 184, 194, 184, 220, 200, 227, 160, 227, 176, 220, 176, 194, 160, 184],
                col(0.78, 0.88, 0.84, 0.85), soft: false)
            b.shape([157, 160, 203, 160, 199, 183, 180, 192, 161, 183], col(0.62, 0.10, 0.10), soft: false)
            b.stroke([68, 180, 70, 214], 3, cream.copy(alpha: 0.6)!)
            b.c.r(30, 227, 196, 4, gold)
            b.disc(64, 58, 20, nil, gold)
            b.say("À la vôtre", 276, 34, gold, "SnellRoundhand-Bold")
            b.say("LE PICHET DE LA MAISON", 304, 13, cream, "Futura-Medium")
        case "homard":
            b.paper(col(0.91, 0.91, 0.84))
            let r0 = col(0.72, 0.18, 0.10), r1 = col(0.52, 0.10, 0.07)
            for i in 0..<6 {
                let x = 196 + CGFloat(i) * 17, q = 25 - CGFloat(i) * 2.2
                b.disc(x, 130, 12, q, r0)
                b.arc(x - 3, 130, q * 0.9, -1.1, 1.1, 1.2, r1)
            }
            for a in [-0.7, -0.35, 0, 0.35, 0.7] as [CGFloat] { b.leaf(292, 130, a, 32, 15, r0, r1) }
            b.shape([110, 130, 124, 108, 168, 102, 194, 112, 194, 148, 168, 158, 124, 152], r0, edge: (1.2, r1))
            for s in [CGFloat(-1), 1] {
                b.stroke([140, 130 + s * 22, 108, 130 + s * 54, 78, 130 + s * 56], 8, r0)
                b.shape(
                    [84, 130 + s * 56, 62, 130 + s * 74, 26, 130 + s * 62, 40, 130 + s * 56, 24, 130 + s * 46, 56, 130 + s * 36], r0,
                    edge: (1.2, r1))
                for i in 0..<4 {
                    let x = 146 + CGFloat(i) * 13
                    b.stroke([x, 130 + s * 24, x + 6, 130 + s * 48, x + 22, 130 + s * 66], 3, r1)
                }
                b.stroke([112, 130 + s * 6, 70, 130 + s * 14, 20, 130 + s * 4], 1.2, r1)
                b.disc(118, 130 + s * 9, 3, nil, ink)
            }
            b.say("Homard bleu, cuit au court-bouillon", 246, 15, ink, "Baskerville-Italic")
            b.frame(8, 1, sepia)
        case "carreaux":
            b.all(col(0.93, 0.92, 0.88))
            let u = col(0.13, 0.27, 0.52), v = col(0.34, 0.50, 0.70)
            for j in 0..<4 {
                for i in 0..<3 {
                    let x = 47 + CGFloat(i) * 81, y = 46 + CGFloat(j) * 83
                    b.c.r(x - 39, y - 40, 78, 80, col(0.96, 0.96, 0.94))
                    b.c.setStrokeColor(col(0.70, 0.70, 0.68))
                    b.c.setLineWidth(1)
                    b.c.stroke(CGRect(x: x - 39, y: y - 40, width: 78, height: 80))
                    for (a, c) in [(CGFloat(-39), CGFloat(-40)), (39, -40), (39, 40), (-39, 40)] { b.ring(x + a, y + c, 14, nil, 3, v) }
                    switch (i + j * 2) % 5 {
                    case 0:
                        for k in 0..<8 { b.leaf(x, y, CGFloat(k) * F / 4, 25, 11, k % 2 == 0 ? u : v, nil) }
                        b.disc(x, y, 5, nil, cream)
                    case 1:
                        b.shape([x - 20, y + 8, x + 20, y + 8, x + 12, y + 18, x - 14, y + 18], u, soft: false)
                        b.shape([x - 2, y + 5, x - 2, y - 24, x + 18, y + 3], v, soft: false)
                        b.shape([x - 5, y + 5, x - 5, y - 18, x - 18, y + 3], u, soft: false)
                        b.stroke([x - 26, y + 22, x - 10, y + 20, x + 6, y + 23, x + 26, y + 20], 1.6, v)
                    case 2:
                        b.disc(x + 2, y, 15, 9, u)
                        b.disc(x - 14, y - 7, 6, nil, u)
                        b.shape([x + 14, y - 2, x + 28, y - 12, x + 26, y + 6], v)
                        b.stroke([x, y + 8, x - 1, y + 18], 1.5, u)
                        b.stroke([x - 20, y - 6, x - 25, y - 5], 2, v)
                    case 3:
                        b.ring(x, y, 22, nil, 3, u)
                        b.ring(x, y, 14, nil, 2, v)
                        for k in 0..<12 {
                            let a = CGFloat(k) * F / 6
                            b.disc(x + cos(a) * 18, y + sin(a) * 18, 2, nil, u)
                        }
                        b.disc(x, y, 5, nil, u)
                    default:
                        b.stroke([x, y + 24, x, y - 4], 2, v)
                        b.disc(x, y - 10, 10, 13, u)
                        b.leaf(x, y + 18, -2.5, 24, 9, v, nil)
                        b.leaf(x, y + 14, -0.6, 24, 9, v, nil)
                    }
                }
            }
        case "vases":
            b.paper(col(0.90, 0.86, 0.76))
            let ks = [col(0.66, 0.32, 0.18), sea, col(0.80, 0.62, 0.24), col(0.36, 0.42, 0.30), night, col(0.76, 0.70, 0.62)]
            for i in 0..<6 {
                let x = 78 + CGFloat(i % 2) * 100, y = 100 + CGFloat(i / 2) * 88,
                    s: [(CGFloat, CGFloat)] = [
                        [(9, -46), (8, -34), (26, -10), (22, 12), (11, 24)], [(16, -40), (10, -30), (13, -14), (30, 6), (15, 24)],
                        [(26, -20), (30, 0), (18, 18), (12, 24)], [(7, -50), (6, -22), (12, -8), (27, 8), (18, 24)],
                        [(20, -36), (24, -20), (24, 10), (17, 24)], [(12, -44), (20, -32), (10, -20), (24, 2), (12, 24)]
                    ][i]
                var v: [CGFloat] = []
                for p in s { v += [x + p.0, y + p.1] }
                for p in s.reversed() { v += [x - p.0, y + p.1] }
                b.shape(v, ks[i])
                b.stroke([x - s[2].0 * 0.55, y + s[2].1 - 6, x - s[2].0 * 0.6, y + s[2].1 + 10], 3, col(1, 1, 1, 0.35))
                b.stroke([x - 34, y + 25, x + 34, y + 25], 1, sepia, soft: false)
            }
            b.say("FORMES ET ÉMAUX", 326, 15, ink, "GillSans-SemiBold")
            b.frame(9, 1.2, ink)
        case "patron":
            b.paper(col(0.88, 0.80, 0.64))
            b.shape([62, 60, 92, 44, 124, 62, 128, 150, 126, 250, 56, 254, 60, 150], col(0.94, 0.89, 0.76), edge: (1.6, ink))
            b.shape([92, 44, 124, 62, 106, 150, 98, 92], col(0.86, 0.78, 0.62), edge: (1, ink))
            b.stroke([72, 176, 100, 180], 2, ink)
            b.shape([152, 74, 176, 56, 206, 74, 214, 160, 200, 250, 166, 250, 156, 160], col(0.94, 0.89, 0.76), edge: (1.6, ink))
            b.c.setLineDash(phase: 0, lengths: [4, 3])
            b.stroke([68, 66, 66, 150, 62, 248], 1, brick)
            b.stroke([160, 80, 164, 160, 172, 246], 1, brick)
            b.stroke([56, 160, 126, 160], 1, brick, soft: false)
            b.c.setLineDash(phase: 0, lengths: [])
            for (x, y, s) in [(CGFloat(90), CGFloat(272), "52"), (40, 160, "71"), (182, 272, "44"), (232, 160, "63")] {
                b.say(s, y, 12, ink, "Baskerville-Italic", x: x)
            }
            b.stroke([56, 262, 126, 262], 1, ink, soft: false)
            b.stroke([160, 262, 206, 262], 1, ink, soft: false)
            b.say("VESTON DROIT, DEUX BOUTONS", 316, 13, ink, "Copperplate-Bold")
            b.frame(9, 1, sepia)
        case "draps":
            b.all(col(0.88, 0.85, 0.77))
            let ks = [
                col(0.16, 0.20, 0.30), col(0.42, 0.36, 0.28), col(0.26, 0.30, 0.24), col(0.36, 0.14, 0.13), col(0.56, 0.54, 0.50),
                col(0.20, 0.19, 0.19)
            ]
            for i in 0..<6 {
                let x = 24 + CGFloat(i % 2) * 108, y = 26 + CGFloat(i / 2) * 92, k = ks[i]
                b.c.saveGState()
                b.c.clip(to: CGRect(x: x, y: y, width: 100, height: 80))
                b.c.r(x, y, 100, 80, k)
                let hi = col(1, 1, 1, 0.20), lo = col(0, 0, 0, 0.26)
                switch i {
                case 0: for q in 0..<12 { b.c.r(x + CGFloat(q) * 9, y, 1.2, 80, hi) }
                case 1:
                    for q in 0..<14 {
                        for p in 0..<14 {
                            let s: CGFloat = p % 2 == 0 ? 1 : -1
                            b.stroke(
                                [x + CGFloat(p) * 8, y + CGFloat(q) * 7 + s * 3, x + CGFloat(p) * 8 + 8, y + CGFloat(q) * 7 - s * 3], 1.4,
                                hi, soft: false)
                        }
                    }
                case 2:
                    for q in 0..<7 {
                        b.c.r(x + CGFloat(q) * 17, y, 6, 80, lo)
                        b.c.r(x, y + CGFloat(q) * 17, 100, 6, lo)
                        b.c.r(x + CGFloat(q) * 17 + 11, y, 1, 80, col(0.85, 0.55, 0.25, 0.6))
                    }
                case 3:
                    for q in 0..<9 {
                        for p in 0..<11 {
                            b.disc(x + CGFloat(p) * 10 + (q % 2 == 0 ? 0 : 5), y + CGFloat(q) * 9.5, 1.5, nil, col(0.95, 0.88, 0.70, 0.8))
                        }
                    }
                case 4:
                    for q in 0..<9 {
                        for p in 0..<11 { if (p + q) % 2 == 0 { b.c.r(x + CGFloat(p) * 10, y + CGFloat(q) * 10, 10, 10, lo) } }
                    }
                default: for q in 0..<30 { b.stroke([x + CGFloat(q) * 7 - 90, y + 80, x + CGFloat(q) * 7, y], 1.2, hi, soft: false) }
                }
                b.c.restoreGState()
                var z = x
                while z < x + 100 {
                    b.shape([z, y + 80, z + 4, y + 84, z + 8, y + 80], k, soft: false)
                    z += 8
                }
            }
            b.say("draps de laine", 324, 17, ink, "Copperplate")
        case "croquis":
            b.all(col(0.95, 0.94, 0.91))
            let k = col(0.10, 0.09, 0.10)
            b.shape([104, 118, 126, 108, 150, 116, 146, 160, 168, 262, 88, 264, 112, 160], col(0.80, 0.34, 0.24, 0.85))
            b.stroke([128, 60, 118, 70, 120, 88, 132, 92, 140, 80, 138, 64], 1.8, k)
            b.stroke([112, 68, 120, 52, 142, 54, 146, 72], 7, k)
            b.stroke([129, 92, 128, 108], 2, k)
            b.stroke([104, 118, 86, 150, 92, 186], 2, k)
            b.stroke([150, 116, 170, 140, 150, 170], 2, k)
            b.stroke([112, 160, 146, 160], 2.4, k)
            b.stroke([112, 160, 100, 220, 88, 264], 1.8, k)
            b.stroke([146, 160, 158, 214, 168, 262], 1.8, k)
            b.stroke([124, 164, 118, 262], 1, k)
            b.stroke([136, 164, 144, 262], 1, k)
            b.stroke([116, 264, 112, 300, 104, 306], 2, k)
            b.stroke([140, 264, 144, 298, 154, 306], 2, k)
            b.stroke([182, 300, 206, 288, 222, 302], 1.4, k)
            b.say("automne", 40, 17, k, "Didot-Italic", x: 200)
        case "formes":
            b.all(col(0.91, 0.87, 0.80))
            b.shape([40, 90, 100, 40, 170, 70, 180, 140, 110, 176, 46, 150], col(0.74, 0.42, 0.28))
            b.shape([110, 150, 190, 130, 224, 190, 190, 260, 120, 240], col(0.22, 0.28, 0.30))
            b.disc(92, 232, 44, 40, col(0.86, 0.68, 0.42))
            b.disc(188, 78, 22, nil, cream)
            b.stroke([30, 300, 90, 270, 150, 296, 228, 262], 3, ink)
            b.stroke([58, 60, 96, 130, 160, 170, 214, 250], 1.6, ink)
        case "oranges":
            b.sky(col(0.13, 0.32, 0.52), col(0.42, 0.66, 0.74), 0, 170)
            b.shape([-10, 170, 80, 128, 170, 150, 250, 116, 360, 160, 360, 270, -10, 270], col(0.22, 0.42, 0.26))
            for (x, y, s) in [(CGFloat(78), CGFloat(176), CGFloat(46)), (152, 192, 42), (34, 216, 36)] {
                b.disc(x, y, s, nil, col(0.80, 0.36, 0.06))
                b.disc(x - s * 0.10, y - s * 0.10, s * 0.86, nil, col(0.94, 0.53, 0.11))
                b.disc(x - s * 0.34, y - s * 0.38, s * 0.24, s * 0.16, col(0.99, 0.82, 0.48))
                for _ in 0..<24 {
                    let a = b.n(0, 6.28), q = b.n(0.2, 0.9) * s
                    b.disc(x + cos(a) * q, y + sin(a) * q, 0.9, nil, col(0.70, 0.32, 0.05, 0.6))
                }
            }
            b.leaf(84, 132, -0.5, 50, 20, leafy, moss)
            b.leaf(80, 132, -2.4, 44, 18, col(0.24, 0.40, 0.14), moss)
            b.shape([200, 60, 330, 44, 330, 100, 200, 112], brick, soft: false)
            b.say("SOLEILLE", 92, 26, cream, "Futura-Bold", x: 265, max: 116)
            b.say("oranges douces", 230, 23, cream, "SnellRoundhand-Bold", x: 258, max: 140)
        case "saisons":
            b.paper()
            b.say("LES SAISONS", 34, 20, moss, "AmericanTypewriter-Bold")
            for i in 0..<12 {
                let x = 24 + CGFloat(i % 3) * 71, y = 48 + CGFloat(i / 3) * 70
                b.c.r(x, y, 66, 64, [col(0.86, 0.90, 0.92), col(0.86, 0.91, 0.76), col(0.97, 0.90, 0.66), col(0.93, 0.80, 0.62)][i / 3])
                let u = x + 33, v = y + 34
                switch i {
                case 0:
                    b.stroke([u - 6, v + 14, u + 2, v - 16], 7, cream)
                    b.stroke([u + 2, v - 10, u + 9, v - 24], 6, leafy)
                case 1:
                    b.disc(u, v, 17, 15, col(0.42, 0.20, 0.40))
                    b.disc(u, v, 9, 8, col(0.66, 0.40, 0.62))
                case 2:
                    b.disc(u, v + 2, 16, 14, cream)
                    b.leaf(u, v + 12, -2.3, 28, 15, leafy, moss)
                    b.leaf(u, v + 12, -0.85, 28, 15, leafy, moss)
                case 3:
                    for k in 0..<4 {
                        b.stroke([u - 12 + CGFloat(k) * 8, v + 16, u - 10 + CGFloat(k) * 7, v - 12], 4, col(0.50, 0.64, 0.30))
                    }
                case 4:
                    b.shape([u, v + 17, u - 14, v - 2, u, v - 10, u + 14, v - 2], brick)
                    b.leaf(u, v - 8, -2.6, 14, 8, leafy, nil)
                    b.leaf(u, v - 8, -0.5, 14, 8, leafy, nil)
                case 5:
                    b.disc(u - 7, v + 5, 8, nil, brick)
                    b.disc(u + 9, v + 3, 8, nil, brick)
                    b.stroke([u - 6, v - 3, u + 2, v - 18, u + 8, v - 5], 1.6, moss)
                case 6:
                    b.disc(u, v, 17, 15, col(0.82, 0.18, 0.10))
                    b.leaf(u, v - 12, -0.3, 12, 6, moss, nil)
                    b.leaf(u, v - 12, 3.4, 12, 6, moss, nil)
                case 7:
                    b.stroke([u - 10, v + 12, u + 2, v, u + 8, v - 12], 14, col(0.32, 0.13, 0.36))
                    b.disc(u + 10, v - 16, 5, 4, leafy)
                case 8:
                    b.disc(u, v + 3, 14, 15, col(0.36, 0.16, 0.40))
                    b.stroke([u, v - 10, u + 3, v - 20], 2, sepia)
                case 9:
                    b.disc(u, v + 4, 19, 14, col(0.88, 0.48, 0.12))
                    b.disc(u, v + 4, 9, 14, col(0.93, 0.58, 0.20))
                    b.c.r(u - 2, v - 16, 5, 8, moss)
                case 10:
                    b.shape([u - 16, v, u, v - 14, u + 16, v], sepia)
                    b.c.r(u - 5, v, 10, 15, cream)
                default: for k in 0..<3 { b.leaf(u, v + 16, -F / 2 + CGFloat(k - 1) * 0.5, 34, 13, col(0.90, 0.88, 0.64), leafy) }
                }
                b.say(
                    ["jan", "fév", "mar", "avr", "mai", "juin", "juil", "août", "sept", "oct", "nov", "déc"][i], y + 11, 10, ink,
                    "AmericanTypewriter", x: x + 13)
            }
            b.frame(9, 1.4, moss)
        case "poires":
            b.paper()
            for (x, y, s, k) in [(CGFloat(94), CGFloat(150), CGFloat(1.1), col(0.72, 0.70, 0.26)), (166, 176, 1, col(0.80, 0.60, 0.24))] {
                b.shape(
                    [
                        x, y - 62 * s, x + 18 * s, y - 36 * s, x + 36 * s, y + 10 * s, x + 26 * s, y + 44 * s, x, y + 50 * s, x - 26 * s,
                        y + 44 * s, x - 36 * s, y + 10 * s, x - 18 * s, y - 36 * s
                    ], k, edge: (1.2, sepia))
                b.disc(x + 14 * s, y + 14 * s, 15 * s, 22 * s, col(0.82, 0.40, 0.20, 0.35))
                for _ in 0..<60 { b.disc(x + b.n(-24, 24) * s, y + b.n(-20, 38) * s, 0.8, nil, sepia.copy(alpha: 0.6)!) }
                b.stroke([x, y - 60 * s, x + 4, y - 80 * s, x + 14, y - 92 * s], 3, sepia)
                b.leaf(x + 8, y - 84 * s, 0.2, 48, 22, leafy, moss)
            }
            b.shape([60, 262, 84, 238, 108, 262, 96, 288, 72, 288], col(0.95, 0.91, 0.74), edge: (1, sepia))
            b.disc(80, 270, 2.4, 4, sepia)
            b.disc(89, 270, 2.4, 4, sepia)
            b.say("Poire de curé", 320, 19, ink, "Baskerville-Italic")
            b.frame(9, 1, sepia)
        case "riviere":
            b.sky(col(0.66, 0.70, 0.70), col(0.93, 0.84, 0.66), 0, 130)
            b.dabs(90, 0, w, 8, 100, [col(0.80, 0.80, 0.76), col(0.90, 0.82, 0.68), col(0.56, 0.62, 0.66)], 40, 12, alpha: 0.35)
            b.shape([-10, 138, 70, 112, 150, 126, 230, 108, 360, 130, 360, 170, -10, 170], col(0.36, 0.40, 0.36))
            b.sky(col(0.62, 0.66, 0.60), col(0.26, 0.31, 0.28), 146, 256)
            b.dabs(130, 0, w, 150, 252, [col(0.86, 0.80, 0.64), col(0.40, 0.46, 0.42), col(0.22, 0.26, 0.24)], 34, 4, alpha: 0.35)
            b.shape([-10, 160, 60, 158, 130, 186, 96, 220, -10, 256], col(0.30, 0.29, 0.16))
            for (x, s) in [(CGFloat(36), CGFloat(1.2)), (76, 0.9)] {
                b.stroke([x, 184, x + 3, 130, x - 4, 90 - s * 10], 7 * s, col(0.18, 0.13, 0.08))
                b.dabs(
                    120, x - 34 * s, x + 26 * s, 40, 122, [col(0.22, 0.25, 0.12), col(0.36, 0.36, 0.16), col(0.50, 0.42, 0.18)], 13, 7,
                    tilt: 1.2, alpha: 0.7)
            }
            b.shape([214, 186, 268, 186, 258, 196, 222, 196], col(0.16, 0.12, 0.10), soft: false)
            b.stroke([238, 186, 240, 168], 5, col(0.16, 0.12, 0.10))
            b.disc(240, 164, 4, nil, col(0.70, 0.50, 0.36))
            b.c.r(0, 0, w, h, col(0.42, 0.28, 0.08, 0.16))
        case "dame":
            b.all(col(0.15, 0.12, 0.09))
            b.dabs(80, 0, w, 0, h, [col(0.24, 0.19, 0.12), col(0.12, 0.10, 0.08), col(0.30, 0.22, 0.13)], 50, 20, tilt: 1, alpha: 0.35)
            b.shape([40, 341, 52, 262, 96, 232, 116, 214, 146, 214, 166, 232, 206, 262, 222, 341], col(0.16, 0.24, 0.26))
            b.shape([98, 236, 116, 210, 146, 210, 164, 236, 130, 268], col(0.84, 0.66, 0.52))
            b.shape([94, 130, 100, 92, 130, 74, 164, 94, 168, 136, 158, 176, 132, 196, 108, 176], col(0.86, 0.68, 0.54))
            b.shape(
                [88, 160, 82, 104, 104, 66, 140, 54, 176, 78, 182, 130, 172, 166, 164, 120, 146, 96, 116, 100, 100, 122],
                col(0.20, 0.11, 0.07))
            b.dabs(40, 134, 164, 100, 186, [col(0.70, 0.48, 0.34)], 16, 7, tilt: 1.4, alpha: 0.18)
            for s in [CGFloat(-1), 1] {
                let x = 130 + s * 17
                b.shape([x - 8, 134, x, 129, x + 8, 134, x, 138], cream)
                b.disc(x + 1, 133.5, 3.4, nil, col(0.20, 0.14, 0.09))
                b.stroke([x - 9, 122, x, 118, x + 9, 122], 2, col(0.24, 0.13, 0.08))
            }
            b.stroke([133, 134, 137, 154, 130, 159], 1.8, col(0.66, 0.44, 0.32))
            b.shape([118, 172, 130, 168, 143, 172, 130, 179], col(0.66, 0.24, 0.20))
            for i in 0..<9 {
                let t = CGFloat(i) / 8 * 2 - 1
                b.disc(131 + t * 30, 236 + (1 - t * t) * 14, 3.4, nil, cream)
            }
            b.c.r(0, 0, w, h, col(0.45, 0.28, 0.06, 0.12))
        case "voiles":
            b.sky(col(0.40, 0.46, 0.52), col(0.84, 0.76, 0.62), 0, 160)
            b.dabs(80, 0, w, 6, 120, [col(0.30, 0.36, 0.42), col(0.76, 0.72, 0.64), col(0.92, 0.84, 0.70)], 50, 16, alpha: 0.4)
            b.sky(col(0.30, 0.42, 0.44), col(0.08, 0.16, 0.20), 156, 256)
            b.shape([112, 168, 238, 166, 222, 192, 130, 194], col(0.16, 0.10, 0.07), soft: false)
            for (x, t) in [(CGFloat(146), CGFloat(60)), (180, 40), (212, 66)] {
                b.stroke([x, 168, x, t - 8], 2, col(0.16, 0.10, 0.07), soft: false)
                for k in 0..<3 {
                    let y0 = t + CGFloat(k) * 32, q = 11 + CGFloat(k) * 4
                    b.shape([x - q, y0, x + q, y0, x + q + 6, y0 + 28, x - q + 6, y0 + 28], col(0.92, 0.86, 0.72))
                    b.stroke([x + q - 4, y0 + 2, x + q + 2, y0 + 26], 2, col(0.70, 0.62, 0.48))
                }
            }
            b.dabs(
                150, 0, w, 172, 254, [col(0.60, 0.68, 0.66), col(0.12, 0.24, 0.28), col(0.86, 0.84, 0.76)], 36, 4, tilt: -0.1, alpha: 0.45)
            b.c.r(0, 0, w, h, col(0.42, 0.28, 0.08, 0.14))
        case "fruits":
            b.all(col(0.13, 0.10, 0.07))
            b.c.r(0, 176, w, 80, col(0.34, 0.20, 0.10))
            b.dabs(60, 0, w, 180, 252, [col(0.46, 0.29, 0.15), col(0.24, 0.14, 0.07)], 60, 6, alpha: 0.4)
            b.shape([44, 196, 52, 120, 66, 98, 66, 60, 94, 60, 94, 98, 110, 120, 116, 196], col(0.30, 0.36, 0.34))
            b.stroke([64, 120, 60, 180], 7, col(0.62, 0.68, 0.62, 0.7))
            b.disc(214, 190, 88, 20, col(0.66, 0.56, 0.40))
            for (x, y, a, k) in [
                (CGFloat(168), CGFloat(166), CGFloat(25), col(0.62, 0.14, 0.08)), (212, 160, 28, col(0.76, 0.56, 0.18)),
                (256, 168, 24, col(0.60, 0.22, 0.10)), (190, 138, 22, col(0.48, 0.44, 0.14))
            ] {
                b.disc(x, y, a, nil, k)
                b.disc(x + a * 0.3, y + a * 0.25, a * 0.7, nil, col(0, 0, 0, 0.22))
                b.disc(x - a * 0.36, y - a * 0.4, a * 0.26, a * 0.18, col(1, 0.95, 0.80, 0.75))
            }
            for i in 0..<12 {
                b.disc(272 + CGFloat(i % 4) * 11, 176 + CGFloat(i / 4) * 9, 7, nil, col(0.20, 0.10, 0.22))
                b.disc(270 + CGFloat(i % 4) * 11, 173 + CGFloat(i / 4) * 9, 2, nil, col(0.76, 0.70, 0.84, 0.8))
            }
            b.shape([10, 210, 90, 204, 130, 222, 60, 250, 0, 250], col(0.84, 0.78, 0.66))
            b.c.r(0, 0, w, h, col(0.42, 0.26, 0.06, 0.12))
        case "ondes":
            b.all(ink)
            for i in 0..<16 {
                let a = CGFloat(i)
                b.ring(128, 150, 8 + a * 8.4, nil, 4.4, [col(0.93, 0.62, 0.18), col(0.86, 0.30, 0.14), col(0.92, 0.86, 0.68), sea][i % 4])
            }
            b.c.r(0, 150, w, 8, ink)
            b.c.r(0, 170, w, 5, ink)
            b.c.r(0, 126, w, 5, ink)
            b.say("LES REMOUS", 312, 31, cream, "Futura-Bold")
            b.say("en concert, salle des Lilas", 330, 11, cream, "Futura-Medium")
        case "trompette":
            b.all(sea)
            b.shape([0, 0, 120, 0, 40, 341, 0, 341], col(0.90, 0.70, 0.24), soft: false)
            let g = col(0.96, 0.84, 0.44)
            b.stroke([44, 176, 180, 130], 9, g, soft: false)
            b.shape([176, 122, 216, 84, 232, 132, 186, 142], g)
            b.disc(224, 108, 9, 26, col(0.66, 0.44, 0.12))
            b.stroke([84, 164, 96, 192, 134, 180, 128, 150], 6, g)
            for i in 0..<3 {
                let x = 100 + CGFloat(i) * 13, y = 157 - CGFloat(i) * 4.4
                b.stroke([x, y - 20, x + 6, y + 14], 5, g, soft: false)
            }
            b.disc(42, 177, 8, nil, g)
            b.say("minuit", 270, 48, cream, "Phosphate-Solid")
            b.say("quintette Aubier", 300, 18, cream, "Futura-Medium")
        case "soleil":
            b.all(col(0.95, 0.80, 0.40))
            for i in 0..<24 {
                let a = CGFloat(i) * F / 12, q = a + F / 24
                b.shape(
                    [128, 170, 128 + cos(a) * 330, 170 + sin(a) * 330, 128 + cos(q) * 330, 170 + sin(q) * 330],
                    i % 2 == 0 ? col(0.90, 0.44, 0.18) : col(0.93, 0.58, 0.22), soft: false)
            }
            b.disc(128, 170, 60, nil, col(0.98, 0.90, 0.62))
            b.disc(128, 170, 46, nil, ink)
            b.ring(128, 170, 38, nil, 1, col(0.4, 0.4, 0.4))
            b.ring(128, 170, 30, nil, 1, col(0.4, 0.4, 0.4))
            b.disc(128, 170, 15, nil, brick)
            b.disc(128, 170, 3, nil, cream)
            b.say("FACE B", 56, 44, ink, "Phosphate-Solid")
            b.say("été 33 tours", 316, 24, ink, "Futura-Bold")
        case "timbres":
            b.all(col(0.20, 0.17, 0.16))
            for i in 0..<9 {
                let x = 22 + CGFloat(i % 3) * 74, y = 24 + CGFloat(i / 3) * 98
                for k in 0..<9 {
                    b.disc(x + CGFloat(k) * 8, y, 2.6, nil, cream)
                    b.disc(x + CGFloat(k) * 8, y + 84, 2.6, nil, cream)
                }
                b.c.r(x, y, 64, 84, cream)
                let k = [brick, sea, moss, night, col(0.74, 0.50, 0.16), col(0.46, 0.22, 0.36), sea, brick, moss][i]
                b.c.r(x + 5, y + 5, 54, 74, k)
                let u = x + 32, v = y + 38
                switch i % 4 {
                case 0:
                    b.disc(u, v - 8, 9, 11, cream)
                    b.shape([u - 18, v + 24, u - 10, v + 6, u + 10, v + 6, u + 18, v + 24], cream)
                case 1:
                    b.shape([u - 20, v + 10, u + 20, v + 10, u + 12, v + 20, u - 14, v + 20], cream, soft: false)
                    b.shape([u, v + 6, u, v - 26, u + 18, v + 4], cream, soft: false)
                case 2:
                    b.shape([u - 6, v + 22, u - 3, v - 18, u + 3, v - 18, u + 6, v + 22], cream, soft: false)
                    b.disc(u, v - 22, 5, nil, cream)
                    b.stroke([u + 7, v - 24, u + 22, v - 30], 1.6, cream)
                    b.stroke([u - 7, v - 24, u - 22, v - 30], 1.6, cream)
                default: for q in 0..<6 { b.leaf(u, v, CGFloat(q) * F / 3, 20, 11, cream, nil) }
                }
                b.say(["20c", "50c", "1f", "2f", "30c", "80c", "5f", "10c", "3f"][i], y + 73, 11, cream, "Didot-Bold", x: x + 46)
            }
            b.say("timbres & cartes", 330, 15, cream, "Futura-Medium")
        case "course":
            b.all(col(0.93, 0.86, 0.70))
            b.c.r(0, 176, w, 80, col(0.36, 0.50, 0.28))
            b.c.r(0, 172, w, 5, cream)
            for (i, x) in [CGFloat(60), 158, 250].enumerated() {
                let y = 128 + CGFloat(i % 2) * 8, k = [col(0.42, 0.20, 0.10), ink, col(0.62, 0.36, 0.18)][i],
                    j = [brick, col(0.90, 0.70, 0.20), sea][i]
                b.shape(
                    [
                        x - 34, y, x - 22, y - 12, x + 18, y - 10, x + 36, y - 30, x + 48, y - 26, x + 56, y - 16, x + 44, y - 14, x + 30,
                        y + 8, x - 22, y + 12
                    ], k)
                for (a, c, d, e) in [
                    (CGFloat(-26), CGFloat(8), CGFloat(-52), CGFloat(34)), (-18, 10, -36, 42), (24, 8, 52, 24), (18, 8, 44, 38)
                ] { b.stroke([x + a, y + c, x + (a + d) / 2 + 3, y + (c + e) / 2 - 3, x + d, y + e], 5, k) }
                b.stroke([x - 34, y - 2, x - 56, y - 4], 5, k)
                b.stroke([x + 2, y - 8, x + 6, y - 28, x + 22, y - 34], 8, j)
                b.disc(x + 28, y - 40, 7, nil, j)
            }
            b.say("GRAND PRIX DES MARRONNIERS", 44, 20, night, "AvenirNextCondensed-Heavy")
            b.small(110, 218, 120, 3, cream, 8)
        case "pivoine":
            b.paper()
            b.stroke([128, 300, 122, 230, 130, 150], 3.4, moss)
            b.leaf(124, 240, -2.6, 84, 30, leafy, moss)
            b.leaf(126, 226, -0.5, 88, 30, col(0.30, 0.42, 0.20), moss)
            b.leaf(124, 262, 0.1, 66, 22, leafy, moss)
            for (q, m, s, k) in [
                (CGFloat(58), 11, CGFloat(40), col(0.80, 0.42, 0.52)), (44, 10, 36, col(0.87, 0.54, 0.62)),
                (30, 9, 32, col(0.92, 0.66, 0.72)), (16, 7, 26, col(0.95, 0.77, 0.80))
            ] {
                for i in 0..<m {
                    let a = CGFloat(i) / CGFloat(m) * 2 * F + q
                    b.leaf(130 + cos(a) * q * 0.24, 116 + sin(a) * q * 0.22, a, q * 1.12, s, k, col(0.70, 0.30, 0.42, 0.5))
                }
            }
            for _ in 0..<16 { b.disc(130 + b.n(-9, 9), 116 + b.n(-8, 8), 1.8, nil, col(0.93, 0.78, 0.30)) }
            b.say("Pivoine de Chine", 322, 19, ink, "Baskerville-Italic")
            b.frame(9, 1, moss)
        case "tulipes":
            b.paper(col(0.93, 0.93, 0.86))
            for (i, x) in [CGFloat(70), 128, 188].enumerated() {
                let y = [CGFloat(118), 84, 124][i], k = [col(0.80, 0.20, 0.14), col(0.92, 0.70, 0.22), col(0.48, 0.20, 0.42)][i],
                    d = [col(0.56, 0.10, 0.08), col(0.74, 0.46, 0.10), col(0.30, 0.10, 0.28)][i]
                b.stroke([128 + (x - 128) * 0.3, 300, x + (x - 128) * -0.1, 220, x, y + 34], 3.4, leafy)
                b.leaf(x - 3, y, -1.72, 46, 26, d, nil)
                b.shape(
                    [
                        x - 24, y + 4, x - 20, y - 36, x - 6, y - 14, x, y - 44, x + 7, y - 14, x + 21, y - 36, x + 24, y + 4, x + 12,
                        y + 32, x - 12, y + 32
                    ], k, edge: (1, d))
                b.stroke([x, y - 40, x - 2, y + 26], 1, d)
                b.stroke([x - 14, y - 20, x - 10, y + 22], 0.8, d)
                b.stroke([x + 14, y - 20, x + 10, y + 22], 0.8, d)
                b.leaf(x, 286, -1.85 + CGFloat(i) * 0.3, 120, 17, i == 1 ? leafy : col(0.30, 0.44, 0.26), moss)
            }
            b.say("Tulipes", 322, 19, ink, "Baskerville-Italic")
            b.frame(9, 1, moss)
        default: b.paper()
        }
    }
}
extension CGContext {
    /// the bow of an old key: three rings
    func c_clover(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ k: CGColor) {
        setStrokeColor(k)
        setLineWidth(4)
        for (u, v) in [(CGFloat(-a), CGFloat(0)), (a, 0), (0, -a)] {
            strokeEllipse(in: CGRect(x: x + u - 6, y: y + v - 6, width: 12, height: 12))
        }
    }
}

import AppKit
import simd

/// Everything with print on it that stands in the shop windows: one picture of 2048 x 2048 and one of 2048 x 1024, cut into rows.
enum Print: Int {
    case cover, spine, press, board, poster, label, price, paper, art, sleeve, menu, hours, tag
    /// the second picture holds what came later: record sleeves, more boards, opening hours, price tags
    var second: Bool { rawValue >= Print.sleeve.rawValue }
    var ink: M { second ? .prints : .wares }
    /// row top, row height, piece width, pieces, first piece's left edge
    var row: (y: Int, h: Int, w: Int, n: Int, x: Int) {
        switch self {
        case .cover: return (0, 352, 256, 16, 0)
        case .spine: return (704, 256, 32, 64, 0)
        case .press: return (960, 256, 204, 10, 0)
        case .board: return (1216, 256, 256, 3, 0)
        case .poster: return (1216, 256, 256, 5, 768)
        case .label: return (1472, 192, 204, 10, 0)
        case .price: return (1664, 128, 170, 12, 0)
        case .paper: return (1792, 256, 256, 4, 0)
        case .art: return (1792, 256, 256, 4, 1024)
        case .sleeve: return (0, 256, 256, 16, 0)
        case .menu: return (512, 256, 256, 4, 0)
        case .hours: return (512, 256, 256, 4, 1024)
        case .tag: return (768, 128, 170, 24, 0)
        }
    }
    func at(_ i: Int) -> (x: Int, y: Int) {
        let r = row, per = self == .cover || self == .sleeve ? 8 : (self == .tag ? 12 : r.n), k = ((i % r.n) + r.n) % r.n
        return (r.x + k % per * r.w, r.y + k / per * r.h)
    }
    /// corners bottom left, bottom right, top right, top left, as `Mesh.quad` wants them
    func uv(_ i: Int, inset e: Float, _ n: Int) -> (V2, V2, V2, V2) {
        let r = row, p = at(i), S = V2(2048, second ? 1024 : 2048), a = V2(Float(p.x) + e, Float(p.y) + e) / S,
            b = V2(Float(p.x + r.w * n) - e, Float(p.y + r.h) - e) / S
        return (V2(a.x, b.y), b, V2(b.x, a.y), a)
    }
}
extension Mesh {
    /// a printed sheet, given by its lower left corner, its width along `x` and its height along `y`
    func card(_ o: V3, _ x: V3, _ y: V3, _ p: Print, _ i: Int, _ c: V3 = V3(1, 1, 1), span: Int = 1) {
        quad(o, o + x, o + x + y, o + y, p.ink, c, uv: p.uv(i, span))
    }
}
extension Print { func uv(_ i: Int, _ n: Int = 1) -> (V2, V2, V2, V2) { uv(i, inset: 1.5, n) } }

extension Textures {
    func goods() -> CGImage {
        var r = RNG(4711)
        typealias F = CGFloat
        let
            ink: [CGColor] = [
                col(0.10, 0.10, 0.12), col(0.50, 0.08, 0.10), col(0.08, 0.20, 0.36), col(0.10, 0.28, 0.20), col(0.36, 0.20, 0.10)
            ],
            paper: [CGColor] = [col(0.95, 0.92, 0.83), col(0.97, 0.96, 0.93), col(0.90, 0.86, 0.74), col(0.93, 0.89, 0.86)]
        let hue: [CGColor] = [
            col(0.72, 0.16, 0.12), col(0.10, 0.30, 0.46), col(0.90, 0.70, 0.22), col(0.16, 0.38, 0.28), col(0.86, 0.48, 0.18),
            col(0.36, 0.18, 0.34), col(0.12, 0.13, 0.17), col(0.62, 0.70, 0.72), col(0.84, 0.58, 0.56), col(0.42, 0.50, 0.24)
        ]
        let fonts = ["Didot", "Baskerville", "Futura-Medium", "AvenirNext-DemiBold", "HoeflerText-Regular", "GillSans"]
        let titles = [
            ("Le vent des quais", "A. Morvan"), ("Trois hivers", "L. Castagne"), ("La maison jaune", "É. Tilleul"),
            ("Marée basse", "J. Kerlou"), ("Nocturnes", "P. Azur"), ("L'herbier", "M. Sauvage"), ("Un été sans toi", "C. Lormeau"),
            ("Paris à pied", "H. Garance"), ("Le chat gris", "N. Bélier"), ("Cuisine de mai", "O. Laurier"), ("Les absents", "V. Mercœur"),
            ("Atlas des pluies", "R. Sénart"), ("Petite ourse", "I. Fauvel"), ("Lettres à Zélie", "G. Moineau"), ("Ombres", "T. Vasseur"),
            ("Le dernier bac", "S. Aubrac-Lune")
        ]
        return tex(2048, 2048) { c in
            c.r(0, 0, 2048, 2048, col(0.9, 0.9, 0.88))
            func at(_ p: Print, _ i: Int, _ d: (F, F) -> Void) {
                let q = p.at(i), w = F(p.row.w), h = F(p.row.h)
                c.saveGState()
                c.clip(to: CGRect(x: F(q.x), y: F(q.y), width: w, height: h))
                c.translateBy(x: F(q.x), y: F(q.y))
                d(w, h)
                c.restoreGState()
            }
            // a small invented picture: landscape, still life, figure or plain shapes
            func scene(_ x: F, _ y: F, _ w: F, _ h: F, _ k: Int) {
                c.saveGState()
                c.clip(to: CGRect(x: x, y: y, width: w, height: h))
                let a = r.pick(hue), b = r.pick(hue),
                    g = CGGradient(colorsSpace: nil, colors: [r.pick(paper), a] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(g, start: CGPoint(x: x, y: y), end: CGPoint(x: x, y: y + h), options: [])
                switch k % 5 {
                case 0:
                    for i in 0..<5 {
                        c.beginPath()
                        c.move(to: CGPoint(x: x, y: y + h))
                        var q = x
                        let base = y + h * (0.42 + 0.12 * F(i))
                        while q <= x + w + 9 {
                            c.addLine(to: CGPoint(x: q, y: base + F(r.r(-1, 1)) * h * 0.035))
                            q += w / 14
                        }
                        c.addLine(to: CGPoint(x: x + w, y: y + h))
                        c.closePath()
                        c.setFillColor((i % 2 == 0 ? a : b).copy(alpha: 0.55)!)
                        c.fillPath()
                    }
                    c.ell(x + w * 0.62, y + h * 0.16, w * 0.17, w * 0.17, col(0.98, 0.90, 0.70))
                case 1:
                    c.ell(x + w * 0.25, y + h * 0.42, w * 0.3, w * 0.3, b)
                    c.ell(x + w * 0.45, y + h * 0.5, w * 0.24, w * 0.24, r.pick(hue))
                    c.r(x, y + h * 0.72, w, h * 0.3, r.pick(hue))
                    c.r(x + w * 0.62, y + h * 0.28, w * 0.10, h * 0.46, col(0.16, 0.24, 0.17))
                case 2:
                    c.ell(x + w * 0.36, y + h * 0.16, w * 0.26, w * 0.31, col(0.86, 0.68, 0.55))
                    c.ell(x + w * 0.18, y + h * 0.48, w * 0.64, h * 0.9, b)
                    c.ell(x + w * 0.34, y + h * 0.11, w * 0.30, w * 0.17, col(0.20, 0.13, 0.09))
                case 3:
                    for _ in 0..<9 {
                        let s = F(r.r(0.08, 0.4)) * w
                        c.ell(x + F(r.f()) * w - s / 2, y + F(r.f()) * h - s / 2, s, s, r.pick(hue).copy(alpha: 0.7)!)
                    }
                default: for i in 0..<6 { c.r(x + w * F(i) / 6, y + h * F(r.r(0.25, 0.65)), w / 6.6, h, r.pick(hue)) }
                }
                for _ in 0..<160 {
                    let s = F(r.r(1, 5))
                    c.r(x + F(r.f()) * w, y + F(r.f()) * h, s * 2, s, (r.chance(0.5) ? a : b).copy(alpha: 0.16)!)
                }
                c.restoreGState()
            }
            func lines(_ x: F, _ y: F, _ w: F, _ n: Int, _ dy: F, _ k: CGColor, _ t: F = 2) {
                for i in 0..<n {
                    var q = x
                    let e = x + w * F(i == n - 1 ? 0.6 : r.r(0.85, 1))
                    while q < e {
                        let l = F(r.r(6, 22)) * t * 0.5
                        c.r(q, y + F(i) * dy, min(l, e - q), t, k)
                        q += l + t * 2
                    }
                }
            }
            func hand(_ x: F, _ y: F, _ w: F, _ k: CGColor, _ s: F = 1) {
                var q = x, p = y
                c.setStrokeColor(k)
                c.setLineWidth(2.2 * s)
                c.beginPath()
                c.move(to: CGPoint(x: q, y: p))
                while q < x + w {
                    let nx = q + F(r.r(3, 8)) * s, ny = y + F(r.r(-7, 5)) * s
                    c.addQuadCurve(to: CGPoint(x: nx, y: ny), control: CGPoint(x: q + 4 * s, y: p - F(r.r(0, 9)) * s))
                    q = nx
                    p = ny
                }
                c.strokePath()
            }
            for i in 0..<16 {
                at(.cover, i) { w, h in
                    let t = titles[i], f = fonts[i % fonts.count], pl = i % 3 == 0
                    c.r(0, 0, w, h, pl ? paper[i % 4] : hue[(i * 7) % hue.count])
                    let k = pl ? ink[i % 5] : paper[i % 4]
                    if pl {
                        c.setStrokeColor(k)
                        c.setLineWidth(2)
                        c.stroke(CGRect(x: 14, y: 14, width: w - 28, height: h - 28))
                        c.text(t.1, w / 2, 62, 21, ink[0], font: f, maxW: 200)
                        c.text(t.0, w / 2, 140, 40, k, font: f, maxW: 204)
                        c.text("roman", w / 2, h - 40, 18, ink[0], font: "Baskerville-Italic")
                    } else {
                        scene(0, h * 0.30, w, h * 0.70, i)
                        c.text(t.0, w / 2, 58, 38, k, font: f, maxW: 224)
                        c.text(t.1, w / 2, 90, 19, k, font: f, maxW: 200)
                    }
                }
            }
            for i in 0..<64 {
                at(.spine, i) { w, h in
                    let pl = r.chance(0.36), b = pl ? r.pick(paper) : r.pick(hue), k = pl ? r.pick(ink) : r.pick(paper)
                    c.r(0, 0, w, h, b)
                    c.r(0, 0, 3, h, col(0, 0, 0, 0.18))
                    c.r(w - 3, 0, 3, h, col(0, 0, 0, 0.22))
                    c.saveGState()
                    c.translateBy(x: w * 0.5 - 7, y: 20)
                    c.rotate(by: .pi / 2)
                    let t = titles[(i * 5 + 3) % 16]
                    c.text(t.0, 0, 0, 19, k, font: fonts[i % 6], center: false, maxW: 130)
                    c.text(t.1, 150, 0, 13, k, font: fonts[i % 6], center: false, maxW: 60)
                    c.restoreGState()
                    if r.chance(0.5) {
                        c.r(4, h - 30, w - 8, 3, k)
                        c.r(4, 8, w - 8, 3, k)
                    }
                }
            }
            let mags = ["JARDINS", "Table", "MARÉES", "l'Atelier", "VOILE", "Demain", "CIMES", "Pétanque", "MAISONS", "le Rail"]
            for i in 0..<10 {
                at(.press, i) { w, h in
                    scene(0, 0, w, h, i + 1)
                    c.text(
                        mags[i], w / 2, 48, 50, i % 2 == 0 ? col(1, 1, 1) : ink[i % 5],
                        font: ["AvenirNextCondensed-Heavy", "Didot-Bold"][i % 2], maxW: 190)
                    lines(12, 120, 70, 4, 11, col(1, 1, 1), 4)
                    lines(120, 190, 70, 3, 12, col(1, 1, 1), 5)
                }
            }
            let dishes = [
                ["Formule midi", "Quiche, salade", "Croque-monsieur", "Tarte aux prunes"],
                ["À l'ardoise", "Soupe à l'oignon", "Lieu jaune, fenouil", "Île flottante"],
                ["Vins au verre", "Blanc de Loire", "Rouge du Rhône", "Cidre fermier"]
            ]
            for i in 0..<3 {
                at(.board, i) { w, h in
                    c.r(0, 0, w, h, col(0.085, 0.095, 0.09))
                    for _ in 0..<60 { c.r(F(r.f()) * w, F(r.f()) * h, F(r.r(20, 90)), F(r.r(1, 7)), col(1, 1, 1, 0.022)) }
                    for (k, d) in dishes[i].enumerated() {
                        c.text(
                            d, k == 0 ? w / 2 : 18, k == 0 ? 44 : 60 + F(k) * 46, k == 0 ? 34 : 25,
                            k == 0 ? col(0.98, 0.90, 0.62) : col(0.92, 0.92, 0.88), font: "Noteworthy-Bold", center: k == 0,
                            maxW: k == 0 ? 230 : 180)
                        if k > 0 { c.text("\(8 + k * 3 + i)", w - 26, 60 + F(k) * 46, 24, col(0.95, 0.80, 0.75), font: "Noteworthy-Bold") }
                    }
                }
            }
            for i in 0..<5 {
                at(.poster, i) { w, h in
                    scene(0, 0, w, h, [0, 2, 3, 1, 4][i])
                    c.r(
                        0, h - 62, w, 62,
                        [col(0.10, 0.45, 0.30), col(1, 1, 1), col(0.10, 0.30, 0.55), col(0.92, 0.90, 0.84), col(0.70, 0.18, 0.16)][i])
                    c.text(
                        ["Bonne mine", "Respirez", "Peau douce", "Exposition", "Soldes d'été"][i], w / 2, h - 20, 36,
                        [col(1, 1, 1), ink[2], col(1, 1, 1), ink[0], col(1, 1, 1)][i], font: "AvenirNext-DemiBold", maxW: 236)
                }
            }
            let wines = [
                "Clos des Merles", "Les Trois Buttes", "Domaine du Hérisson", "Vieilles Vignes", "Côte Blanche", "Le Pigeon Rond",
                "Cuvée Zélie", "Roche Tendre", "Les Huit Hirondelles", "Pré du Renard"
            ]
            for i in 0..<10 {
                at(.label, i) { w, h in
                    let dk = i % 5 == 3
                    c.r(0, 0, w, h, dk ? col(0.09, 0.09, 0.10) : paper[i % 4])
                    let k = dk ? col(0.86, 0.72, 0.42) : ink[i % 5]
                    c.setStrokeColor(k)
                    c.setLineWidth(3)
                    c.stroke(CGRect(x: 8, y: 8, width: w - 16, height: h - 16))
                    if i % 2 == 0 { scene(62, 20, 80, 56, i) } else { c.ell(82, 24, 40, 40, k) }
                    c.text(wines[i], w / 2, 112, 27, k, font: ["Didot-Bold", "Baskerville-Bold", "HoeflerText-Black"][i % 3], maxW: 174)
                    lines(46, 132, 110, 3, 14, k, 3)
                }
            }
            for i in 0..<12 { at(.price, i) { w, h in c.ticket(Textures.tickets[i], i, w, h) } }
            at(.paper, 0) { w, h in
                c.r(0, 0, w, h, col(0.97, 0.97, 0.95))
                c.text("HORAIRES", w / 2, 40, 30, ink[0], font: "Futura-Medium")
                for (k, d) in ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"].enumerated() {
                    c.text(d, 22, 74 + F(k) * 25, 19, ink[0], font: "GillSans", center: false)
                    c.text("9h30 – 19h30", 134, 74 + F(k) * 25, 19, ink[0], font: "GillSans", center: false)
                }
            }
            at(.paper, 1) { w, h in
                c.r(0, 0, w, h, col(0.96, 0.94, 0.88))
                c.text("OUVERT", w / 2, 84, 60, ink[3], font: "Futura-Medium", maxW: 232)
                c.text("FERMÉ", w / 2, 212, 60, ink[1], font: "Futura-Medium", maxW: 232)
            }
            at(.paper, 2) { w, h in
                c.r(0, 0, w, h, col(0.98, 0.98, 0.97))
                c.text("CHAT PERDU", w / 2, 40, 32, ink[1], font: "AvenirNext-DemiBold")
                c.ell(78, 74, 100, 86, col(0.42, 0.40, 0.38))
                c.ell(74, 62, 34, 40, col(0.42, 0.40, 0.38))
                c.ell(148, 62, 34, 40, col(0.42, 0.40, 0.38))
                c.ell(100, 104, 14, 14, col(0.85, 0.80, 0.3))
                c.ell(142, 104, 14, 14, col(0.85, 0.80, 0.3))
                lines(24, 184, 206, 4, 16, ink[0], 3)
            }
            at(.paper, 3) { w, h in
                c.r(0, 0, w, h, col(0.99, 0.93, 0.55))
                c.text("VIDE-GRENIER", w / 2, 50, 34, ink[2], font: "AvenirNextCondensed-Heavy", maxW: 236)
                c.text("dimanche", w / 2, 100, 34, ink[1], font: "SnellRoundhand-Bold")
                c.text("place du Marché", w / 2, 140, 24, ink[0], font: "GillSans")
                lines(24, 170, 206, 4, 18, ink[0], 3)
            }
            for i in 0..<4 { at(.art, i) { w, h in scene(0, 0, w, h, [0, 1, 2, 0][i]) } }
        }
    }
    /// what the price tags say, in the order of `Goods.tags`: flowers, wine, cheese; then fruit and vegetables as the greengrocer lays them out, the baker's trays, chocolate
    static let tickets: [(String, String, String)] = [
        ("Roses", "15 €", "la botte"), ("Pivoines", "12 €", "la botte"), ("Rouge fruité", "9,50 €", ""), ("Blanc sec", "12,00 €", ""),
        ("Crémant", "14,90 €", ""), ("Rosé de mai", "8,90 €", ""), ("Cidre brut", "5,20 €", ""), ("Tomme fermière", "22,50 €", "le kg"),
        ("Comté 18 mois", "26,90 €", "le kg"), ("Chèvre cendré", "4,80 €", "pièce"), ("Bleu doux", "19,90 €", "le kg"),
        ("Brie fermier", "17,50 €", "le kg"),
        ("Oranges", "2,90 €", "le kg"), ("Pommes rouges", "2,60 €", "le kg"), ("Laitue", "1,40 €", "pièce"), ("Tomates", "3,80 €", "le kg"),
        ("Citrons", "3,20 €", "le kg"), ("Aubergines", "3,50 €", "le kg"), ("Pêches", "4,20 €", "le kg"),
        ("Pommes vertes", "2,80 €", "le kg"), ("Prunes", "4,50 €", "le kg"), ("P. de terre", "1,90 €", "le kg"),
        ("Poireaux", "2,70 €", "le kg"), ("Bananes", "2,20 €", "le kg"), ("Melon", "3,00 €", "pièce"),
        ("Tarte fraise", "4,20 €", ""), ("Tarte citron", "3,90 €", ""), ("Éclair", "3,60 €", ""), ("Croissant", "1,30 €", ""),
        ("Pain au choc.", "1,40 €", ""), ("Tarte myrtille", "4,40 €", ""), ("Macaron", "1,80 €", ""), ("Entremets", "28 €", "6 parts"),
        ("Pain au levain", "6,50 €", "le kg"), ("Truffes", "14 €", "les 200 g"), ("Raclette", "18,90 €", "le kg")
    ]
    /// the second sheet
    func prints() -> CGImage {
        var r = RNG(1978)
        typealias F = CGFloat
        let dark = col(0.09, 0.09, 0.10), cream = col(0.95, 0.91, 0.81)
        return tex(2048, 1024) { c in
            c.r(0, 0, 2048, 1024, cream)
            func at(_ p: Print, _ i: Int, _ d: (F, F) -> Void) {
                let q = p.at(i), w = F(p.row.w), h = F(p.row.h)
                c.saveGState()
                c.clip(to: CGRect(x: F(q.x), y: F(q.y), width: w, height: h))
                c.translateBy(x: F(q.x), y: F(q.y))
                d(w, h)
                c.restoreGState()
            }
            func poly(_ p: [(F, F)], _ k: CGColor) {
                c.beginPath()
                c.move(to: CGPoint(x: p[0].0, y: p[0].1))
                for q in p.dropFirst() { c.addLine(to: CGPoint(x: q.0, y: q.1)) }
                c.closePath()
                c.setFillColor(k)
                c.fillPath()
            }
            func fade(_ a: CGColor, _ b: CGColor, _ h: F) {
                c.drawLinearGradient(
                    CGGradient(colorsSpace: nil, colors: [a, b] as CFArray, locations: [0, 1])!, start: .zero, end: CGPoint(x: 0, y: h),
                    options: [])
            }
            /// a wavy line across the sleeve, closed at the bottom
            func hill(_ y: F, _ a: F, _ n: F, _ ph: F, _ k: CGColor) {
                var p: [(F, F)] = [(0, 256)]
                for i in 0...32 {
                    let x = F(i) * 8
                    p.append((x, y + sin(x / 256 * n * 6.283 + ph) * a))
                }
                p.append((256, 256))
                poly(p, k)
            }
            let sleeves: [(F) -> Void] = [
                { w in
                    c.r(0, 0, w, w, col(0.93, 0.42, 0.13))
                    for i in 0..<9 {
                        let s = 210 - F(i) * 23
                        c.ell(128 - s / 2, 142 - s / 2, s, s, i % 2 == 0 ? col(0.96, 0.88, 0.70) : col(0.55, 0.10, 0.12))
                    }
                    c.text("LES MARÉES", 128, 30, 27, col(0.98, 0.93, 0.82), font: "Futura-Bold", maxW: 236)
                },
                { w in
                    fade(col(0.10, 0.06, 0.28), col(0.92, 0.32, 0.36), w)
                    c.ell(58, 62, 140, 140, col(0.99, 0.78, 0.30))
                    for i in 0..<6 { c.r(50, 132 + F(i) * 12, 156, 3 + F(i) * 1.3, col(0.72, 0.24, 0.38)) }
                    hill(204, 5, 2, 0.5, col(0.06, 0.05, 0.14))
                    c.text("Néon Paloma", 128, 42, 38, col(1, 0.93, 0.85), font: "SnellRoundhand-Bold", maxW: 230)
                    c.text("route de nuit", 128, 240, 17, col(0.95, 0.70, 0.60), font: "Futura-Medium")
                },
                { w in
                    c.r(0, 0, w, w, col(0.05, 0.13, 0.27))
                    for (x, h) in [(F(18), F(120)), (48, 160), (78, 96), (108, 140)] { c.r(x, w - h, 24, h, col(0.24, 0.50, 0.74)) }
                    c.ell(158, 70, 84, 84, col(0.90, 0.88, 0.80))
                    c.r(196, 110, 10, 146, col(0.90, 0.88, 0.80))
                    c.text("minuit vingt", 14, 38, 34, col(0.96, 0.94, 0.88), font: "AvenirNext-DemiBold", center: false, maxW: 228)
                    c.text("QUARTET AUBÉPINE", 14, 60, 15, col(0.45, 0.72, 0.92), font: "Futura-Medium", center: false, maxW: 200)
                },
                { w in
                    c.r(0, 0, w, w, col(0.84, 0.70, 0.60))
                    c.ell(74, 60, 108, 132, col(0.93, 0.79, 0.69))
                    poly([(60, 256), (84, 196), (172, 196), (210, 256)], col(0.62, 0.10, 0.14))
                    poly(
                        [(62, 150), (58, 66), (100, 36), (170, 40), (202, 84), (196, 160), (180, 108), (150, 84), (96, 84)],
                        col(0.17, 0.09, 0.07))
                    c.r(98, 124, 20, 4, dark)
                    c.r(140, 124, 20, 4, dark)
                    c.ell(116, 160, 26, 10, col(0.70, 0.12, 0.14))
                    c.text("Colette Vernay", 128, 244, 32, col(0.99, 0.95, 0.88), font: "SnellRoundhand-Bold", maxW: 236)
                },
                { w in
                    c.r(0, 0, w, w, col(0.88, 0.89, 0.87))
                    for i in 0..<8 {
                        for j in 0..<6 {
                            let k = (i * 5 + j * 3) % 7
                            c.r(
                                18 + F(i) * 28, 56 + F(j) * 28, k < 3 ? 22 : 11, 22,
                                k == 0 ? col(0.90, 0.24, 0.12) : (k == 4 ? col(0.12, 0.40, 0.62) : dark))
                        }
                    }
                    c.text("MODULAIRE 4", 18, 40, 25, dark, font: "Futura-Medium", center: false, maxW: 220)
                    c.text("pièces pour machines", 18, 246, 14, dark, font: "GillSans", center: false)
                },
                { w in
                    c.r(0, 0, w, w, col(0.95, 0.87, 0.12))
                    for (i, t) in ["LES", "RATS", "DU", "CANAL"].enumerated() {
                        let y = F(28 + i * 56), x = [F(20), 60, 24, 40][i], b = [F(100), 168, 84, 200][i]
                        c.saveGState()
                        c.translateBy(x: x, y: y)
                        c.rotate(by: [CGFloat(-0.06), 0.03, 0.08, -0.03][i])
                        c.r(0, 0, b, 46, i % 2 == 0 ? dark : col(0.86, 0.10, 0.24))
                        c.text(
                            t, b / 2, 36, 38, i % 2 == 0 ? col(1, 1, 1) : dark,
                            font: i % 2 == 0 ? "AvenirNextCondensed-Heavy" : "AmericanTypewriter-Bold", maxW: b - 12)
                        c.restoreGState()
                    }
                },
                { w in
                    c.r(0, 0, w, w, cream)
                    c.setStrokeColor(col(0.44, 0.31, 0.14))
                    c.setLineWidth(3)
                    c.stroke(CGRect(x: 12, y: 12, width: w - 24, height: w - 24))
                    c.setLineWidth(1.2)
                    c.stroke(CGRect(x: 19, y: 19, width: w - 38, height: w - 38))
                    c.ell(84, 128, 88, 88, col(0.18, 0.30, 0.34))
                    c.ell(104, 142, 48, 48, col(0.86, 0.80, 0.62))
                    c.text("P. AZUR", 128, 56, 21, dark, font: "Didot-Bold")
                    c.text("Sonates d'hiver", 128, 92, 29, col(0.44, 0.10, 0.12), font: "Baskerville-Italic", maxW: 204)
                    c.text("piano", 128, 112, 15, dark, font: "Baskerville-Italic")
                },
                { w in
                    c.r(0, 0, w, w, col(0.97, 0.74, 0.18))
                    for i in 0..<12 {
                        let a = F(i) / 12 * 6.283, b = a + 0.26
                        poly(
                            [(128, 158), (128 + cos(a) * 240, 158 + sin(a) * 240), (128 + cos(b) * 240, 158 + sin(b) * 240)],
                            i % 2 == 0 ? col(0.86, 0.27, 0.10) : col(0.50, 0.12, 0.10))
                    }
                    c.ell(78, 108, 100, 100, col(0.98, 0.90, 0.68))
                    c.text("SOLEIL", 128, 46, 44, col(0.36, 0.06, 0.08), font: "Phosphate-Solid", maxW: 230)
                    c.text("RODÉO", 128, 172, 34, col(0.36, 0.06, 0.08), font: "Phosphate-Solid", maxW: 92)
                },
                { w in
                    for (i, k) in [col(0.10, 0.36, 0.17), col(0.93, 0.76, 0.14), col(0.74, 0.12, 0.10)].enumerated() {
                        c.r(0, F(i) * w / 3, w, w / 3 + 1, k)
                    }
                    c.ell(34, 34, 188, 188, dark)
                    c.ell(98, 98, 60, 60, col(0.93, 0.76, 0.14))
                    c.ell(123, 123, 10, 10, dark)
                    c.text("dub des quais", 128, 246, 26, cream, font: "Rockwell-Bold", maxW: 220)
                },
                { w in
                    fade(col(0.04, 0.07, 0.17), col(0.25, 0.42, 0.54), w)
                    c.ell(152, 40, 62, 62, col(0.94, 0.92, 0.82))
                    hill(168, 12, 1.2, 0.2, col(0.13, 0.25, 0.34))
                    hill(192, 9, 1.7, 1.6, col(0.07, 0.15, 0.22))
                    hill(220, 6, 2.4, 0.1, col(0.03, 0.06, 0.10))
                    c.text("LUNE BASSE", 20, 40, 18, cream, font: "Futura-Medium", center: false)
                    c.text("I. Fauvel", 20, 62, 17, cream, font: "Baskerville-Italic", center: false)
                },
                { w in
                    c.r(0, 0, w, w, col(0.94, 0.94, 0.92))
                    c.ell(168, 168, 46, 46, col(0.85, 0.16, 0.12))
                    c.text("presque rien", 22, 44, 21, dark, font: "GillSans", center: false)
                },
                { w in
                    c.r(0, 0, w, w, col(0.32, 0.07, 0.34))
                    for i in 0..<11 {
                        for j in 0..<11 {
                            let x = F(i) / 5 - 1, y = F(j) / 5 - 1, q = x * x + y * y
                            if q > 1.02 { continue }
                            let s = 12 * sqrt(max(0.06, 1.05 - q)) + 3
                            c.r(
                                128 + x * 78 - s / 2, 150 + y * 78 - s / 2, s, s,
                                (i * 3 + j * 5) % 4 == 0
                                    ? col(0.99, 0.95, 0.80) : ((i + j) % 3 == 0 ? col(0.95, 0.44, 0.62) : col(0.66, 0.52, 0.82)))
                        }
                    }
                    c.r(126, 0, 4, 74, col(0.8, 0.8, 0.8))
                    c.text("Boule à facettes", 128, 38, 30, col(0.99, 0.78, 0.36), font: "BodoniSvtyTwoITCTT-Bold", maxW: 236)
                },
                { w in
                    c.r(0, 0, w, w, dark)
                    for i in 0..<9 {
                        c.r(8 + F(i) * 27, 14, 17, 12, cream)
                        c.r(8 + F(i) * 27, 230, 17, 12, cream)
                    }
                    c.r(0, 40, w, 176, col(0.55, 0.13, 0.11))
                    poly([(40, 216), (112, 70), (132, 70), (176, 216)], col(0.90, 0.74, 0.46))
                    c.ell(104, 56, 36, 36, dark)
                    poly([(100, 216), (108, 90), (136, 90), (146, 216)], dark)
                    c.text("musique pour un film perdu", 128, 208, 19, cream, font: "AmericanTypewriter-Bold", maxW: 236)
                },
                { w in
                    for i in 0..<16 {
                        hill(
                            -24 + F(i) * 18, 15, 1.5, F(i) * 0.42,
                            [col(0.95, 0.30, 0.44), col(0.98, 0.70, 0.18), col(0.17, 0.56, 0.52), col(0.24, 0.16, 0.44)][i % 4])
                    }
                    c.ell(38, 86, 180, 84, col(0.98, 0.94, 0.84))
                    c.text("VAGUES", 128, 126, 40, col(0.24, 0.16, 0.44), font: "Phosphate-Solid", maxW: 150)
                    c.text("électriques", 128, 154, 24, col(0.90, 0.26, 0.40), font: "SnellRoundhand-Bold", maxW: 150)
                },
                { w in
                    c.r(0, 0, w, w, col(0.15, 0.38, 0.50))
                    for i in 0..<11 {
                        let x = 62 + F(i) * 12
                        poly(
                            [
                                (x, 100 - F(i % 2) * 8), (x + 12, 100 - F((i + 1) % 2) * 8), (x + 12, 200 + F((i + 1) % 2) * 8),
                                (x, 200 + F(i % 2) * 8)
                            ], i % 2 == 0 ? col(0.80, 0.12, 0.13) : col(0.56, 0.06, 0.09))
                    }
                    c.r(34, 84, 30, 132, col(0.93, 0.89, 0.80))
                    c.r(192, 84, 30, 132, col(0.93, 0.89, 0.80))
                    for j in 0..<7 {
                        c.ell(202, 94 + F(j) * 17, 9, 9, dark)
                        c.r(36, 92 + F(j) * 17, 20, 9, dark)
                    }
                    c.text("Bal du dimanche", 128, 46, 32, col(0.99, 0.86, 0.48), font: "Cochin-Bold", maxW: 236)
                    c.text("12 valses musette", 128, 68, 16, cream, font: "GillSans")
                },
                { w in
                    c.r(0, 0, w, w, col(0.70, 0.71, 0.70))
                    for i in 0..<5 {
                        let x = F(i) * 54 - 8, h = [F(130), 176, 110, 158, 124][i]
                        c.r(x, w - h, 46, h, i % 2 == 0 ? col(0.22, 0.24, 0.27) : col(0.32, 0.34, 0.37))
                        for a in 0..<3 {
                            for b in 0..<Int(h / 20) where (a * 7 + b * 5 + i * 3) % 4 == 0 {
                                c.r(x + 6 + F(a) * 13, w - h + 8 + F(b) * 20, 8, 11, col(0.97, 0.80, 0.36))
                            }
                        }
                    }
                    c.text("BLOC C", 128, 64, 66, col(0.88, 0.17, 0.12), font: "AvenirNextCondensed-Heavy", maxW: 232)
                }
            ]
            // the ring that a record wears into its sleeve
            for (i, d) in sleeves.enumerated() {
                at(.sleeve, i) { w, h in
                    d(w)
                    for _ in 0..<70 { c.r(F(r.f()) * w, F(r.f()) * h, F(r.r(1, 5)), 1, col(1, 1, 1, 0.09)) }
                    c.setStrokeColor(col(1, 1, 1, 0.10))
                    c.setLineWidth(1.5)
                    c.strokeEllipse(in: CGRect(x: 10, y: 10, width: w - 20, height: h - 20))
                }
            }
            let
                dishes = [
                    ["Plats du jour", "Blanquette", "Bavette, frites", "Tarte Tatin"],
                    ["Le patron propose", "Œuf mayonnaise", "Confit, lentilles", "Mousse au chocolat"],
                    ["Ce matin", "Fougasse olives", "Quiche poireaux", "Flan de la maison"],
                    ["Plateau du jour", "Chèvre cendré", "Tomme fermière", "Bleu doux, 200 g"]
                ], euros = [["17", "18", "8"], ["6", "19", "7"], ["3,20", "4,50", "2,90"], ["4,80", "6", "5"]]
            for i in 0..<4 {
                at(.menu, i) { w, h in
                    c.r(0, 0, w, h, i == 1 ? col(0.05, 0.12, 0.10) : col(0.07, 0.07, 0.075))
                    for _ in 0..<60 { c.r(F(r.f()) * w, F(r.f()) * h, F(r.r(20, 90)), F(r.r(1, 7)), col(1, 1, 1, 0.020)) }
                    let f = ["BradleyHandITCTT-Bold", "Noteworthy-Bold", "ChalkboardSE-Bold", "BradleyHandITCTT-Bold"][i],
                        t = [col(0.98, 0.62, 0.42), col(0.98, 0.90, 0.62), col(0.98, 0.80, 0.52), col(0.80, 0.92, 0.66)][i]
                    c.text(dishes[i][0], w / 2, 48, 36, t, font: f, maxW: 232)
                    c.r(30, 62, w - 60, 2.5, t)
                    for k in 0..<3 {
                        let y = 112 + F(k) * 54
                        c.text(dishes[i][k + 1], 16, y, 27, col(0.94, 0.94, 0.90), font: f, center: false, maxW: 176)
                        c.text(euros[i][k], w - 32, y, 26, t, font: f, maxW: 52)
                    }
                }
            }
            let week = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"],
                open = ["7h – 20h", "7h30 – 0h30", "8h30 – 20h30", "7h – 21h"]
            for i in 0..<4 {
                at(.hours, i) { w, h in
                    let bk = i == 1, k = bk ? cream : [col(0.36, 0.07, 0.06), cream, col(0.03, 0.30, 0.15), dark][i],
                        f = ["Didot-Bold", "Copperplate-Bold", "AvenirNext-DemiBold", "Futura-Medium"][i]
                    c.r(0, 0, w, h, bk ? col(0.13, 0.02, 0.025) : col(0.97, 0.96, 0.93))
                    c.text(["Nos heures", "SERVICE CONTINU", "Horaires", "HORAIRES"][i], w / 2, 42, 30, k, font: f, maxW: 226)
                    for (d, n) in week.enumerated() {
                        let y = 78 + F(d) * 25
                        c.text(n, 24, y, 19, k, font: "GillSans", center: false)
                        c.text(open[i], 130, y, 19, k, font: "GillSans", center: false)
                    }
                }
            }
            for i in 0..<24 { at(.tag, i) { w, h in c.ticket(Textures.tickets[12 + i], i, w, h) } }
        }
    }
}
private extension CGContext {
    /// a price tag written by hand: what it is, and the price
    func ticket(_ t: (String, String, String), _ i: Int, _ w: CGFloat, _ h: CGFloat) {
        let bk = i % 5 == 3, k = bk ? col(0.95, 0.95, 0.90) : [col(0.10, 0.10, 0.12), col(0.08, 0.20, 0.36), col(0.50, 0.08, 0.10)][i % 3]
        r(0, 0, w, h, bk ? col(0.10, 0.10, 0.11) : (i % 4 == 2 ? col(0.98, 0.92, 0.66) : col(0.98, 0.97, 0.94)))
        text(t.0, w / 2, 40, 32, k, font: "Noteworthy-Bold", maxW: w - 16)
        text(
            t.1, w / 2 + (t.2.isEmpty ? 0 : 4), t.2.isEmpty ? 100 : 88, 46, bk ? col(0.99, 0.84, 0.40) : col(0.72, 0.10, 0.08),
            font: "Noteworthy-Bold", maxW: w - 20)
        if !t.2.isEmpty { text(t.2, w / 2, 116, 20, k, font: "Noteworthy-Light", maxW: w - 30) }
    }
}

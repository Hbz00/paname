import CoreText
import Foundation
import simd

/// What a trade of the plan (its numbers are listed in paris-layout.txt) looks like from the street: the words over the shop, a trade or an invented name, its colours, its kind of front.
struct Trade {
    var words: [String] = [], face = 0, look: [Int] = [0, 0, 1, 2], shelves: Bool? = nil, awning: Float = 0.12,
        colours: [Int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], empty = false, lamps = false
    /// painted joinery: dark green, ox blood, night blue, black, ivory, petrol, walnut, oak, olive, grey, white, cream, pale blue-grey, aubergine
    static let paint: [V3] = [
        V3(0.014, 0.050, 0.034), V3(0.095, 0.014, 0.014), V3(0.014, 0.026, 0.070), V3(0.016, 0.016, 0.017), V3(0.46, 0.43, 0.35),
        V3(0.030, 0.075, 0.085), V3(0.085, 0.042, 0.020), V3(0.19, 0.095, 0.034), V3(0.07, 0.085, 0.045), V3(0.24, 0.25, 0.26),
        V3(0.66, 0.66, 0.64), V3(0.52, 0.48, 0.38), V3(0.28, 0.33, 0.36), V3(0.060, 0.020, 0.040)
    ]
    static let fonts = ["Didot-Bold", "Futura-Medium", "GillSans", "Baskerville-SemiBold", "Optima-Regular", "AvenirNext-Medium"]
    func font(_ w: String) -> String {
        let n = w.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xffff }
        return Trade.fonts[[[0, 3, 4], [1, 2, 5], [1, 3, 4], [0, 1, 2, 3, 4, 5]][face][n % [3, 3, 3, 6][face]]]
    }
    func timber(_ d: inout RNG) -> V3 { Trade.paint[d.pick(colours)] * d.r(0.85, 1.25) }
    /// letters on a dark board: old gold, ivory, white
    func ink(_ d: inout RNG) -> V3 { d.pick([V3(0.52, 0.36, 0.13), V3(0.60, 0.55, 0.43), V3(0.70, 0.70, 0.68)]) }
    func kind(_ d: inout RNG, _ f: Family) -> Int { f == .modern ? 1 : d.pick(look) }
    /// number for the room behind the panes, so that a bookshop has shelves and a gallery pictures: the picture on the chip decides by the same sum. One room can reach over two bands of 3.33 m
    /// in a real town the number says which trade it is (see 28_shops.metal) and which of eight rooms
    static func room(_ s0: Float, trade k: Int) -> Float {
        let g: Int
        switch k {
        case 38, 39, 40, 43: g = 1
        case 42, 61: g = 2
        case 21...27: g = 3
        case 30: g = 4
        case 34, 36, 37: g = 5
        case 9, 10, 18: g = 6
        case 12, 13, 20: g = 7
        case 8, 14: g = 16
        case 15: g = 17
        case 17: g = 18
        case 16: g = 19
        case 35: g = 20
        case 29: g = 21
        case 33: g = 22
        case 32: g = 23
        case 49: g = 8
        case 50, 52, 54, 56: g = 9
        case 51, 53, 55: g = 10
        case 28: g = 11
        case 4, 31, 59, 60: g = 12
        case 6, 44, 63...69: g = 13
        case 5, 57, 62: g = 14
        case 45...48, 19, 11: g = 15
        default: g = 0
        }
        return (Float(g) + (Float(Int(s0 * 97) % 8) + 0.5) / 8) / 32
    }
    func room(_ s0: Float, _ foot: Float) -> Float {
        guard let want = shelves else { return s0 }
        func h(_ n: Float) -> Float {
            let v = sin(n * 12.9898) * 43758.5453
            return v - v.rounded(.down)
        }
        for k in 0..<60 {
            let s = Float(Int(s0 * 97) % 97 + k * 3) / 128
            if [foot + 0.3, foot + 3].allSatisfy({
                let q = h((s + ($0 * 0.3).rounded(.down) * 0.137) * 53.1 + 7)
                return want ? q > 0.36 : q < 0.24
            }) {
                return s
            }
        }
        return s0
    }

    private static let dark = [0, 1, 2, 3, 5, 6, 8, 13], pale = [4, 9, 10, 11, 12], smart = [3, 3, 10, 11, 9, 4], wood = [0, 1, 6, 7, 8, 3]
    static func of(_ k: Int) -> Trade { table[k] ?? Trade(colours: [9, 3, 11, 4], empty: true) }
    static let table: [Int: Trade] = {
        var t: [Int: Trade] = [:]
        t[0] = Trade(words: ShopWords.choices("0"), colours: dark + pale)
        t[1] = Trade(look: [0, 1, 2], colours: [9, 11, 4, 3], empty: true)
        t[2] = Trade(look: [0, 1], colours: [10, 9], empty: true)
        t[3] = Trade(words: ShopWords.choices("3"), look: [0, 0, 2], shelves: true, awning: 0, colours: wood)
        t[4] = Trade(words: ShopWords.choices("4"), face: 1, look: [1, 2], shelves: false, awning: 0, colours: pale)
        t[5] = Trade(words: ShopWords.choices("5"), shelves: false, awning: 0, colours: [1, 3, 13], lamps: true)
        t[6] = Trade(words: ShopWords.choices("6"), face: 1, look: [1, 2], shelves: false, awning: 0, colours: [3, 9, 10])
        t[7] = Trade(look: [0, 2], awning: 0, colours: [9, 8, 3], empty: true)
        t[8] = Trade(words: ShopWords.choices("8"), look: [0, 0, 2], shelves: true, awning: 0.5, colours: [1, 0, 10, 11])
        t[9] = Trade(words: ShopWords.choices("9"), look: [0, 0, 2], shelves: true, awning: 0.35, colours: [6, 7, 11, 2, 1])
        t[10] = Trade(
            words: ShopWords.choices("10"), look: [0, 0, 2], shelves: true, awning: 0.35, colours: [11, 6, 5, 12, 13])
        t[11] = Trade(words: ShopWords.choices("11"), look: [0], shelves: true, awning: 0.2, colours: [0, 6, 1])
        t[12] = Trade(words: ShopWords.choices("12"), look: [0, 1], shelves: true, awning: 0.6, colours: [0, 1, 7, 8])
        t[13] = Trade(words: ShopWords.choices("13"), look: [0, 1], shelves: true, awning: 0.9, colours: [0, 8])
        t[14] = Trade(words: ShopWords.choices("14"), look: [0, 2], shelves: true, awning: 0.6, colours: [1, 1, 10])
        t[15] = Trade(words: ShopWords.choices("15"), look: [0, 2], shelves: true, awning: 0.8, colours: [2, 5, 12])
        t[16] = Trade(words: ShopWords.choices("16"), look: [0, 0, 2], shelves: true, awning: 0.15, colours: [1, 13, 0, 6])
        t[17] = Trade(words: ShopWords.choices("17"), look: [0, 0, 2], shelves: true, awning: 0.4, colours: [2, 11, 8, 12])
        t[18] = Trade(words: ShopWords.choices("18"), look: [0, 1], shelves: true, awning: 0.4, colours: [11, 12, 10])
        t[19] = Trade(words: ShopWords.choices("19"), look: [1, 2], shelves: true, awning: 0.3, colours: [3, 9])
        t[20] = Trade(words: ShopWords.choices("20"), face: 1, look: [1], shelves: true, awning: 0, colours: [9, 3, 0])
        t[21] = Trade(words: ShopWords.choices("21"), face: 3, look: [0, 1, 1, 2, 2], awning: 0.08, colours: smart)
        t[22] = Trade(words: ShopWords.choices("22"), face: 3, look: [0, 1, 2], awning: 0.08, colours: smart + [2, 0])
        t[23] = Trade(words: ShopWords.choices("23"), face: 1, look: [0, 1, 2], awning: 0.1, colours: pale)
        t[24] = Trade(words: ShopWords.choices("24"), face: 3, look: [0, 1, 1, 2], awning: 0.08, colours: smart)
        t[25] = Trade(words: ShopWords.choices("25"), face: 2, look: [0, 1, 2], awning: 0.05, colours: [3, 11, 13, 10])
        t[26] = Trade(words: ShopWords.choices("26"), look: [0, 2], awning: 0.05, colours: smart)
        t[27] = Trade(words: ShopWords.choices("27"), face: 3, look: [0], awning: 0.1, colours: dark)
        t[28] = Trade(words: ShopWords.choices("28"), face: 3, look: [0, 1, 2], shelves: true, awning: 0.08, colours: smart + [6])
        t[29] = Trade(words: ShopWords.choices("29"), look: [0, 1, 2], shelves: true, awning: 0.05, colours: [6, 3, 11, 1])
        t[30] = Trade(
            words: ShopWords.choices("30"), look: [0, 0, 2, 1], shelves: true, awning: 0.05, colours: [3, 0, 2, 13, 11])
        t[31] = Trade(words: ShopWords.choices("31"), face: 1, look: [0, 2, 1], shelves: true, awning: 0, colours: [10, 0, 11])
        t[32] = Trade(words: ShopWords.choices("32"), look: [0, 1, 2], shelves: true, awning: 0.05, colours: [3, 11, 10, 13])
        t[33] = Trade(words: ShopWords.choices("33"), face: 1, look: [0, 1, 2], shelves: true, awning: 0.02, colours: [3, 9, 2, 10])
        t[34] = Trade(words: ShopWords.choices("34"), face: 1, look: [1, 2, 0], shelves: false, awning: 0, colours: [3, 9, 10])
        t[35] = Trade(
            words: ShopWords.choices("35"), face: 2, look: [0, 1, 2], shelves: true, awning: 0.1,
            colours: pale + [0])
        t[36] = Trade(words: ShopWords.choices("36"), look: [0, 1], shelves: false, awning: 0, colours: [3, 9, 0])
        t[37] = Trade(words: ShopWords.choices("37"), look: [0, 0, 0, 2], shelves: false, awning: 0.04, colours: dark)
        t[38] = Trade(words: ShopWords.choices("38"), look: [0, 0, 0, 2], shelves: true, awning: 0.15, colours: [0, 2, 1, 3, 5, 6])
        t[39] = Trade(words: ShopWords.choices("39"), look: [0, 0, 1], shelves: true, awning: 0.1, colours: [2, 0, 11, 5])
        t[40] = Trade(words: ShopWords.choices("40"), face: 1, look: [0, 1], shelves: true, awning: 0.3, colours: [2, 0, 9])
        t[41] = Trade(words: ShopWords.choices("41"), face: 1, look: [1, 0], shelves: true, awning: 0.1, colours: [2, 3, 9])
        t[42] = Trade(
            words: ShopWords.choices("42"), face: 3, look: [1, 1, 2, 0], shelves: false, awning: 0,
            colours: [10, 9, 3, 3, 11, 12])
        t[43] = Trade(words: ShopWords.choices("43"), look: [0], shelves: true, awning: 0.03, colours: [0, 1, 6, 3])
        t[44] = Trade(words: ShopWords.choices("44"), face: 1, look: [1], shelves: true, awning: 0, colours: [3, 9, 10])
        t[45] = Trade(words: ShopWords.choices("45"), face: 1, look: [0, 1], shelves: true, awning: 0.4, colours: [1, 6, 3])
        t[46] = Trade(words: ShopWords.choices("46"), face: 1, look: [0], shelves: true, awning: 0.2, colours: [1, 2, 12, 11])
        t[47] = Trade(words: ShopWords.choices("47"), face: 1, look: [0, 1], shelves: true, awning: 0.5, colours: [2, 1, 9])
        t[48] = Trade(words: ShopWords.choices("48"), look: [0], shelves: true, awning: 0.1, colours: [0, 7, 9])
        t[49] = Trade(words: ShopWords.choices("49"), look: [0, 0, 2], shelves: true, awning: 0.4, colours: [0, 8, 5, 3])
        t[50] = Trade(
            words: ShopWords.choices("50"), look: [0, 0, 0, 2], shelves: false, awning: 0.4, colours: dark + [11], lamps: true)
        t[51] = Trade(words: ShopWords.choices("51"), look: [0, 1], shelves: false, awning: 0.2, colours: [1, 3, 6, 0])
        t[52] = Trade(words: ShopWords.choices("52"), look: [0, 0, 2], shelves: false, awning: 0.85, colours: [1, 0, 6, 3], lamps: true)
        t[53] = Trade(words: ShopWords.choices("53"), look: [0, 1], shelves: true, awning: 0.5, colours: [2, 5, 7, 1])
        t[54] = Trade(words: ShopWords.choices("54"), look: [0, 0, 0, 2], shelves: true, awning: 0.75, colours: dark, lamps: true)
        t[55] = Trade(words: ShopWords.choices("55"), look: [0], shelves: true, awning: 0.3, colours: [5, 11, 0, 13])
        t[56] = Trade(
            words: ShopWords.choices("56"), face: 1, look: [0, 2], shelves: false, awning: 0.05, colours: [3, 1, 13], lamps: true)
        t[57] = Trade(
            words: ShopWords.choices("57"), face: 3, look: [2, 2, 0, 1], shelves: false, awning: 0.25, colours: [3, 0, 2, 11, 6],
            lamps: true)
        t[58] = Trade(words: ShopWords.choices("58"), face: 1, look: [0, 1], shelves: true, awning: 0.05, colours: [2, 9, 7])
        t[59] = Trade(words: ShopWords.choices("59"), face: 3, look: [0, 1, 1], shelves: false, awning: 0.03, colours: [3, 10, 9, 13])
        t[60] = Trade(
            words: ShopWords.choices("60"), face: 2, look: [0, 1, 2], shelves: true, awning: 0.05, colours: pale + [13])
        t[61] = Trade(words: ShopWords.choices("61"), look: [0], shelves: false, awning: 0.03, colours: wood)
        t[62] = Trade(words: ShopWords.choices("62"), face: 1, look: [1, 2], shelves: false, awning: 0.1, colours: [3, 1, 2], lamps: true)
        t[63] = Trade(words: ShopWords.choices("63"), face: 1, look: [1], shelves: false, awning: 0, colours: [3, 9])
        t[64] = Trade(words: ShopWords.choices("64"), face: 1, look: [1, 0], shelves: true, awning: 0, colours: [2, 9])
        t[65] = Trade(words: ShopWords.choices("65"), face: 1, look: [1, 0], shelves: false, awning: 0.05, colours: [2, 5, 9])
        t[66] = Trade(words: ShopWords.choices("66"), face: 1, look: [2, 1], shelves: false, awning: 0, colours: [2, 0, 9])
        t[67] = Trade(
            words: ShopWords.choices("67"), face: 1, look: [1, 1, 0, 2], shelves: false, awning: 0.02, colours: [3, 9, 2, 10, 0])
        t[68] = Trade(words: ShopWords.choices("68"), face: 1, look: [2, 1], shelves: false, awning: 0, colours: [2, 9, 3])
        t[69] = Trade(words: ShopWords.choices("69"), face: 1, look: [2, 1], shelves: false, awning: 0, colours: [2, 9])
        t[70] = Trade(words: ShopWords.choices("70"), face: 1, look: [0, 1], shelves: true, awning: 0.03, colours: [9, 7, 2])
        t[71] = Trade(words: ShopWords.choices("71"), face: 1, look: [0, 1], shelves: true, awning: 0.05, colours: [8, 5])
        t[72] = Trade(words: ShopWords.choices("72"), colours: dark + pale)
        return t
    }()
}

extension Mesh {
    /// a point of a curve between its first and last point, by halving
    static func curve(_ p: [CGPoint], _ u: CGFloat) -> CGPoint {
        var q = p
        while q.count > 1 { q = zip(q, q.dropFirst()).map { a, b in CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u) } }
        return q[0]
    }
    /// a word whose capitals are 1 m high, standing on y = 0 and centred on x, 18 mm thick. Outlines come from the fonts of the system. l: 0 close, with sides; 1 and 2 only the faces. Returns its width
    func word(_ s: String, _ font: String, _ l: Int) -> Float {
        let f = CTFontCreateWithName(font as CFString, 1000, nil), k = 4000 / CTFontGetCapHeight(f), depth: Float = 0.018,
            line = CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: s,
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): f,
                        NSAttributedString.Key(kCTKernAttributeName as String): 90 as CGFloat
                    ]))
        var rings: [[MM]] = []
        let step = [6, 3, 2][min(l, 2)]
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &g)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &p)
            let own = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            for i in 0..<n {
                guard let path = CTFontCreatePathForGlyph(own, g[i], nil) else { continue }
                let o = p[i]
                var cur: [CGPoint] = []
                func at(_ q: CGPoint) -> MM { MM(Int(((q.x + o.x) * k).rounded()), Int(((q.y + o.y) * k).rounded())) }
                func done() {
                    var r = cur.map(at)
                    while r.count > 1 && r.first == r.last { r.removeLast() }
                    if r.count > 2 { rings.append(r) }
                    cur = []
                }
                path.applyWithBlock { e in
                    let q = e.pointee.points
                    switch e.pointee.type {
                    case .moveToPoint:
                        done()
                        cur = [q[0]]
                    case .addLineToPoint: cur.append(q[0])
                    case .addQuadCurveToPoint:
                        let a = cur.last ?? q[0], c = [a, q[0], q[1]]
                        for t in 1...step { cur.append(Mesh.curve(c, CGFloat(t) / CGFloat(step))) }
                    case .addCurveToPoint:
                        let a = cur.last ?? q[0], c = [a, q[0], q[1], q[2]]
                        for t in 1...step { cur.append(Mesh.curve(c, CGFloat(t) / CGFloat(step))) }
                    default: done()
                    }
                }
                done()
            }
        }
        guard var lo = rings.first?.first else {
            quad(V3(0, 0, 0), V3(0.01, 0, 0), V3(0.01, 0.01, 0), V3(0, 0.01, 0), .flat)
            return 1
        }
        var hi = lo
        for r in rings {
            for q in r {
                lo = MM(min(lo.x, q.x), min(lo.y, q.y))
                hi = MM(max(hi.x, q.x), max(hi.y, q.y))
            }
        }
        let F = Flat(lo - MM(200, 200), hi + MM(200, 200))
        F.add(rings, area: 0)
        F.build()
        let inside = F.regions.map { $0.contains { $0.turn != 0 } }, mid = Float(lo.x + hi.x) / 2
        func P(_ i: Int, _ z: Float) -> V3 { V3((Float(F.pts[i].x) - mid) / 4000, Float(F.pts[i].y) / 4000, z) }
        for t in 0..<F.count where inside[Int(F.region[t])] {
            let v = F.tri(t), a = P(v.0, depth), b = P(v.1, depth), c = P(v.2, depth)
            let q = [a, b, c].map { add($0, V3(0, 0, 1), V2($0.x, $0.y), V3(1, 1, 1)) }
            tri(q[0], q[1], q[2], .flat)
            if l > 0 { continue }
            for e in 0..<3 {
                let nb = Int(F.tn[t * 3 + e])
                if nb >= 0 && inside[Int(F.region[nb])] { continue }
                let i = [v.0, v.1, v.2][e], j = [v.0, v.1, v.2][(e + 1) % 3]
                quad(P(i, 0), P(j, 0), P(j, depth), P(i, depth), .flat, V3(0.7, 0.7, 0.7))
            }
        }
        return Float(hi.x - lo.x) / 4000
    }
}

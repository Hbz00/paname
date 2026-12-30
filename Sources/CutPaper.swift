import CoreGraphics
import CoreText
import Foundation

/// The look of PANAME: paper, scissors and ink. This file knows nothing of the game, so that other tools can compile it on their own.
/// Two rules make the whole alphabet. A word is one strip of paper: neighbours share the same cut, so the gap between them is one thin even
/// line. A letter is a block, and what is taken out of it is a triangle. Measures are in the units of a 1920 x 1080 picture, y points down.
enum Cut {
    typealias P = SIMD2<Double>

    struct Sign {
        var wide = 50.0, left = 0.0, right = 0.0, out: [P] = [], holes: [[P]] = [], loose: [[P]] = []
    }
    /// `path` begins at x = 0 and its capitals stand between y = 0 and `height`; accents reach above, cedillas and commas below
    struct Word {
        let path: CGPath, width: CGFloat, height: CGFloat
        var mark: Mark?
        enum Mark: String {
            case game = "PANAME"
            case studio = "WHOEVER"
        }
        var bounds: CGRect { path.boundingBoxOfPath }

        func scaled(by scale: CGFloat) -> Word {
            var t = CGAffineTransform(scaleX: scale, y: scale)
            return Word(path: path.copy(using: &t)!, width: width * scale, height: height * scale, mark: mark)
        }

        func draw(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ ink: CGColor, corner: CGColor = Paper.ink) {
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.setFillColor(ink)
            c.addPath(path)
            c.fillPath(using: .evenOdd)
            if mark == .game {
                c.scaleBy(x: height / 100, y: height / 100)
                c.setFillColor(corner)
                c.addPath(Cut.corner)
                c.fillPath()
            }
            c.restoreGState()
        }
    }
    /// How a word is cut. What is nil follows from the size: small letters stand further apart and keep their openings wider.
    struct Manner: Hashable {
        var gap: Double?, space: Double?, small: Bool?
        static let large = Manner(small: false)
    }

    /// sign, width, how far the left and right side lean | outline | - what is cut out | + loose pieces. Capitals are 100 high.
    /// Whoever adds a sign adds a line here; a sign without a line appears as an empty sheet.
    private static let large = signs(
        """
        A 64 -3.6 3.6 | 0,100 0,0 64,0 64,100 42,100 32,77 22,100 | - 32,19 43,58 21,58
        B 58 | 0,0 43,0 56,13 56,37 49,49 58,60 58,86 45,100 0,100 | - 24,17 38,30 24,43 | - 24,57 39,70.5 24,84
        C 57 | 14,0 43,0 57,16 57,37 36,41 30,16 23,50 30,84 36,59 57,63 57,84 43,100 14,100 0,84 0,16
        D 60 | 0,0 44,0 60,18 60,82 44,100 0,100 | - 24,16 38,50 24,84
        E 50 | 0,0 50,0 50,21.5 24,31.5 50,41.5 50,58.5 24,68.5 50,78.5 50,100 0,100
        F 49 0 -1 | 0,0 49,0 49,21.5 24,32 47,42.5 47,61 24,68 24,100 0,100
        G 60 | 14,0 45,0 59,16 59,36 37,40 31,16 23,50 31,84 37,65 30,65 30,47 60,47 60,84 46,100 14,100 0,84 0,16
        H 64 | 0,0 24,0 28,40 36,40 40,0 64,0 64,100 40,100 36,61 28,61 24,100 0,100
        I 25 | 0,0 25,0 25,100 0,100
        J 47 | 22,0 47,0 47,84 33,100 13,100 0,85 0,64 17,61 22,80
        K 62 | 0,0 24,0 24,41 36,0 62,0 47,49 62,100 36,100 24,60 24,100 0,100
        L 46 | 0,0 24.5,0 24.5,70 46,77 46,100 0,100
        M 86 | 0,0 29,0 43,46 57,0 86,0 86,100 62,100 62,38 50,100 36,100 24,38 24,100 0,100
        N 65 | 0,0 25,0 41,52 41,0 65,0 65,100 40,100 24,48 24,100 0,100
        O 60 | 14,0 46,0 60,16 60,84 46,100 14,100 0,84 0,16 | - 30,15 37,50 30,85 23,50
        P 57 0 -1 | 0,0 43,0 57,15 57,49 43,64 24,64 24,100 0,100 | - 24,17 38,32 24,47
        Q 66 | 14,0 46,0 60,16 60,79 66,100 43,100 37,87 31,100 14,100 0,84 0,16 | - 30,15 37,47 30,79 23,47
        R 60 | 0,0 43,0 57,15 57,42 48,55 60,100 35,100 24,63 24,100 0,100 | - 24,16 38,30.5 24,45
        S 56 | 14,0 42,0 56,15 56,34 34,37 28,17 23,31 56,58 56,85 42,100 14,100 0,85 0,66 22,63 28,83 33,69 0,42 0,15
        T 54 | 0,0 54,0 54,21.5 39,27 39,100 15,100 15,27 0,21.5
        U 60 | 0,0 24,0 30,83 36,0 60,0 60,84 46,100 14,100 0,84
        V 62 3.6 -3.6 | 0,0 25,0 31,60 37,0 62,0 49,100 13,100
        W 92 2.4 -2.4 | 0,0 24,0 31.5,60 38,0 54,0 60.5,60 68,0 92,0 82,100 55,100 46,46 37,100 10,100
        X 62 | 0,0 27,0 31,27 35,0 62,0 48,50 62,100 35,100 31,73 27,100 0,100 14,50
        Y 62 2 -2 | 0,0 25,0 31,40 37,0 62,0 43.5,62 43.5,100 18.5,100 18.5,62
        Z 53 | 0,0 53,0 53,25 29,71 53,78 53,100 0,100 0,75 24,29 0,22
        0 57 | 14,0 43,0 57,16 57,84 43,100 14,100 0,84 0,16 | - 28.5,15 35.5,50 28.5,85 21.5,50
        1 38 | 13,0 38,0 38,100 13,100 13,33 0,38 0,15
        2 55 | 14,0 41,0 55,15 55,41 31,73 55,78 55,100 0,100 0,75 31,36 28,17 22,37 0,33 0,15
        3 56 | 14,0 41,0 54,14 54,37 45,49 56,60 56,85 42,100 14,100 0,85 0,66 22,63 28,83 33,70.5 27,59 15,58 15,41 27,40 32,28.5 28,17 22,37 0,33 0,15
        4 58 | 19,0 47,0 47,57 58,57 58,79 47,79 47,100 23,100 23,79 0,79 0,57 | - 23,24 23,57 13,57
        5 56 | 2,0 52,0 52,21.5 24,27 24,37 42,35 56,50 56,85 42,100 14,100 0,85 0,67 22,64 28,83 33,68.5 27,56 2,58
        6 57 | 14,0 43,0 56,15 56,31 34,35 28.5,17 23,39 43,37 57,51 57,85 43,100 14,100 0,84 0,16 | - 28.5,53 35,69 28.5,85 22,69
        7 53 | 0,0 53,0 53,24 34,100 9,100 27,27 0,21.5
        8 58 | 14,0 44,0 56,14 56,37 48,49 58,60 58,85 44,100 14,100 0,85 0,60 10,49 2,37 2,14 | - 29,15 35.5,28.5 29,42 22.5,28.5 | - 29,57 35.5,71 29,85 22.5,71
        9 57 | 43,100 14,100 1,85 1,69 23,65 28.5,83 34,61 14,63 0,49 0,15 14,0 43,0 57,16 57,84 | - 28.5,15 35,31 28.5,47 22,31
        € 64 | 21,0 50,0 64,16 64,34 43,38 37,16 31.5,36 51,36 49.5,46 30,46 30,54 48.5,54 47,64 31.5,64 37,84 43,62 64,66 64,84 50,100 21,100 7,84 7,64 0,64 0,54 6,54 6,46 0,46 0,36 7,36 7,16
        … 84 | 0,77 24,76 24,100 0,100 | + 30,77 54,76 54,100 30,100 | + 60,77 84,76 84,100 60,100
        . 24 | 0,77 24,76 24,100 0,100
        , 24 | 0,77 24,76 24,98 10,120 2,120 6,100 0,100
        : 24 | 0,27 24,26 24,50 0,50 | + 0,77 24,76 24,100 0,100
        ; 24 | 0,27 24,26 24,50 0,50 | + 0,77 24,76 24,98 10,120 2,120 6,100 0,100
        ! 27 | 0,0 27,0 21,68 6,68 | + 1.5,77 25.5,76 25.5,100 1.5,100
        ? 54 | 14,0 41,0 54,15 54,38 40,53 39,68 15,68 15,46 31,33 28,17 22,37 0,33 0,15 | + 15,77 39,76 39,100 15,100
        ' 22 | 0,0 22,0 11,36 4,36
        / 40 | 21,0 40,0 19,100 0,100
        - 30 | 0,40 30,39 30,60 0,61
        – 48 | 0,40 48,39 48,60 0,61
        · 22 | 0,39 22,38 22,61 0,61
        + 58 | 18,20 40,20 40,39 58,39 58,61 40,61 40,80 18,80 18,61 0,61 0,39 18,39
        « 78 | 19,8 41,8 24,50 41,92 19,92 0,50 | + 56,8 78,8 61,50 78,92 56,92 37,50
        » 78 | 0,8 22,8 41,50 22,92 0,92 17,50 | + 37,8 59,8 78,50 59,92 37,92 54,50
        ( 34 | 16,0 34,0 24,50 34,100 16,100 0,76 0,24
        ) 34 | 0,0 18,0 34,24 34,76 18,100 0,100 10,50
        % 92 | 10,0 30,0 40,11 40,37 30,48 10,48 0,37 0,11 | - 20,12 24.5,24 20,36 15.5,24 | - 72,64 76.5,76 72,88 67.5,76 | + 62,0 78,0 30,100 14,100 | + 62,52 82,52 92,63 92,89 82,100 62,100 52,89 52,63
        Œ 92 | 14,0 92,0 92,21.5 66,31.5 92,41.5 92,58.5 66,68.5 92,78.5 92,100 14,100 0,84 0,16 | - 30,15 41,50 30,85 23,50
        Æ 96 -3.6 0 | 0,100 0,0 96,0 96,21.5 70,31.5 96,41.5 96,58.5 70,68.5 96,78.5 96,100 46,100 46,77 31,77 22,100 | - 46,19 46,58 33,58
        ↑ 58 | 29,2 58,98 0,98
        ↓ 58 | 0,2 58,2 29,98
        ← 58 | 58,2 58,98 0,50
        → 58 | 0,2 58,50 0,98
        """)
    /// The small cut, for capitals up to 46 pixels: a triangle loses its point, so that the opening stays open.
    private static let small = signs(
        """
        E 51 | 0,0 51,0 51,20 23,25 23,36 48,40 48,60 23,64 23,75 51,80 51,100 0,100
        F 49 0 -1 | 0,0 49,0 49,20 23,25 23,38 46,42 46,63 23,66 23,100 0,100
        H 65 | 0,0 23,0 24,39 41,39 42,0 65,0 65,100 42,100 41,62 24,62 23,100 0,100
        K 64 | 0,0 23,0 23,38 38,0 64,0 47,49 64,100 38,100 23,63 23,100 0,100
        M 92 | 0,0 29,0 43,40 49,40 63,0 92,0 92,100 69,100 69,42 54,82 38,82 23,42 23,100 0,100
        N 68 | 0,0 25,0 45,50 45,0 68,0 68,100 43,100 23,50 23,100 0,100
        U 62 | 0,0 23,0 24,72 28,81 34,81 38,72 39,0 62,0 62,84 48,100 14,100 0,84
        V 63 3.6 -3.6 | 0,0 24,0 30,60 33,60 39,0 63,0 49,100 14,100
        W 96 2.4 -2.4 | 0,0 23,0 30,58 33,58 40,0 56,0 63,58 66,58 73,0 96,0 84,100 57,100 50,48 46,48 39,100 12,100
        O 60 | 14,0 46,0 60,16 60,84 46,100 14,100 0,84 0,16 | - 27,16 33,16 38,30 38,70 33,84 27,84 22,70 22,30
        C 57 | 14,0 43,0 57,16 57,36 36,40 33,17 27,17 22,30 22,70 27,83 33,83 36,60 57,64 57,84 43,100 14,100 0,84 0,16
        G 60 | 14,0 45,0 59,16 59,34 37,38 34,17 28,17 22,30 22,70 28,83 34,83 38,66 31,65 31,48 60,48 60,84 46,100 14,100 0,84 0,16
        0 57 | 14,0 43,0 57,16 57,84 43,100 14,100 0,84 0,16 | - 25.5,16 31.5,16 36.5,30 36.5,70 31.5,84 25.5,84 20.5,70 20.5,30
        6 57 | 14,0 43,0 56,15 56,31 34,35 28.5,17 23,39 43,37 57,51 57,85 43,100 14,100 0,84 0,16 | - 25.5,54 31.5,54 36,64 36,74 31.5,84 25.5,84 21,74 21,64
        8 58 | 14,0 44,0 56,14 56,37 48,49 58,60 58,85 44,100 14,100 0,85 0,60 10,49 2,37 2,14 | - 26,16 32,16 37,28 33,41 25,41 21,28 | - 25,57 33,57 37.5,70 32,84 26,84 20.5,70
        9 57 | 43,100 14,100 1,85 1,69 23,65 28.5,83 34,61 14,63 0,49 0,15 14,0 43,0 57,16 57,84 | - 31.5,46 25.5,46 21,36 21,26 25.5,16 31.5,16 36,26 36,36
        """)
    private static let lean = 3.6
    private static let missing = Sign(
        out: [P(0, 0), P(50, 0), P(50, 100), P(0, 100)], holes: [[P(8, 8), P(42, 8), P(42, 92), P(8, 92)]])
    private static let twins: [Character: Character] = ["’": "'", "‘": "'", "×": "+", "—": "–", "−": "–", "\u{2011}": "-"]

    private static func signs(_ table: String) -> [Character: Sign] {
        var all: [Character: Sign] = [:]
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: "|"), head = parts[0].split(separator: " ")
            func points(_ s: Substring) -> [P] {
                s.split(separator: " ").compactMap { q in
                    let n = q.split(separator: ",").compactMap { Double($0) }
                    return n.count == 2 ? P(n[0], n[1]) : nil
                }
            }
            var g = Sign(wide: Double(head[1])!, out: points(parts[1]))
            if head.count == 4 { (g.left, g.right) = (Double(head[2])!, Double(head[3])!) }
            for q in parts.dropFirst(2) {
                if q.hasPrefix(" -") { g.holes.append(points(q)) } else { g.loose.append(points(q)) }
            }
            all[Character(String(head[0]))] = g
        }
        // Accents stand above the line; the letter keeps its full height. The circumflex is one triangle, the cedilla half of one.
        func accent(_ kind: Character, _ c: Double) -> [[P]] {
            switch kind {
            case "´": return [[P(c - 13, -9), P(c - 3, -33), P(c + 21, -33), P(c + 7, -9)]]
            case "`": return [[P(c + 13, -9), P(c + 3, -33), P(c - 21, -33), P(c - 7, -9)]]
            case "^": return [[P(c - 21, -9), P(c, -35), P(c + 21, -9)]]
            default:
                return [
                    [P(c - 22, -31), P(c - 3, -31), P(c - 3, -10), P(c - 22, -10)],
                    [P(c + 3, -31), P(c + 22, -31), P(c + 22, -10), P(c + 3, -10)]
                ]
            }
        }
        for q in "ÉE´ ÈE` ÊE^ ËE¨ ÀA` ÂA^ ÄA¨ ÎI^ ÏI¨ ÔO^ ÖO¨ ÙU` ÛU^ ÜU¨ ŸY¨ ÁA´ ÍI´ ÓO´ ÚU´".split(separator: " ") {
            let k = Array(q)
            guard var g = all[k[1]] else { continue }
            g.loose = accent(k[2], g.wide / 2)
            if k[1] == "I" { g.loose = g.loose.map { $0.map { P(12.5 + ($0.x - 12.5) * 0.76, $0.y) } } }
            all[k[0]] = g
        }
        if var c = all["C"] {
            c.loose = [[P(20, 104), P(42, 104), P(27, 125)]]
            all["Ç"] = c
        }
        return all
    }
    private static func sign(_ c: Character, _ tiny: Bool) -> Sign {
        let c = twins[c] ?? c
        return (tiny ? small[c] : nil) ?? large[c] ?? missing
    }
    // The final SVG contours. The opening and icon take their shapes directly from these marks.
    static let eyes = [
        [P(14, 19), P(47, 42), P(21, 55)], [P(92, 19), P(59, 42), P(85, 55)]
    ]
    static let studio: [[[P]]] = [
        [[P(0, 0), P(35, 0), P(53, 27), P(71, 0), P(106, 0), P(86, 100), P(66, 100), P(53, 60), P(40, 100), P(20, 100)]] + eyes,
        [
            [
                P(111, 0), P(134, 0), P(129, 39), P(149, 39), P(154, 0), P(177, 0), P(177, 100), P(153, 100), P(151, 61), P(126, 61),
                P(119, 100), P(91, 100)
            ]
        ],
        [
            [P(196, 0), P(232, 0), P(245, 15), P(245, 85), P(232, 100), P(196, 100), P(183, 85), P(183, 15)],
            [P(214, 14), P(203, 50), P(214, 86), P(225, 50)]
        ],
        [[P(251, 0), P(304, 0), P(307, 20), P(275, 31), P(310, 42), P(312, 58), P(275, 69), P(315, 80), P(318, 100), P(251, 100)]],
        [[P(309, 0), P(333, 0), P(344, 63), P(355, 0), P(379, 0), P(363, 100), P(323, 100)]],
        [[P(384, 0), P(437, 0), P(437, 20), P(404, 31), P(437, 42), P(437, 58), P(404, 69), P(437, 80), P(437, 100), P(368, 100)]],
        [
            [P(443, 0), P(489, 0), P(504, 15), P(504, 41), P(492, 55), P(467, 64), P(467, 100), P(443, 100)],
            [P(467, 15), P(467, 46), P(486, 31)]
        ],
        [[P(469, 68), P(494, 59), P(512, 100), P(484, 100)]]
    ]
    private static let game: [[P]] = [
        [P(0, 0), P(49, 0), P(62, 15), P(56.5, 50), P(44, 65), P(25, 65), P(25, 100), P(0, 100)],
        [P(25, 15), P(25, 48), P(44, 32)],
        [P(69, 0), P(122, 0), P(132, 100), P(104, 100), P(95, 79), P(85, 100), P(54, 100)],
        [P(95, 17), P(81, 58), P(108, 58)],
        [P(127, 0), P(151, 0), P(171, 53), P(176, 0), P(198, 0), P(188, 100), P(168, 100), P(154, 48), P(159, 100), P(137, 100)],
        [P(203, 0), P(256, 0), P(266, 100), P(238, 100), P(229, 79), P(219, 100), P(193, 100)],
        [P(229, 17), P(215, 58), P(242, 58)],
        [
            P(261, 0), P(293, 0), P(309, 44), P(325, 0), P(355, 0), P(355, 100), P(331, 100), P(331, 42), P(317, 100), P(301, 100),
            P(286, 42), P(286, 100), P(271, 100)
        ],
        [P(360, 0), P(415, 0), P(415, 20), P(382, 31), P(415, 42), P(415, 58), P(382, 69), P(415, 80), P(388, 100), P(360, 100)]
    ]

    static let initial = path(Array(game.prefix(2)))
    private static let corner = path([[P(388, 100), P(415, 80), P(415, 100)]])

    static func path(_ parts: [[P]], scale: CGFloat = 1) -> CGPath {
        let path = CGMutablePath()
        for part in parts {
            path.addLines(between: part.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
            path.closeSubpath()
        }
        return path
    }

    /// The loading page and the view over the roofs share a baseline, even on very wide displays.
    static func titleFrame(_ size: CGSize) -> CGRect {
        let w = min(size.width * 0.9, size.height * 1.62)
        return CGRect(x: (size.width - w) / 2, y: w * 0.044 / 0.9, width: w, height: w / 4.15)
    }

    private static func blank(_ c: Character) -> Bool { c == " " || c == "\u{a0}" || c == "\u{202f}" }
    /// the signs of a text that nobody has cut yet
    static func uncut(_ text: String) -> Set<Character> {
        Set(proper(text).filter { !blank($0) && large[twins[$0] ?? $0] == nil })
    }
    private static func proper(_ text: String) -> String { text.uppercased().precomposedStringWithCanonicalMapping }

    /// the same chances for the same word, always
    private struct Chance {
        var h: UInt32 = 2_166_136_261
        init(_ s: String) { for c in s.unicodeScalars { h = (h ^ c.value) &* 16_777_619 } }
        mutating func next() -> Double {
            h = h &+ 0x6D2B_79F5
            var t = (h ^ (h >> 15)) &* (1 | h)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
        mutating func shake(_ k: Double) -> Double { (next() - 0.5) * 2 * k }
    }
    private static func area(_ p: [P]) -> Double {
        p.indices.reduce(0) { s, i in
            let a = p[i], b = p[(i + 1) % p.count]
            return s + a.x * b.y - b.x * a.y
        }
    }

    static func word(_ text: String, _ height: CGFloat, _ manner: Manner = Manner()) -> Word {
        let text = proper(text), chars = Array(text), h = Double(height), s = h / 100, tiny = manner.small ?? (h <= 46)
        let gap = manner.gap ?? (tiny ? max(6, 230 / h) : 4.7), wild = 0.25
        let space = manner.space ?? (tiny ? 30 : 28), open = tiny ? 1.25 : 1.2
        if text == Word.Mark.game.rawValue { return Word(path: path(game, scale: s), width: 415 * s, height: height, mark: .game) }
        if text == Word.Mark.studio.rawValue {
            return Word(path: path(studio.flatMap { $0 }, scale: s), width: 512 * s, height: height, mark: .studio)
        }
        var R = Chance(text), x = 0.0, bound: Double?, parts: [[P]] = [], lo = Double.infinity, hi = -lo
        for (i, c) in chars.enumerated() {
            if blank(c) {
                x += space - gap
                bound = nil
                continue
            }
            let g = sign(c, tiny), w = g.wide,
                after = i + 1 < chars.count && !blank(chars[i + 1]) ? chars[i + 1] : nil
            // the cut on the right is the left cut of the neighbour
            let sl = bound ?? (g.left + R.shake(wild))
            var sr = max(-lean, min(lean, g.right + (after.map { sign($0, tiny).left } ?? 0))) + R.shake(wild)
            // the foot of an A goes under the bowl of a P
            if let after, "PFTY7".contains(c), "AÀÂÄÆ".contains(after) { sr -= 4.4 }
            bound = sr
            func put(_ p: [P], hole: Bool = false) -> [P] {
                var q = p
                if hole {
                    let cx = p.reduce(0) { $0 + $1.x } / Double(p.count), flat = p.count == 3 && p.contains { $0.x == 24 }
                    let wide = tiny && small[c] != nil ? 1 : open
                    q = p.map { P(flat ? 24 + ($0.x - 24) * open : cx + ($0.x - cx) * wide, $0.y) }
                    if area(q) > 0 { q.reverse() }
                } else if area(q) < 0 {
                    q.reverse()
                }
                q = q.map { a in
                    let edge = !hole && (a.x < 0.5 || a.x > w - 0.5 || a.y < 0.5 || a.y > 99.5), t = (a.y - 50) / 50
                    let at = x + a.x + sl * t * max(0, 1 - a.x / 23) + sr * t * max(0, 1 - (w - a.x) / 23)
                    let dx = edge ? 0 : R.shake(wild) * 0.5, dy = edge ? 0 : R.shake(wild) * 0.5
                    return P(at + dx, a.y + dy) * s
                }
                // a long cut is taken in two bites, so it bends a hair; there is no noise on it
                let bend = 0.45 * wild * s * (hole ? 0.4 : 1)
                var out: [P] = []
                for i in q.indices {
                    let a = q[i], d = q[(i + 1) % q.count] - a, L = (d.x * d.x + d.y * d.y).squareRoot()
                    out.append(a)
                    if L > 44 * s {
                        let t = 0.5 + (R.next() - 0.5) * 0.3, off = R.shake(bend)
                        out.append(a + d * t + P(-d.y, d.x) / L * off)
                    }
                }
                for p in out {
                    lo = min(lo, p.x)
                    hi = max(hi, p.x)
                }
                return out
            }
            parts.append(put(g.out))
            for p in g.holes { parts.append(put(p, hole: true)) }
            for p in g.loose { parts.append(put(p)) }
            x += w + gap
        }
        if parts.isEmpty { (lo, hi) = (0, 0) }
        var shift = CGAffineTransform(translationX: -lo, y: 0)
        return Word(path: path(parts).copy(using: &shift)!, width: hi - lo, height: height)
    }
    /// a word as wide as asked for
    static func word(_ text: String, wide: CGFloat) -> Word {
        let one = word(text, 100, .large)
        return one.scaled(by: one.width > 0 ? wide / one.width : 0)
    }
}

/// Small text pairs are checked in LookTest.
enum Paper {
    static func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    static let ink = rgb(0x101011), white = rgb(0xFFFFFF), rose = rgb(0xFF9DB0), fold = rgb(0xEC829A)
    static let danger = rgb(0xC01431), shade = ink.copy(alpha: 0.36)!
    static let police = rgb(0), dimBar = rgb(0x8C8C8C), emptyBar = rgb(0xD9D9D9), patrol = rgb(0xC0C0C0)
    static let quiet = mix(ink, white, 0.32), faint = mix(ink, white, 0.83)
    // Zélie, Gustave, Vesper, the Baron and the narrator.
    static let people = [rose, mix(rose, white, 0.6), fold, mix(ink, white, 0.76), white]
    static let street = mix(ink, white, 0.53), avenue = mix(ink, white, 0.35)
    static let lane = mix(ink, white, 0.67), path = mix(ink, white, 0.76)
    static let garden = rgb(0xD4E3DA), water = rgb(0xBCCDDC)
    /// Water, houses, courtyards, gardens, other ground and sports grounds.
    static let land = [water, mix(ink, white, 0.91), white, garden, mix(ink, white, 0.96), mix(garden, white, 0.35)]

    static func mix(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let p = a.components!, q = b.components!, m = (0..<3).map { p[$0] + (q[$0] - p[$0]) * t }
        return CGColor(srgbRed: m[0], green: m[1], blue: m[2], alpha: 1)
    }
    /// how much light a colour gives back, 0 to 1
    static func bright(_ c: CGColor) -> CGFloat {
        zip(c.components!, [0.2126, 0.7152, 0.0722]).reduce(0) {
            $0 + ($1.0 <= 0.04045 ? $1.0 / 12.92 : CGFloat(pow(Double($1.0 + 0.055) / 1.055, 2.4))) * CGFloat($1.1)
        }
    }
    /// 1 to 21; small words need 4.5
    static func contrast(_ a: CGColor, _ b: CGColor) -> CGFloat {
        let p = bright(a), q = bright(b)
        return (max(p, q) + 0.05) / (min(p, q) + 0.05)
    }
    /// one angle for everything: 6 degrees, the side of our A
    static let angle = CGFloat(tan(6 * Double.pi / 180))

    static func bold(_ size: CGFloat) -> CTFont { CTFontCreateWithName("Charter-Bold" as CFString, size, nil) }
    static func plain(_ size: CGFloat) -> CTFont { CTFontCreateWithName("Charter-Roman" as CFString, size, nil) }

    /// Typographic apostrophes everywhere, and in French the space that no line may break before € ? ! : ; % and inside « ».
    static func proper(_ text: String, french: Bool) -> String {
        var s = text.replacingOccurrences(of: "'", with: "’")
        guard french else { return s }
        for c in ["€", "?", "!", ":", ";", "%", "»"] {
            s = s.replacingOccurrences(of: "[ \u{a0}\u{202f}]+" + (c == "?" ? "\\?" : c), with: "\u{a0}" + c, options: .regularExpression)
        }
        return s.replacingOccurrences(of: "« ", with: "«\u{a0}")
    }

    static func line(_ text: String, _ font: CTFont, _ colour: CGColor) -> CTLine {
        let look = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: colour] as [CFString: Any]
        // the space that never breaks is twice as wide in Charter
        let text = text.replacingOccurrences(of: "\u{a0}", with: " ").replacingOccurrences(of: "\u{202f}", with: " ")
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, look as CFDictionary))
    }
    static func width(_ l: CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) - CGFloat(CTLineGetTrailingWhitespaceWidth(l))
    }
    /// a line of text with its base line at `y`, in a picture whose y points down
    static func put(_ l: CTLine, _ c: CGContext, _ x: CGFloat, _ y: CGFloat) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: 1, y: -1)
        c.textMatrix = .identity
        c.textPosition = .zero
        CTLineDraw(l, c)
        c.restoreGState()
    }
    /// Charter copy with a baseline and an optional right limit.
    static func text(
        _ s: String, _ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ ink: CGColor,
        bold heavy: Bool = false, wide: CGFloat = .infinity, centre: Bool = false
    ) {
        let font = heavy ? bold : plain
        var l = line(s, font(size), ink)
        if width(l) > wide { l = line(s, font(size * wide / width(l)), ink) }
        put(l, c, centre ? x - width(l) / 2 : x, y)
    }

    /// breaks a text into as few lines as possible that are no wider than `wide`, all of about the same length
    static func wrap(_ text: String, _ font: CTFont, wide: CGFloat) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        func lines(_ limit: CGFloat) -> [String] {
            var out: [String] = [], now = ""
            for w in words {
                let next = now.isEmpty ? w : now + " " + w
                if !now.isEmpty && width(line(next, font, ink)) > limit {
                    out.append(now)
                    now = w
                } else {
                    now = next
                }
            }
            return now.isEmpty ? out : out + [now]
        }
        let first = lines(wide)
        guard first.count > 1 else { return first }
        var lo = wide / 2, hi = wide
        for _ in 0..<7 {
            let mid = (lo + hi) / 2
            if lines(mid).count > first.count { lo = mid } else { hi = mid }
        }
        return lines(hi)
    }
    static func polygon(_ p: [(CGFloat, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }
    /// The health, or anything else that is counted: a row of triangles, back to back, of which `n` are left.
    static func row(_ n: Int, of all: Int, _ box: CGRect) -> CGPath {
        let path = CGMutablePath(), p = box.width / CGFloat(all + 1), c: CGFloat = 2.3
        for i in 0..<max(0, n) {
            let a = box.minX + CGFloat(i) * p, t = box.minY, b = box.maxY
            path.addPath(
                polygon(i % 2 == 1 ? [(a + c, t), (a + 2 * p - c, t), (a + p, b)] : [(a + c, b), (a + p, t), (a + 2 * p - c, b)]))
        }
        return path
    }
}

/// A message: one strip of paper in two or three pieces (who, what, how much). The free side leans 6 degrees, the cuts between the pieces too.
struct Strip {
    enum Side { case left, right, none }
    enum Thing {
        case cut(String, CGFloat, Cut.Manner = Cut.Manner())
        case text(String, CGFloat)
        case lines([String], CGFloat)
        case arrow(CGFloat, CGFloat)
        /// room for something that is laid on top later
        case room(CGFloat)
        /// so many triangles of a row, and how wide the row is
        case row(Int, of: Int, CGFloat)
        /// the word on a police car, and bars beside it
        case police(String, CGFloat)
        case bars(Int, of: Int, dim: Bool)
    }
    struct Piece {
        var things: [Thing], paper: CGColor = Paper.ink, ink: CGColor = Paper.white
        var left: CGFloat = 18, right: CGFloat = 17, gap: CGFloat = 14
        /// the least width
        var least: CGFloat = 0
    }
    var pieces: [Piece], height: CGFloat = 62
    /// the outer side that stands straight, usually the one towards the edge of the picture
    var straight = Side.left
    static let gap: CGFloat = 4

    static func leading(_ size: CGFloat) -> CGFloat { size * 1.22 }
    private static func size(_ t: Thing) -> CGFloat {
        switch t {
        case .cut(let s, let h, let m): return Cut.word(s, h, m).width
        case .text(let s, let h): return Paper.width(Paper.line(s, Paper.bold(h), Paper.ink))
        case .lines(let l, let h): return l.map { Paper.width(Paper.line($0, Paper.bold(h), Paper.ink)) }.max() ?? 0
        case .arrow(let w, _), .room(let w), .row(_, _, let w): return w
        case .police(let s, let h): return Paper.width(plate(s, h))
        case .bars(_, let n, _): return CGFloat(n) * 19 - 5
        }
    }
    private static func plate(_ s: String, _ h: CGFloat) -> CTLine {
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, h, nil)
        let look =
            [kCTFontAttributeName: font, kCTForegroundColorAttributeName: Paper.police, kCTKernAttributeName: h * 0.03] as [CFString: Any]
        return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, s as CFString, look as CFDictionary))
    }
    /// where every piece begins and ends, without the lean
    func spans() -> [ClosedRange<CGFloat>] {
        var x: CGFloat = 0
        return pieces.map { p in
            let inside = p.things.reduce(0) { $0 + Strip.size($1) } + p.gap * CGFloat(max(0, p.things.count - 1))
            let w = max(p.least, p.left + inside + p.right)
            defer { x += w }
            return x...(x + w)
        }
    }
    /// how far the leaning side reaches past the strip
    var over: CGFloat { height * Paper.angle }
    var width: CGFloat { spans().last?.upperBound ?? 0 }

    /// breaks its longest sentence into lines, so that the strip is no wider than this
    func fitted(_ wide: CGFloat) -> Strip {
        var s = self, best: (Int, Int, String, CGFloat)?, most: CGFloat = 0
        guard width > wide else { return s }
        for (i, p) in pieces.enumerated() {
            for (k, t) in p.things.enumerated() {
                if case .text(let words, let h) = t, Strip.size(t) > most { (best, most) = ((i, k, words, h), Strip.size(t)) }
            }
        }
        guard let (i, k, words, h) = best else { return s }
        let lines = Paper.wrap(words, Paper.bold(h), wide: max(h * 7, most - (width - wide)))
        s.pieces[i].things[k] = .lines(lines, h)
        s.height += Strip.leading(h) * CGFloat(lines.count - 1)
        return s
    }

    /// Draws the strip with its straight corner at the origin. Returns where the room of `.room` is, from the left.
    @discardableResult func draw(_ c: CGContext) -> [CGFloat] {
        let spans = spans(), h = height, L = over, g = Strip.gap, dir: CGFloat = straight == .right ? -1 : 1
        var rooms: [CGFloat] = []
        for (i, p) in pieces.enumerated() {
            let a = spans[i].lowerBound, b = spans[i].upperBound
            var l0 = a, l1 = a, r0 = b, r1 = b
            if i > 0 {
                l0 = a + g / 2 - dir * L / 2
                l1 = a + g / 2 + dir * L / 2
            } else if straight != .left {
                l1 = a - L
            }
            if i < pieces.count - 1 {
                r0 = b - g / 2 - dir * L / 2
                r1 = b - g / 2 + dir * L / 2
            } else if straight != .right {
                r1 = b + L
            }
            let ink = p.ink
            c.setFillColor(p.paper)
            c.addPath(Paper.polygon([(l0, 0), (r0, 0), (r1, h), (l1, h)]))
            c.fillPath()
            var x = a + p.left
            for t in p.things {
                let w = Strip.size(t)
                c.setFillColor(ink)
                switch t {
                case .cut(let s, let size, let m):
                    let word = Cut.word(s, size, m)
                    let top = min((h - size) / 2, h - word.bounds.maxY - 2)
                    word.draw(c, x, max(2 - word.bounds.minY, top), ink)
                case .text(let s, let size):
                    let f = Paper.bold(size)
                    Paper.put(Paper.line(s, f, ink), c, x, h / 2 + CTFontGetCapHeight(f) / 2)
                case .lines(let l, let size):
                    let f = Paper.bold(size), step = Strip.leading(size), top = h / 2 - step * CGFloat(l.count - 1) / 2
                    for (k, s) in l.enumerated() {
                        Paper.put(Paper.line(s, f, ink), c, x, top + step * CGFloat(k) + CTFontGetCapHeight(f) / 2)
                    }
                case .arrow(let w, let high):
                    c.addPath(Paper.polygon([(x, h / 2 - high / 2), (x + w, h / 2), (x, h / 2 + high / 2)]))
                    c.fillPath()
                case .room: rooms.append(x)
                case .row(let n, let all, let w):
                    c.addPath(Paper.row(n, of: all, CGRect(x: x, y: h / 2 - 8.5, width: w, height: 17)))
                    c.fillPath()
                case .police(let s, let size): Paper.put(Strip.plate(s, size), c, x, h / 2 + size * 0.357)
                case .bars(let n, let all, let dim):
                    for k in 0..<all {
                        c.setFillColor(k < n ? (dim ? Paper.dimBar : Paper.police) : Paper.emptyBar)
                        c.fill(CGRect(x: x + CGFloat(k) * 19, y: h / 2 - 15, width: 14, height: 30))
                    }
                }
                x += w + p.gap
            }
        }
        return rooms
    }
}

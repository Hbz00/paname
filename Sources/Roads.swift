import Foundation
import simd

struct RoadNode {
    var p: V2
    var edges: [Int] = []
    var lights = false
    var ring = false
    var phase: Float = 0
    // group: junctions whose lights change together, 0 none; axis: their main street
    var group = 0
    var axis = V2(0, 1)
}
struct RoadEdge {
    // lanes: for each direction, 0 as many as there is room for; half, shift: free roadway as measured, half its width and how far its middle lies to the right of the line a -> b; stretch: number of a street that takes cars from one end only at a time, along: a -> b is its first direction; wide: measured from kerb to kerb, 0 = by its class
    var a: Int, b: Int, cls: Int, name: String, oneway = false, bridge = false, dead = false, wide: Float = 0, half: Float = 0,
        shift: Float = 0, lanes = 0, stretch = -1, along = true
    var w: Float { wide > 0 ? wide : Roads.width[cls] }
}
enum FaceKind: Equatable { case block, water, park(Int), monument(Int), void }
struct Face {
    var n: [Int]
    var kind: FaceKind
}

/// Planar road network. Everything (blocks, traffic, GPS, minimap) derives from this.
final class Roads {
    static let width: [Float] = [10.5, 12.5, 17, 25, 17]  // curb to curb. 4 = roundabout
    static let walk: [Float] = [2.7, 3.6, 5.6, 8.5, 5.6]
    var nodes: [RoadNode] = []
    var edges: [RoadEdge] = []
    var faces: [Face] = []
    var edgeOf: [UInt64: Int] = [:]
    var exits: [Kind: [Float]] = [:]
    lazy var blind: [Bool] = Driver.blind(self)
    var rng = RNG(75001), inside: [[Int]] = []  // inside: cars in every narrow stretch, by direction

    // MARK: authored map (metres, x east, y = south)
    static let river: [(Float, Float, Float)] = [
        (-1440, 330, 36), (-1250, 70, 36), (-1140, -80, 36), (-1062, -190, 36), (-975, -268, 36), (-880, -300, 36),
        (-740, -306, 36), (-620, -300, 36), (-500, -272, 36), (-380, -218, 38), (-280, -172, 52), (-215, -147, 74),
        (-160, -112, 92), (-20, -18, 92), (60, 38, 84), (110, 66, 76), (195, 112, 70), (262, 185, 46), (320, 262, 36),
        (460, 400, 36), (700, 560, 36), (1010, 740, 36)
    ]
    static let rounds: [(String, V2, Float)] = [
        ("Place de l'Étoile", V2(-1005, -578), 58), ("Place de la Concorde", V2(-540, -392), 46),
        ("Place de la Bastille", V2(362, -8), 32), ("Place de la République", V2(255, -405), 36),
        ("Place de la Nation", V2(820, 128), 44), ("Place d'Italie", V2(105, 600), 36), ("Place Denfert", V2(-318, 530), 30),
        ("Place Pigalle", V2(-250, -800), 24)
    ]
    static let parks: [(V2, Int, String)] = [
        (V2(-905, -20), 0, "Champ de Mars"), (V2(-410, -315), 1, "Tuileries"), (V2(-265, 200), 2, "Luxembourg"),
        (V2(-702, -200), 3, "Esplanade"), (V2(-658, -200), 3, "Esplanade"), (V2(-125, -872), 4, "Square du Sacré-Cœur"),
        (V2(-760, -760), 5, "Parc Monceau"), (V2(-1140, -285), 6, "Jardins du Trocadéro"), (V2(600, -560), 7, "Buttes")
    ]
    static let monuments: [(V2, Int, String)] = [
        (V2(-995, -118), 0, "Tour Eiffel"), (V2(-1005, -578), 1, "Arc de Triomphe"), (V2(-30, -22), 2, "Notre-Dame"),
        (V2(-125, -955), 3, "Sacré-Cœur"), (V2(-45, 248), 4, "Panthéon"), (V2(-683, -40), 5, "Invalides"),
        (V2(-335, -552), 6, "Opéra"), (V2(-501, -530), 7, "La Madeleine"), (V2(-540, -392), 8, "Concorde"),
        (V2(-250, -262), 9, "Louvre"), (V2(362, -8), 10, "Bastille"), (V2(255, -405), 11, "République"),
        (V2(820, 128), 12, "Nation"), (V2(-250, -800), 13, "Moulin des Trois Chats"), (V2(125, -800), 14, "Gare du Nord"),
        (V2(105, 600), 15, "Place d'Italie"), (V2(-318, 530), 16, "Denfert"), (V2(-530, 330), 17, "Tour du Maine")
    ]

    static func P(_ a: [Float]) -> [V2] { stride(from: 0, to: a.count, by: 2).map { V2(a[$0], a[$0 + 1]) } }

    struct Seg {
        var a: V2
        var b: V2
        var cls: Int
        var name: String
        var oneway: Bool
    }

    func riverSide(_ sgn: Float) -> [V2] {
        let r = Roads.river
        return r.indices.map { i in
            let p = V2(r[i].0, r[i].1)
            let q0 = i > 0 ? V2(r[i - 1].0, r[i - 1].1) : p, q1 = i < r.count - 1 ? V2(r[i + 1].0, r[i + 1].1) : p
            let d = norm(q1 - q0)
            return p + V2(d.y, -d.x) * (r[i].2 * sgn)  // +1: north bank
        }
    }

    func authored() -> [Seg] {
        var s: [Seg] = []
        func road(_ name: String, _ cls: Int, _ pts: [V2], closed: Bool = false, oneway: Bool = false) {
            for i in 0..<(pts.count - 1) { s.append(Seg(a: pts[i], b: pts[i + 1], cls: cls, name: name, oneway: oneway)) }
            if closed { s.append(Seg(a: pts.last!, b: pts[0], cls: cls, name: name, oneway: oneway)) }
        }
        func L(_ name: String, _ cls: Int, _ a: [Float], closed: Bool = false) { road(name, cls, Roads.P(a), closed: closed) }
        let north = riverSide(1), south = riverSide(-1)
        road("Quai Rive Droite", 2, north)
        road("Quai Rive Gauche", 2, south)
        // edge of the world
        L(
            "Boulevard Périphérique", 3,
            [
                -1390, -760, -1010, -985, -500, -1120, 80, -1140, 500, -1060, 800, -800, 980, -320, 1010, 180, 985, 480,
                910, 740, 560, 800, 100, 790, -400, 740, -900, 620, -1290, 460, -1410, 200, -1430, -300
            ], closed: true)
        // islands
        L("Quai de l'Île", 1, [-200, -138, -142, -144.5, 48.5, -23.8, 64, 15.6, 42, 48.8, -0.5, 49.2, -184, -81.5], closed: true)
        L("Quai Saint-Louis", 1, [92, 28, 215, 92, 214, 122, 190, 138, 74, 78, 72, 50], closed: true)
        L("Pont Saint-Louis", 0, [64, 15.6, 92, 28])
        // bridges
        L("Pont Neuf", 1, [-139, -205, -165, -142, -208, -40])
        L("Boulevard de Sébastopol", 2, [158, -660, 60, -400, -20, -218, -62, -150])
        L("Pont au Change", 2, [-62, -150, -92, -66, -118, 24])
        L("Boulevard Saint-Michel", 2, [-118, 24, -128, 120, -162, 250, -236, 370])
        L("Pont de Sully", 1, [240, 32, 215, 92, 190, 138, 158, 172])
        L("Pont d'Austerlitz", 1, [362, -8, 330, 120, 306, 200, 262, 252, 200, 330])
        L("Pont Royal", 1, [-335, -345, -346, -232, -372, -140, -420, -60])
        L("Pont de la Concorde", 2, [-540, -392, -560, -290, -590, -215])
        L("Pont Alexandre III", 2, [-680, -500, -680, -345, -680, -270, -680, -110])
        L("Pont de l'Alma", 1, [-1005, -578, -900, -338, -870, -262, -820, -130])
        L("Pont d'Iéna", 1, [-1110, -262, -1086, -217, -1038, -163])
        L("Pont de Bir-Hakeim", 1, [-1260, -210, -1175, -108, -1108, -55, -1040, 20])
        L("Pont Mirabeau", 1, [-1420, -20, -1290, 30, -1215, 100, -1080, 180])
        L("Pont de Bercy", 1, [600, 250, 480, 360, 430, 440, 300, 530])
        L("Pont de Tolbiac", 1, [800, 380, 725, 520, 680, 600, 600, 800])
        // right bank
        L("Avenue des Champs-Élysées", 3, [-1005, -578, -540, -392])
        L("Avenue de la Grande Armée", 3, [-1005, -578, -1390, -740])
        L("Avenue Foch", 3, [-1005, -578, -1430, -470])
        L("Avenue Victor Hugo", 1, [-1005, -578, -1260, -400, -1432, -290])
        L("Avenue Kléber", 1, [-1005, -578, -1110, -340])
        L("Avenue d'Iéna", 1, [-1005, -578, -985, -302])
        L("Avenue Marceau", 1, [-1110, -340, -985, -430, -900, -338])
        L("Avenue de Wagram", 2, [-1005, -578, -900, -800, -870, -1022])
        L("Avenue Hoche", 1, [-1005, -578, -820, -700])
        L("Avenue Mac-Mahon", 1, [-1005, -578, -1030, -770, -1010, -985])
        L("Avenue Carnot", 1, [-1005, -578, -1200, -870])
        L("Boulevard Haussmann", 2, [-1005, -578, -700, -606, -390, -606, -285, -600, -130, -500])
        L("Boulevard Pereire", 1, [-1200, -640, -1030, -770, -900, -800])
        L("Boulevard de Courcelles", 2, [-900, -800, -700, -830, -420, -850, -250, -800])
        L("Boulevard de Clichy", 2, [-250, -800, -170, -790, -40, -800, 60, -850, 200, -880, 330, -880])
        L("Boulevard de la Villette", 2, [330, -880, 420, -700, 490, -520, 680, -272, 820, 128])
        L("Rue Royale", 2, [-540, -392, -501, -478])
        L("Place de la Madeleine", 1, [-545, -478, -457, -478, -457, -583, -545, -583], closed: true)
        L("Boulevard Malesherbes", 2, [-545, -583, -700, -720, -760, -840])
        L("Grands Boulevards", 2, [-457, -490, -335, -500, -130, -500, 40, -475, 130, -448, 255, -405])
        L("Boulevard du Temple", 2, [255, -405, 340, -220, 362, -8])
        L("Avenue de l'Opéra", 2, [-262, -330, -335, -500])
        L("Place de l'Opéra", 1, [-385, -497, -385, -606])
        L("Place de l'Opéra", 1, [-285, -500, -285, -600])
        L("Rue de Rivoli", 2, [-540, -392, -335, -345, -262, -330, -170, -290, -20, -218, 60, -180, 200, -105, 362, -8])
        L("Rue du Louvre", 1, [-170, -290, -170, -200])
        L("Rue du Louvre", 1, [-170, -290, -120, -400, -130, -500])
        L("Rue de Rennes", 1, [-310, 0, -385, 140, -440, 262])
        L("Rue La Fayette", 1, [-285, -600, -120, -650, 60, -700, 200, -740, 330, -880])
        L("Boulevard de Magenta", 2, [255, -405, 158, -660, 60, -850, 40, -1000, 80, -1140])
        L("Rue des Martyrs", 1, [-130, -500, -170, -650, -250, -800])
        L("Rue de Dunkerque", 1, [60, -735, 60, -850])
        L("Rue de Maubeuge", 1, [190, -738, 192, -880])
        L("Rue de Clichy", 1, [-390, -606, -420, -850, -480, -1120])
        L("Avenue de Saint-Ouen", 1, [-250, -800, -300, -960, -260, -1128])
        L("Rue Custine", 1, [-300, -960, -210, -1040, -60, -1050, 40, -1000])
        L("Rue du Chevalier", 0, [-175, -910, -75, -910, -75, -1002, -175, -1002], closed: true)
        L("Square Willette", 0, [-175, -910, -170, -838, -80, -838, -75, -910])
        L("Rue de Steinkerque", 0, [-125, -838, -125, -795])
        L("Rue Lepic", 0, [-175, -960, -230, -930, -270, -870])
        L("Rue Ramey", 0, [-75, -960, -10, -930, 40, -1000])
        L("Avenue Jean Jaurès", 2, [330, -880, 560, -1035])
        L("Avenue de la République", 1, [255, -405, 460, -330, 680, -272])
        L("Boulevard Voltaire", 2, [255, -405, 520, -160, 820, 128])
        L("Rue du Faubourg du Temple", 1, [255, -405, 380, -470, 490, -520])
        L("Rue de Belleville", 1, [490, -520, 700, -600, 890, -640])
        L("Avenue Gambetta", 1, [680, -272, 780, -400, 700, -600])
        L("Rue de Bagnolet", 1, [680, -272, 850, -240, 985, -240])
        L("Rue de la Roquette", 1, [362, -8, 520, -160, 680, -272])
        L("Rue du Faubourg Saint-Antoine", 2, [362, -8, 600, 80, 820, 128])
        L("Avenue Daumesnil", 1, [362, -8, 470, 170, 600, 250, 800, 380, 995, 400])
        L("Cours de Vincennes", 3, [820, 128, 1010, 150])
        L("Avenue du Trône", 1, [820, 128, 800, 380])
        L("Rue de Turenne", 1, [340, -220, 200, -280, 60, -400])
        L("Rue des Archives", 0, [60, -180, 80, -300, 130, -448])
        L("Rue de Meaux", 1, [420, -700, 640, -720, 800, -800])
        L("Rue Manin", 1, [490, -520, 520, -640, 640, -720, 700, -600])
        L("Avenue Georges Mandel", 1, [-1110, -262, -1260, -210, -1430, -200])
        L("Place du Trocadéro", 1, [-1110, -340, -1190, -300, -1260, -210])
        L("Place du Trocadéro", 1, [-1110, -340, -1040, -262])
        L("Rue de Lisbonne", 0, [-820, -700, -700, -720])
        L("Rue de Prony", 0, [-820, -700, -835, -810])
        // left bank
        L("Avenue de la Bourdonnais", 1, [-983.5, -214, -897.7, -123, -778, 4])
        L("Avenue de Suffren", 1, [-1092.5, -112, -1006.7, -21, -887, 106, -900, 250])
        L("Avenue Gustave Eiffel", 0, [-897.7, -123, -1006.7, -21])
        L("Avenue de la Motte-Picquet", 2, [-740, -20, -778, 4, -887, 106, -1050, 230, -1200, 330, -1290, 460])
        L("Avenue de Tourville", 1, [-740, -110, -620, -110, -620, 30, -740, 30], closed: true)
        L("Rue de Constantine", 1, [-635, -110, -635, -268])
        L("Rue Fabert", 1, [-725, -110, -725, -270])
        L("Rue Saint-Dominique", 1, [-420, -60, -520, -130, -635, -170])
        L("Rue Saint-Dominique", 1, [-725, -170, -820, -130, -897.7, -123])
        L("Boulevard des Invalides", 2, [-620, 30, -560, 150, -440, 262])
        L("Boulevard Saint-Germain", 2, [-590, -240, -520, -130, -420, -60, -310, 0, -200, 66, -128, 120, 20, 150, 120, 168, 180, 172])
        L("Boulevard Raspail", 2, [-420, -60, -440, 262, -390, 400, -318, 530])
        L("Boulevard du Montparnasse", 2, [-740, 30, -640, 180, -590, 262, -440, 262, -236, 370, -80, 430, 60, 440, 200, 330])
        L("Rue du Départ", 1, [-590, 262, -590, 400, -470, 400, -440, 262])
        L("Rue de Vaugirard", 1, [-590, 400, -760, 440, -900, 620])
        L("Avenue du Maine", 1, [-470, 400, -318, 530])
        L("Rue Lecourbe", 1, [-590, 262, -900, 250, -1050, 230])
        L("Rue de Médicis", 1, [-330, 110, -190, 145, -205, 300, -345, 280], closed: true)
        L("Rue Soufflot", 1, [-196, 200, -145, 185, -95, 205])
        L("Rue Vavin", 1, [-338, 200, -440, 190])
        L("Rue de Tournon", 1, [-260, 128, -255, 34])
        L("Rue Auguste Comte", 1, [-270, 291, -290, 341])
        L("Place du Panthéon", 0, [-95, 205, 5, 220, -5, 300, -105, 285], closed: true)
        L("Rue Mouffetard", 0, [-5, 300, 60, 440])
        L("Rue Monge", 1, [20, 150, 5, 220])
        L("Rue des Écoles", 1, [5, 220, 110, 250, 200, 330])
        L("Avenue des Gobelins", 2, [60, 440, 105, 600])
        L("Boulevard de l'Hôpital", 2, [200, 330, 160, 470, 105, 600])
        L("Boulevard Arago", 2, [-318, 530, -80, 560, 105, 600])
        L("Avenue du Général Leclerc", 2, [-318, 530, -400, 740])
        L("Boulevard Vincent Auriol", 2, [105, 600, 300, 530, 430, 440])
        L("Avenue de Choisy", 1, [105, 600, 100, 790])
        L("Rue de Tolbiac", 1, [105, 600, 400, 690, 640, 680])
        L("Boulevard Brune", 1, [-760, 440, -560, 560, -400, 740])
        return s
    }

    // MARK: planarisation

    static func key(_ a: Int, _ b: Int) -> UInt64 { UInt64(min(a, b)) << 32 | UInt64(max(a, b)) }

    func addEdge(_ a: Int, _ b: Int, _ cls: Int, _ name: String, _ oneway: Bool) {
        if a == b { return }
        let k = Roads.key(a, b)
        if let e = edgeOf[k] {
            if edges[e].cls < cls && cls != 4 {
                edges[e].cls = cls
                edges[e].name = name
            }
            return
        }
        edgeOf[k] = edges.count
        nodes[a].edges.append(edges.count)
        nodes[b].edges.append(edges.count)
        edges.append(RoadEdge(a: a, b: b, cls: cls, name: name, oneway: oneway))
    }

    func build() {
        var segs = authored()
        // roundabouts: cut segments at the circle
        var ringAngles: [[Float]] = Array(repeating: [], count: Roads.rounds.count)
        for (ri, rd) in Roads.rounds.enumerated() {
            var next: [Seg] = []
            for s in segs {
                let ia = dist(s.a, rd.1) < rd.2, ib = dist(s.b, rd.1) < rd.2
                if ia && ib { continue }
                let d = s.b - s.a, f = s.a - rd.1
                let A = simd_dot(d, d), B = 2 * simd_dot(f, d), C = simd_dot(f, f) - rd.2 * rd.2
                let disc = B * B - 4 * A * C
                if disc <= 0 {
                    next.append(s)
                    continue
                }
                let q = disc.squareRoot()
                let t0 = (-B - q) / (2 * A), t1 = (-B + q) / (2 * A)
                func hit(_ t: Float) -> V2 {
                    let p = s.a + d * t
                    var ang = atan2(p.y - rd.1.y, p.x - rd.1.x)
                    for x in ringAngles[ri] where abs(wrapPi(x - ang)) * rd.2 < 12 {
                        ang = x
                        return rd.1 + V2(cos(x), sin(x)) * rd.2
                    }
                    ringAngles[ri].append(ang)
                    return rd.1 + V2(cos(ang), sin(ang)) * rd.2
                }
                if t0 > 0 && t0 < 1 {
                    var c = s
                    c.b = hit(t0)
                    next.append(c)
                }
                if t1 > 0 && t1 < 1 {
                    var c = s
                    c.a = hit(t1)
                    next.append(c)
                }
                if (t0 <= 0 || t0 >= 1) && (t1 <= 0 || t1 >= 1) { next.append(s) }
            }
            var angs = ringAngles[ri].sorted()
            var full: [Float] = []
            for i in 0..<angs.count {
                let a = angs[i], b = i + 1 < angs.count ? angs[i + 1] : angs[0] + 2 * .pi
                full.append(a)
                let n = Int(((b - a) / 0.42).rounded(.up))
                if n > 1 { for k in 1..<n { full.append(a + (b - a) * Float(k) / Float(n)) } }
            }
            angs = full
            for i in 0..<angs.count {  // counter-clockwise on the map = decreasing angle (y down)
                let a = angs[i], b = angs[(i + 1) % angs.count]
                next.append(Seg(a: rd.1 + V2(cos(b), sin(b)) * rd.2, b: rd.1 + V2(cos(a), sin(a)) * rd.2, cls: 4, name: rd.0, oneway: true))
            }
            segs = next
        }
        // split at crossings and T-junctions
        var cuts: [[Float]] = segs.map { _ in [0, 1] }
        for i in 0..<segs.count {
            let a = segs[i].a, b = segs[i].b, d = b - a, L = len(d)
            for j in 0..<segs.count where j != i {
                let c = segs[j].a, e = segs[j].b
                for p in [c, e] {
                    let (q, t) = closestOnSeg(a, b, p)
                    if dist(p, q) < 5, t * L > 3, (1 - t) * L > 3 { cuts[i].append(t) }
                }
                let d2 = e - c, den = cross2(d, d2)
                if abs(den) < 1e-3 { continue }
                let t = cross2(c - a, d2) / den, u = cross2(c - a, d) / den
                if t > 0, t < 1, u > 0, u < 1 { cuts[i].append(t) }
            }
        }
        func node(_ p: V2) -> Int {
            for i in nodes.indices where dist(nodes[i].p, p) < 9 { return i }
            nodes.append(RoadNode(p: p))
            return nodes.count - 1
        }
        // rings first so that their geometry wins
        for pass in 0..<2 {
            for (i, s) in segs.enumerated() where (s.cls == 4) == (pass == 0) {
                let ts = cuts[i].sorted()
                var prev = node(s.a)
                for t in ts.dropFirst() {
                    let n = node(s.a + (s.b - s.a) * t)
                    if n != prev {
                        addEdge(prev, n, s.cls, s.name, s.oneway)
                        prev = n
                    }
                }
            }
        }
        for e in edges where e.cls == 4 {
            nodes[e.a].ring = true
            nodes[e.b].ring = true
        }
        prune()
        extractFaces()
        classify()
        subdivideAll()
        finish()
    }

    /// the streets of a large town; those closed to cars are marked as cut off, so that nobody drives there
    func take(_ g: TownGraph) {
        nodes = g.p.map { RoadNode(p: $0) }
        edges = g.edges.map {
            RoadEdge(
                a: Int($0.a), b: Int($0.b), cls: min(Int($0.cls), 3),
                name: g.names.indices.contains(Int($0.name)) ? g.names[Int($0.name)] : "", oneway: $0.flags & 1 != 0,
                bridge: $0.flags & 2 != 0, dead: !$0.cars, wide: $0.wide)
        }
        for (i, e) in edges.enumerated() where !e.dead {
            nodes[e.a].edges.append(i)
            nodes[e.b].edges.append(i)
            edgeOf[Roads.key(e.a, e.b)] = i
        }
        facesOfEdge = Array(repeating: [], count: edges.count)
        for i in nodes.indices {
            let es = nodes[i].edges
            nodes[i].lights = es.count >= 3 && es.filter { edges[$0].cls >= 2 }.count >= 2 && es.filter { edges[$0].cls >= 1 }.count >= 3
            nodes[i].phase = rng.r(0, 20)
        }
        buildGrid()
    }

    func prune() {
        var again = true
        while again {
            again = false
            for i in edges.indices where !edges[i].dead {
                let e = edges[i]
                let da = nodes[e.a].edges.filter { !edges[$0].dead }.count, db = nodes[e.b].edges.filter { !edges[$0].dead }.count
                if da == 1 || db == 1 {
                    edges[i].dead = true
                    edgeOf[Roads.key(e.a, e.b)] = nil
                    again = true
                }
            }
        }
        for i in nodes.indices { nodes[i].edges.removeAll { edges[$0].dead } }
    }

    func extractFaces() {
        // sort neighbours by angle, walk faces keeping the interior on the right (positive orientation in y-down)
        var order: [[Int]] = nodes.indices.map { i in
            nodes[i].edges.map { edges[$0].a == i ? edges[$0].b : edges[$0].a }
                .sorted {
                    atan2(nodes[$0].p.y - nodes[i].p.y, nodes[$0].p.x - nodes[i].p.x)
                        < atan2(nodes[$1].p.y - nodes[i].p.y, nodes[$1].p.x - nodes[i].p.x)
                }
        }
        var seen = Set<UInt64>()
        func dk(_ a: Int, _ b: Int) -> UInt64 { UInt64(a) << 32 | UInt64(b) }
        for a0 in nodes.indices {
            for b0 in order[a0] where !seen.contains(dk(a0, b0)) {
                var loop: [Int] = [], a = a0, b = b0
                while !seen.contains(dk(a, b)) {
                    seen.insert(dk(a, b))
                    loop.append(a)
                    let o = order[b], k = o.firstIndex(of: a)!
                    let c = o[(k + o.count - 1) % o.count]
                    a = b
                    b = c
                    if loop.count > 5000 { break }
                }
                let ar = polyArea(loop.map { nodes[$0].p })
                if ar > 60 { faces.append(Face(n: loop, kind: .block)) }
            }
        }
        order = []
    }

    func classify() {
        let r = Roads.river
        var marks: [V2] = []
        for i in 0..<(r.count - 1) {
            let a = V2(r[i].0, r[i].1), b = V2(r[i + 1].0, r[i + 1].1), d = norm(b - a), n = V2(d.y, -d.x)
            let steps = Int(dist(a, b) / 8) + 1
            for k in 0...steps {
                let t = Float(k) / Float(steps), p = mix2(a, b, t), h = mix(r[i].2, r[i + 1].2, t)
                if h > 60 {
                    marks.append(p + n * (h - 24))
                    marks.append(p - n * (h - 24))
                } else {
                    marks.append(p)
                }
            }
        }
        for f in faces.indices {
            let poly = pts(faces[f])
            if let m = Roads.monuments.first(where: { polyContains(poly, $0.0) }) {
                faces[f].kind = .monument(m.1)
                continue
            }
            if let m = Roads.parks.first(where: { polyContains(poly, $0.0) }) {
                faces[f].kind = .park(m.1)
                continue
            }
            if marks.contains(where: { polyContains(poly, $0) }) {
                faces[f].kind = .water
                continue
            }
        }
    }

    func pts(_ f: Face) -> [V2] { f.n.map { nodes[$0].p } }

    /// insert node m on edge (a,b), fixing every face that uses it
    func splitEdge(_ a: Int, _ b: Int, _ p: V2) -> Int {
        let ei = edgeOf[Roads.key(a, b)]!
        let old = edges[ei]
        nodes.append(RoadNode(p: p))
        let m = nodes.count - 1
        nodes[m].ring = old.cls == 4
        edgeOf[Roads.key(a, b)] = nil
        let end = old.b
        edges[ei].b = m
        edgeOf[Roads.key(old.a, m)] = ei
        nodes[end].edges.removeAll { $0 == ei }
        nodes[m].edges.append(ei)
        addEdge(m, end, old.cls, old.name, old.oneway)
        for f in faces.indices {
            let c = faces[f].n.count
            for i in 0..<c {
                let x = faces[f].n[i], y = faces[f].n[(i + 1) % c]
                if (x == a && y == b) || (x == b && y == a) {
                    faces[f].n.insert(m, at: i + 1)
                    break
                }
            }
        }
        return m
    }

    static let streetNames = [
        "des Lilas", "du Chat Gris", "des Trois Moineaux", "de la Lune", "des Tonneliers", "du Puits", "des Acacias", "de la Cerisaie",
        "du Vieux Four", "des Rossignols", "de l'Horloge", "du Pain Sec", "des Glycines", "de la Boussole", "des Orfèvres", "du Renard",
        "de la Fontaine",
        "des Tilleuls", "du Petit Pont", "des Marmousets", "de l'Encrier", "du Tambour", "des Artisans", "de la Plume", "du Dragon Bleu",
        "des Violettes",
        "du Moulin", "de l'Abreuvoir", "des Bons Vivants", "du Zinc", "de la Pie", "des Allumettes", "du Quinquina", "des Soupirs",
        "de la Bascule"
    ]
    func rueName() -> String { (rng.chance(0.85) ? "Rue " : "Passage ") + rng.pick(Roads.streetNames) }

    func subdivideAll() {
        var stack = faces.indices.filter { faces[$0].kind == .block }
        var guardCount = 0
        while let f = stack.popLast() {
            guardCount += 1
            if guardCount > 6000 { break }
            if let nf = splitFace(f) {
                stack.append(f)
                stack.append(nf)
            }
        }
    }

    func splitFace(_ f: Int) -> Int? {
        let ns = faces[f].n, p = pts(faces[f]), n = p.count
        let area = polyArea(p)
        if n < 3 || area < 900 { return nil }
        // reflex corner -> street along the bisector
        for i in 0..<n {
            let d0 = norm(p[i] - p[(i + n - 1) % n]), d1 = norm(p[(i + 1) % n] - p[i])
            if cross2(d0, d1) < -0.13 {
                let bis = norm(perp(d0) + perp(d1))
                for wob in [Float(0), 0.25, -0.25, 0.5, -0.5] {
                    let dir = V2(bis.x * cos(wob) - bis.y * sin(wob), bis.x * sin(wob) + bis.y * cos(wob))
                    if let r = cut(f, fromNode: i, dir: dir, cls: area > 25000 ? 1 : 0, minArea: 500) { return r }
                }
            }
        }
        let c = polyCentroid(p)
        let r = len(c - V2(-80, -100))
        let maxA: Float = r < 500 ? 6200 : (r < 900 ? 7600 : 9500)
        if area < maxA { return nil }
        // merged sides, longest first
        var sides: [(Int, Int, Float)] = []  // start index, count, length
        var start = 0
        for i in 0..<n {
            let d0 = norm(p[i] - p[(i + n - 1) % n]), d1 = norm(p[(i + 1) % n] - p[i])
            if abs(cross2(d0, d1)) > 0.14 {
                start = i
                break
            }
        }
        var i = 0
        while i < n {
            let s = (start + i) % n
            var cnt = 1
            while i + cnt < n {
                let a = (start + i + cnt - 1) % n, b = (start + i + cnt) % n
                let d0 = norm(p[(a + 1) % n] - p[a]), d1 = norm(p[(b + 1) % n] - p[b])
                if abs(cross2(d0, d1)) > 0.14 { break }
                cnt += 1
            }
            sides.append((s, cnt, dist(p[s], p[(s + cnt) % n])))
            i += cnt
        }
        sides.sort { $0.2 > $1.2 }
        for s in sides.prefix(3) {
            for _ in 0..<4 {
                let t = rng.r(0.4, 0.6)
                let a = p[s.0], b = p[(s.0 + s.1) % n]
                let target = mix2(a, b, t)
                // which sub edge holds it?
                for k in 0..<s.1 {
                    let i0 = (s.0 + k) % n, i1 = (i0 + 1) % n
                    let (q, tt) = closestOnSeg(p[i0], p[i1], target)
                    let L = dist(p[i0], p[i1])
                    if dist(q, target) < 12, tt * L > 14, (1 - tt) * L > 14 {
                        var dir = perp(norm(p[i1] - p[i0]))
                        let w = rng.r(-0.12, 0.12)
                        dir = V2(dir.x * cos(w) - dir.y * sin(w), dir.x * sin(w) + dir.y * cos(w))
                        if let r = cutFromEdge(f, ns[i0], ns[i1], q, dir, cls: area > 30000 ? 1 : 0) { return r }
                    } else if dist(q, target) < 12, tt * L <= 14 || (1 - tt) * L <= 14 {
                        let ni = tt * L <= 14 ? i0 : i1
                        let d0 = norm(p[ni] - p[(ni + n - 1) % n]), d1 = norm(p[(ni + 1) % n] - p[ni])
                        if abs(cross2(d0, d1)) < 0.2,
                            let r = cut(f, fromNode: ni, dir: norm(perp(d0) + perp(d1)), cls: area > 30000 ? 1 : 0, minArea: 1500)
                        {
                            return r
                        }
                    }
                }
            }
        }
        return nil
    }

    func ray(_ p: [V2], _ o: V2, _ dir: V2, skip: Set<Int>) -> (Int, V2, Float)? {
        var best: (Int, V2, Float)? = nil
        for i in 0..<p.count where !skip.contains(i) {
            let a = p[i], b = p[(i + 1) % p.count], d2 = b - a
            let den = cross2(dir, d2)
            if abs(den) < 1e-5 { continue }
            let t = cross2(a - o, d2) / den, u = cross2(a - o, dir) / den
            if t > 1, u >= 0, u <= 1, best == nil || t < best!.2 { best = (i, a + d2 * u, t) }
        }
        return best
    }

    func cutFromEdge(_ f: Int, _ a: Int, _ b: Int, _ q: V2, _ dir: V2, cls: Int) -> Int? {
        let ns = faces[f].n, p = pts(faces[f])
        guard let ia = ns.indices.first(where: { ns[$0] == a && ns[($0 + 1) % ns.count] == b }) else { return nil }
        guard let h = ray(p, q, dir, skip: [ia]), h.2 > 40 else { return nil }
        if !areasOK(p, ia, q, h.0, h.1, 1500) { return nil }
        let m = splitEdge(a, b, q)
        return connect(f, m, h.1, cls)
    }
    func areasOK(_ p: [V2], _ i: Int, _ q: V2, _ j: Int, _ r: V2, _ minA: Float) -> Bool {
        let n = p.count
        var one: [V2] = [q], k = (i + 1) % n
        var c = 0
        while c < n {
            one.append(p[k])
            if k == j { break }
            k = (k + 1) % n
            c += 1
        }
        one.append(r)
        let a1 = polyArea(one), t = polyArea(p)
        return a1 > minA && t - a1 > minA
    }
    func cut(_ f: Int, fromNode i: Int, dir: V2, cls: Int, minArea: Float) -> Int? {
        let ns = faces[f].n, p = pts(faces[f]), n = p.count
        guard let h = ray(p, p[i], dir, skip: [i, (i + n - 1) % n]), h.2 > 22 else { return nil }
        if !areasOK(p, i, p[i], h.0, h.1, minArea) { return nil }
        return connect(f, ns[i], h.1, cls)
    }
    /// add a street from node m to the point `hit` on the boundary of face f. Returns the new face.
    func connect(_ f: Int, _ m: Int, _ hit: V2, _ cls: Int) -> Int? {
        let ns = faces[f].n
        var target = -1
        var bestD: Float = 13
        for x in ns where x != m {
            let d = dist(nodes[x].p, hit)
            if d < bestD {
                bestD = d
                target = x
            }
        }
        let im0 = ns.firstIndex(of: m)!
        if target >= 0 {
            let it = ns.firstIndex(of: target)!
            if abs(it - im0) == 1 || abs(it - im0) == ns.count - 1 { return nil }
        } else {
            for i in 0..<ns.count {
                let a = nodes[ns[i]].p, b = nodes[ns[(i + 1) % ns.count]].p
                let (q, _) = closestOnSeg(a, b, hit)
                if dist(q, hit) < 0.6 {
                    target = splitEdge(ns[i], ns[(i + 1) % ns.count], q)
                    break
                }
            }
        }
        if target < 0 || edgeOf[Roads.key(m, target)] != nil { return nil }
        let l = faces[f].n
        let i0 = l.firstIndex(of: m)!, i1 = l.firstIndex(of: target)!
        var A: [Int] = [], B: [Int] = []
        var k = i0
        while true {
            A.append(l[k])
            if k == i1 { break }
            k = (k + 1) % l.count
        }
        k = i1
        while true {
            B.append(l[k])
            if k == i0 { break }
            k = (k + 1) % l.count
        }
        if A.count < 3 || B.count < 3 { return nil }
        if polyArea(A.map { nodes[$0].p }) < 200 || polyArea(B.map { nodes[$0].p }) < 200 { return nil }
        addEdge(m, target, cls, rueName(), false)
        faces[f].n = A
        faces.append(Face(n: B, kind: .block))
        return faces.count - 1
    }

    var facesOfEdge: [[Int]] = []
    func finish() {
        facesOfEdge = Array(repeating: [], count: edges.count)
        for (fi, f) in faces.enumerated() {
            for i in 0..<f.n.count {
                if let e = edgeOf[Roads.key(f.n[i], f.n[(i + 1) % f.n.count])] { facesOfEdge[e].append(fi) }
            }
        }
        for e in edges.indices {
            let fs = facesOfEdge[e]
            if fs.count == 2 && fs.allSatisfy({ faces[$0].kind == .water }) { edges[e].bridge = true }
        }
        for i in nodes.indices {
            let es = nodes[i].edges
            nodes[i].lights =
                !nodes[i].ring && es.count >= 3 && es.filter { edges[$0].cls >= 2 }.count >= 2
                && es.filter { edges[$0].cls >= 1 }.count >= 3
            nodes[i].phase = rng.r(0, 20)
        }
        buildGrid()
    }

    // MARK: queries
    var grid: [Int: [Int]] = [:]
    func gk(_ x: Int, _ y: Int) -> Int { (x + 500) * 2000 + (y + 500) }
    func buildGrid() {
        for (i, e) in edges.enumerated() where !e.dead {  // a street that was cut off is not there: no car may be put on it
            let a = nodes[e.a].p, b = nodes[e.b].p
            let lo = simd_min(a, b) - 20, hi = simd_max(a, b) + 20
            for x in Int(floor(lo.x / 60))...Int(floor(hi.x / 60)) {
                for y in Int(floor(lo.y / 60))...Int(floor(hi.y / 60)) { grid[gk(x, y), default: []].append(i) }
            }
        }
    }
    func nearestEdge(_ p: V2) -> (Int, V2, Float)? {
        var best: (Int, V2, Float)? = nil
        let cx = Int(floor(p.x / 60)), cy = Int(floor(p.y / 60))
        for r in 0..<4 {
            for x in (cx - r)...(cx + r) {
                for y in (cy - r)...(cy + r) where max(abs(x - cx), abs(y - cy)) == r {
                    for i in grid[gk(x, y)] ?? [] {
                        let (q, _) = closestOnSeg(nodes[edges[i].a].p, nodes[edges[i].b].p, p)
                        let d = dist(p, q)
                        if best == nil || d < best!.2 { best = (i, q, d) }
                    }
                }
            }
            if best != nil && r > 0 { return best }
        }
        return best
    }
    func onRoad(_ p: V2) -> Bool {
        for i in grid[gk(Int(floor(p.x / 60)), Int(floor(p.y / 60)))] ?? [] {
            let e = edges[i]
            let q = closestOnSeg(nodes[e.a].p, nodes[e.b].p, p).0
            if dist(p, q) < e.w * 0.5 { return true }
        }
        return false
    }
    func other(_ e: Int, _ n: Int) -> Int { edges[e].a == n ? edges[e].b : edges[e].a }
    func edgeLen(_ e: Int) -> Float { dist(nodes[edges[e].a].p, nodes[edges[e].b].p) }

    /// A* over nodes. Returns node list from the edge nearest `from` to the edge nearest `to`.
    func route(_ from: V2, _ to: V2) -> [V2] {
        if let t = City.town { return t.way(from, to) }
        guard let s = nearestEdge(from), let t = nearestEdge(to) else { return [from, to] }
        if s.0 == t.0 { return [from, s.1, t.1, to] }
        let goalA = edges[t.0].a, goalB = edges[t.0].b
        var g: [Int: Float] = [:], came: [Int: Int] = [:]
        var open: [(Float, Int)] = []
        func push(_ x: (Float, Int)) {
            open.append(x)
            var i = open.count - 1
            while i > 0 {
                let p = (i - 1) / 2
                if open[p].0 > open[i].0 {
                    open.swapAt(p, i)
                    i = p
                } else {
                    break
                }
            }
        }
        func pop() -> (Float, Int) {
            let r = open[0]
            let l = open.removeLast()
            if !open.isEmpty {
                open[0] = l
                var i = 0
                while true {
                    var m = i
                    let a = 2 * i + 1, b = a + 1
                    if a < open.count && open[a].0 < open[m].0 { m = a }
                    if b < open.count && open[b].0 < open[m].0 { m = b }
                    if m == i { break }
                    open.swapAt(m, i)
                    i = m
                }
            }
            return r
        }
        for n in [edges[s.0].a, edges[s.0].b] {
            if edges[s.0].oneway && n == edges[s.0].a { continue }
            let d = dist(nodes[n].p, from)
            g[n] = d
            push((d + dist(nodes[n].p, to), n))
        }
        var end = -1
        while !open.isEmpty {
            let (_, n) = pop()
            if n == goalA || n == goalB {
                end = n
                break
            }
            let gn = g[n]!
            for e in nodes[n].edges {
                if edges[e].oneway && edges[e].a != n { continue }
                let m = other(e, n)
                let speed: Float = [1.35, 1.12, 1.0, 0.95, 1.05][edges[e].cls]
                let c = gn + edgeLen(e) * speed + 4
                if c < g[m] ?? .infinity {
                    g[m] = c
                    came[m] = n
                    push((c + dist(nodes[m].p, to) * 0.95, m))
                }
            }
        }
        if end < 0 { return [from, to] }
        var path = [to, t.1], n = end
        while true {
            path.append(nodes[n].p)
            if let c = came[n] { n = c } else { break }
        }
        path.append(s.1)
        path.append(from)
        return path.reversed()
    }
}

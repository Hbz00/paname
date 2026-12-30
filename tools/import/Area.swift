import Foundation

typealias Bounds = (Double, Double, Double, Double)

enum Area: String {
    case first, sixth

    var data: String { self == .first ? "data1" : "data" }
    var box: Bounds {
        self == .first ? (48.8488, 2.3288, 48.8590, 2.3448) : (48.8386, 2.3155, 48.8590, 2.3448)
    }
    var proof: Bounds {
        // Keep Saint-Germain as a control when the surrounding streets change.
        (48.8510, 2.3325, 48.8548, 2.3395)
    }
    var date: String { self == .first ? "23 December 2026" : "26 December 2026" }

    static func ring(_ b: Bounds) -> [MM] {
        [Lambert.mm(b.1, b.2), Lambert.mm(b.3, b.2), Lambert.mm(b.3, b.0), Lambert.mm(b.1, b.0)]
    }

    static let original = ring(first.box)
    static func core(_ p: MM) -> Bool {
        within([original], p) && away(D(p), original) >= 40_000
    }

    // The old survey and the offset outline overlap. Union them before cutting streets so there is no seam.
    func boundary(_ outline: String, _ lo: MM, _ hi: MM) -> [MM] {
        if self == .first { return Area.original }
        guard let district = Source.read(outline)?.0.first else { fatalError("Cannot read \(outline)") }
        let f = Flat(lo, hi)
        f.add(Flat.shrink(district.rings, -60_000), area: 0)
        f.add([Area.original], area: 1)
        f.add([Area.ring(box)], area: 2)
        f.build()
        let borders = f.rings { (f.has($0, 0) || f.has($0, 1)) && f.has($0, 2) }
        precondition(borders.count == 1, "Expected one connected district")
        return borders[0]
    }
}

extension Town {
    func inside(_ p: MM) -> Bool {
        if area == .sixth { return within([box], p) }
        return (0..<4).allSatisfy { turn(box[$0], box[($0 + 1) % 4], p) >= 0 }
    }
}

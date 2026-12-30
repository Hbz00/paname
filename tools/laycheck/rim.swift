enum TownRim { static let id = 900_000_000; static func deck(_ i: Int) -> Bool { i >= id + 800_000 && i < id + 900_000 } }

// The plan tools run before facades supply the walks. TownLay only needs their floor query.
struct CoveredWalk {
    let floor: (V2) -> Float?
}

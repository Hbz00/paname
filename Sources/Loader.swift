import Foundation

/// Decides which pieces of the town are made, shown and let go. Only logic: no threads, no graphics, no clock of its own, so a whole drive can be tried in a blink.
/// Works in millimetre squares counted from the origin of the town and is therefore as exact 9 km out as in the middle.
struct Loader {
    /// one kind of piece. reach: made when closer than this; due: must be there when closer than this; keep: let go beyond this (all metres, from the nearest point of the square)
    struct Layer {
        // after: the layer that has to be there first; patient: only fills the skyline, so it waits for everything closer until it is due;
        // under: the layer that hides this one wherever it shows a piece of the same square
        var name: String, size: Double, reach: Double, due: Double, keep: Double, after: Int? = nil
        var ms = 20.0, bytes = 4e6, patient = false, under: Int? = nil
    }
    struct Key: Hashable { var layer: Int, x: Int, z: Int }
    enum State: Equatable { case making, made, shown }
    struct Piece { var state: State, bytes: Int = 0, since = 0.0, wanted = 0.0 }
    var layers: [Layer], limit: Int, workers: Int, exists: (Int, Int, Double) -> Bool  // is there any town in this square (x, z, size)?
    var beyond: ((Int, Int, Int) -> Bool)? = nil  // what stands outside the town as scenery (layer, x, z)
    @inline(__always) func there(_ i: Int, _ x: Int, _ z: Int) -> Bool { exists(x, z, layers[i].size) || beyond?(i, x, z) == true }
    private(set) var pieces: [Key: Piece] = [:], bytes = 0, making = 0, late = 0, worstLate = 0.0, made = 0, dropped = 0, squeeze = 1.0,
        lateNow: [Key] = []
    init(_ l: [Layer], limit: Int, workers: Int, exists: @escaping (Int, Int, Double) -> Bool) {
        layers = l
        self.limit = limit
        self.workers = workers
        self.exists = exists
    }

    /// from a point to the nearest point of a square
    @inline(__always) func away(_ k: Key, _ x: Double, _ z: Double) -> Double {
        let s = layers[k.layer].size, a = Double(k.x) * s, b = Double(k.z) * s, dx = max(a - x, 0, x - a - s), dz = max(b - z, 0, z - b - s)
        return (dx * dx + dz * dz).squareRoot()
    }
    /// how soon a square matters: distance now or in a few seconds when keeping on like this, as a share of its reach
    func pull(_ k: Key, _ x: Double, _ z: Double, _ vx: Double, _ vz: Double) -> Double {
        let l = layers[k.layer]
        var d = away(k, x, z)
        for t in [1.0, 2, 4] { d = min(d, away(k, x + vx * t, z + vz * t) + t * 4) }
        return d / l.reach
    }

    /// the order of making and of letting go: small is urgent. near: how far away it is now
    @inline(__always) func urge(_ k: Key, _ near: Double, _ p: Double) -> Double {
        let l = layers[k.layer]
        // nobody sees yet what is hidden, so it comes after everything that is due close by
        if covered(k) { return max(p * 0.5, 0.5) }
        return near < l.due ? p * 0.5 : (l.patient ? p + 0.5 : p)
    }

    /// does a closer piece hide this one?
    @inline(__always) private func covered(_ k: Key) -> Bool {
        guard let u = layers[k.layer].under else { return false }
        return pieces[Key(layer: u, x: k.x, z: k.z)]?.state == .shown
    }
    /// It need not be there at all while what hides it cannot go. Memory may run short at any moment, but never takes a piece that is still due
    private func idle(_ k: Key, _ near: Double, _ share: Double) -> Bool {
        guard let u = layers[k.layer].under, near < layers[u].due * share else { return false }
        return covered(k)
    }

    /// once a picture: what to start making now (most urgent first) and what to let go. blind: nobody looks before everything is `ready`, so nothing is made
    /// only to stand in for what is due anyway
    mutating func step(_ x: Double, _ z: Double, _ vx: Double, _ vz: Double, now: Double, blind: Bool = false) -> (
        start: [Key], drop: [Key]
    ) {
        var want: [(Double, Key)] = []
        lateNow = []
        for (i, l) in layers.enumerated() {
            let r = max(l.reach * squeeze, l.due + 60), ahead = 4.0, x0 = min(x, x + vx * ahead) - r, x1 = max(x, x + vx * ahead) + r,
                z0 = min(z, z + vz * ahead) - r, z1 = max(z, z + vz * ahead) + r
            for j in Int((z0 / l.size).rounded(.down))...Int((z1 / l.size).rounded(.down)) {
                for h in Int((x0 / l.size).rounded(.down))...Int((x1 / l.size).rounded(.down)) {
                    let k = Key(layer: i, x: h, z: j)
                    if !there(i, h, j) { continue }
                    let near = away(k, x, z), p = pull(k, x, z, vx, vz)
                    let there = pieces[k]?.state
                    if there != .shown && near < l.due && !covered(k) { lateNow.append(k) }
                    if there == nil && (p < squeeze || p * l.reach < l.due + 60) {
                        if idle(k, near, 0.8) || blind && l.under.map({ near < layers[$0].due && self.there($0, h, j) }) == true {
                            continue
                        }
                        if let a = l.after {
                            let f = layers[a].size / l.size
                            if pieces[Key(layer: a, x: Int((Double(h) / f).rounded(.down)), z: Int((Double(j) / f).rounded(.down)))]?.state
                                != .shown
                            {
                                continue
                            }
                        }
                        want.append((urge(k, near, p), k))
                    }
                }
            }
        }
        // let go: beyond their distance, and the farthest first when memory runs short
        var drop: [Key] = []
        for (k, p) in pieces where p.state == .shown || p.state == .made {
            let near = away(k, x, z)
            if near > layers[k.layer].keep * max(squeeze, 0.5) ? pull(k, x, z, vx, vz) > 1 : idle(k, near, 0.6) { drop.append(k) }
        }
        drop.sort { ($0.layer, $0.x, $0.z) < ($1.layer, $1.x, $1.z) }
        for k in drop { forget(k) }
        if bytes > limit {
            squeeze = max(0.4, squeeze * 0.98)
            let far = pieces.filter { $0.value.state == .shown && away($0.key, x, z) > layers[$0.key.layer].due }.map {
                (away($0.key, x, z) / layers[$0.key.layer].reach, $0.key)
            }.sorted { ($0.0, $0.1.x, $0.1.z) > ($1.0, $1.1.x, $1.1.z) }
            for (_, k) in far {
                if bytes <= limit * 95 / 100 { break }
                forget(k)
                drop.append(k)
            }
        } else if bytes < limit * 85 / 100 && squeeze < 1 {
            squeeze = min(1, squeeze * 1.002)
        }
        want.sort { ($0.0, $0.1.layer, $0.1.x, $0.1.z) < ($1.0, $1.1.layer, $1.1.x, $1.1.z) }
        var start: [Key] = []
        var room = bytes + pieces.values.reduce(0) { $0 + ($1.state == .making ? 1 : 0) } * 2_000_000
        var spare: [(Double, Key)]? = nil, full = false
        // the skyline never keeps every maker busy: something close by may be wanted at any moment
        var distant = pieces.reduce(0) { $0 + ($1.value.state == .making && layers[$1.key.layer].patient ? 1 : 0) }
        for (p, k) in want {
            if making >= workers { break }
            if layers[k.layer].patient && distant >= max(workers - 1, 1) { continue }
            // It is small and lets a much larger one go, so there is always room for it
            let relief = covered(k)
            if full && !relief { continue }
            // no room left: whatever matters least gives way, as long as it matters less than this one
            while !relief && room + Int(layers[k.layer].bytes) > limit {
                if spare == nil {
                    spare = pieces.filter { $0.value.state == .shown }.map {
                        (urge($0.key, away($0.key, x, z), pull($0.key, x, z, vx, vz)), $0.key)
                    }.sorted { ($0.0, $0.1.x, $0.1.z) < ($1.0, $1.1.x, $1.1.z) }
                }
                guard let (q, f) = spare!.last, q > p + 0.05 else { break }
                spare!.removeLast()
                let b = pieces[f]!.bytes
                forget(f)
                drop.append(f)
                room -= b
            }
            if !relief && room + Int(layers[k.layer].bytes) > limit {
                full = true
                continue
            }
            pieces[k] = Piece(state: .making, since: now, wanted: now)
            making += 1
            if layers[k.layer].patient { distant += 1 }
            room += Int(layers[k.layer].bytes)
            start.append(k)
        }
        return (start, drop)
    }
    private mutating func forget(_ k: Key) {
        if let p = pieces.removeValue(forKey: k) {
            bytes -= p.bytes
            dropped += 1
        }
    }
    /// a piece is ready to be shown; false when nobody wants it any more
    mutating func finished(_ k: Key, ms: Double, bytes b: Int) -> Bool {
        making -= 1
        guard var p = pieces[k], p.state == .making else { return false }
        p.state = .made
        p.bytes = b
        bytes += b
        pieces[k] = p
        made += 1
        layers[k.layer].ms += (ms - layers[k.layer].ms) * 0.05
        layers[k.layer].bytes += (Double(b) - layers[k.layer].bytes) * 0.05
        return true
    }
    /// a piece went with the one it stands on
    mutating func lost(_ k: Key) { forget(k) }
    mutating func shown(_ k: Key) { pieces[k]?.state = .shown }
    /// everything that has to be there at this place is there. share: only up to this part of the distance, for the opening picture
    func ready(_ x: Double, _ z: Double, share: Double = 1) -> Bool {
        !layers.indices.contains { i in
            let l = layers[i], due = l.due * share, n = Int(due / l.size) + 1, cx = Int((x / l.size).rounded(.down)),
                cz = Int((z / l.size).rounded(.down))
            return ((cz - n)...(cz + n)).contains { j in
                ((cx - n)...(cx + n)).contains { h in
                    let k = Key(layer: i, x: h, z: j)
                    return there(i, h, j) && away(k, x, z) < due && pieces[k]?.state != .shown && !covered(k)
                }
            }
        }
    }
    /// limit: at 850 MB `town trip` shows 86 % of the full distance most of the time, at 1000 MB and with everything kept for the whole skyline it was 83 %
    static func standard(limit: Int = 850_000_000, workers: Int = 3, exists: @escaping (Int, Int, Double) -> Bool) -> Loader {
        Loader(
            [
                Layer(name: "square", size: 256, reach: 1250, due: 600, keep: 1540, ms: 25, bytes: 3e6),
                // Modelled fronts are drawn up to 190 m away. Looking ahead asks for them some 120 m sooner, so they stay that much longer
                Layer(name: "fronts", size: 128, reach: 300, due: 210, keep: 450, after: 0, ms: 60, bytes: 1.5e6),
                Layer(name: "far", size: 256, reach: 2600, due: 1300, keep: 2900, ms: 8, bytes: 2e5, patient: true, under: 0)
            ], limit: limit, workers: workers, exists: exists)
    }
}

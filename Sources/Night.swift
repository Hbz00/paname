import simd

/// The town after dark: street lamps and shop fronts as lights.
extension GLight {
    /// a street lamp throws its light wide, so that the ground between two lamps is lit too. `hidden`: 1 when a building stands between it and the camera
    static func lamp(_ p: V3, _ c: V3, hidden: Float) -> GLight { GLight(pos: V4(p, 32), col: V4(c, 2), ext: V4(0, hidden, 0, 0)) }
    /// the lamps of a shop as they fall on the people in it (the rooms themselves have their light baked in). `reach`: how far it is to the glass
    static func indoors(_ p: V3, _ c: V3, _ out: V2, _ reach: Float) -> GLight {
        GLight(pos: V4(p, 6), col: V4(c, 0), dir: V4(v3(out, 0), 0), ext: V4(0, 0, -1, reach))
    }
    /// a lit shop front, spilling light over the pavement before it
    static func shop(_ p: V3, _ c: V3, _ out: V2) -> GLight { GLight(pos: V4(p, 11), col: V4(c, 3), dir: V4(v3(out, 0), 0)) }
    /// colour of the light in a shop, the same rule as `shopTone` in the shaders
    static func tone(_ seed: Float) -> V3 {
        let s = seed * 7.31, k = s - s.rounded(.down)
        return k < 0.50 ? V3(1, 0.76, 0.48) : (k < 0.76 ? V3(1, 0.90, 0.74) : V3(0.84, 0.95, 1))
    }
}
struct ShopGlow { var p: V3, out: V2, seed: Float, wide: Float, door = true }

/// remembers which lamps the camera can see; a few are checked anew in every frame
final class LampSight {
    private var hid: [Int: Float] = [:], eye = V2(0, 0), turn = 0
    func begin(_ c: V2) {
        if dist(c, eye) > 6 { hid.removeAll(keepingCapacity: true) }
        eye = c
        turn += 1
    }
    func hidden(_ i: Int, _ l: V3, _ city: City) -> Float {
        if let h = hid[i], (i &+ turn) % 14 != 0 { return h }
        let now: Float = city.raycast(eye, V2(l.x, l.z), y0: City.town == nil ? 2 : City.ground(eye) + 2, y1: l.y) < 0.985 ? 1 : 0,
            h = hid[i].map { $0 + (now - $0) * 0.5 } ?? now
        hid[i] = h
        return h
    }
}
extension Game {
    /// lamps within 235 m and shop fronts within 60 m, for a night of strength `n`
    func streetLights(_ n: Float, _ c: V2) {
        sight.begin(c)
        let gx = Int(floor(c.x / 40)), gy = Int(floor(c.y / 40))
        for x in (gx - 6)...(gx + 6) {
            for y in (gy - 6)...(gy + 6) {
                let k = (x + 5000) * 20000 + y + 5000
                for i in city.lampGrid[k] ?? [] {
                    let l = city.lamps[i], d = dist(V2(l.x, l.z), c)
                    if d > 235 { continue }
                    // avenues have new white-warm lamps, small streets the old amber ones
                    let tall = l.y - City.ground(V2(l.x, l.z)) > 5.3, w = Float((i &* 7919) % 97) / 97
                    scene.lights.append(
                        .lamp(
                            l,
                            city.lampLook.count > i
                                ? city.lampLook[i] * (n * (0.90 + 0.20 * w) * smooth(235, 200, d))
                                : (tall ? V3(1, 0.72, 0.43) : V3(1, 0.60, 0.29))
                                    * (n * (tall ? 38 : 26) * (0.90 + 0.20 * w) * smooth(235, 200, d)),
                            hidden: d < 170 ? sight.hidden(i, l, city) : 1))
                }
                if abs(x - gx) < 3 && abs(y - gy) < 3 {
                    for s in city.shopGrid[k] ?? [] {
                        let d = dist(V2(s.p.x, s.p.z), c)
                        if d < 62 { scene.lights.append(.shop(s.p, GLight.tone(s.seed) * (n * 5.5 * s.wide * smooth(62, 48, d)), s.out)) }
                    }
                }
            }
        }
    }
}

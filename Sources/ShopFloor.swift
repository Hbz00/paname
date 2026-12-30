import Foundation
import simd

/// Keep the floor plan of the light bake, without keeping the volume.
/// Each column has a highest furnishing and a lowest overhead fitting.
struct ShopGrid {
    let origin: V2, across: Int, rows: Int, seconds: Double
    static let cell: Float = 0.03
    /// how much lamplight the walls and shelves get between hip and head, and what lies flat there
    var glow = V2(0.5, 0.8)
    var columns: [SIMD2<UInt8>]

    init(_ x: Vox, _ samples: [UInt8]) {
        let start = ProcessInfo.processInfo.systemUptime
        origin = V2(x.o.x, x.o.z - 0.03)
        across = Int(x.n.x)
        rows = Int(x.n.z)
        let count = across * rows
        var cells = [SIMD2<UInt8>](repeating: SIMD2(0, 255), count: count)
        samples.withUnsafeBufferPointer { b in
            cells.withUnsafeMutableBufferPointer { a in
                for y in 7..<Int(x.n.y) {
                    let start = y * count
                    for i in 0..<count where b[start + i] != 0 {
                        if y < 67 { a[i].x = UInt8(y + 1) } else if a[i].y == 255 { a[i].y = UInt8(y) }
                    }
                }
            }
        }
        columns = cells
        seconds = ProcessInfo.processInfo.systemUptime - start
    }

    /// Nearest surface to a disk. Test a whole column for feet and only eye height for the camera.
    func nearest(_ p: V2, _ radius: Float, eye: Float? = nil) -> V2? {
        let a = (p - origin) / Self.cell, r = radius / Self.cell
        let x0 = max(0, Int(a.x - r)), x1 = min(across - 1, Int(a.x + r))
        let z0 = max(0, Int(a.y - r)), z1 = min(rows - 1, Int(a.y + r))
        guard x0 <= x1, z0 <= z1 else { return nil }
        var best = r * r, result: V2?
        let height = (eye ?? 0) / Self.cell
        for z in z0...z1 {
            let dz = clampf(a.y, Float(z), Float(z + 1)) - a.y
            if dz * dz >= best { continue }
            let start = z * across
            for x in x0...x1 {
                let c = columns[start + x]
                if eye == nil {
                    if c.x == 0 { continue }
                } else if height > Float(c.x) + r && height < Float(c.y) - r {
                    continue
                }
                let dx = clampf(a.x, Float(x), Float(x + 1)) - a.x
                let d = dx * dx + dz * dz
                if d < best {
                    if eye != nil { return p }
                    best = d
                    result = p + V2(dx, dz) * Self.cell
                }
            }
        }
        return result
    }
}

/// All distances here use the front as origin, including the setback of the room mesh.
final class ShopFloor {
    let name: String, room: Parlour, door: Int, grid: ShopGrid, ceiling: Float
    let x: Float, half: Float, sill: Float, lintel: Float, plane: Float, sliding: Bool
    var opening: Float = 0
    var host = -1, frontModel = -1, roomModel = -1

    func containsLens(_ eye: V3) -> Bool {
        if eye.y < room.y - 0.12 || eye.y > room.y + ceiling - 0.12 { return false }
        let p = local(V2(eye.x, eye.z))
        guard abs(p.x) <= room.half, p.y <= 0, p.y >= -room.d - 0.03 else { return false }
        return name != "disquaire" || p.x <= 0.72 || p.y >= -1.63
    }
    var bell: Bool { !sliding && room.trade != 3 && name != "primeur" }
    func sound(_ street: Room, _ depth: Float) -> (room: Room, lowPass: Float) {
        let blend = smooth(0, 0.65, depth)
        let walls = SIMD4<Float>(room.half, room.half, room.d / 2, room.d / 2)
        let reverb = Room(rt: mix(street.rt, 0.42, blend), level: mix(street.level, 0.22, blend), damp: 0.68, wall: walls)
        return (reverb, blend * mix(0.76, 0.16, opening))
    }
    var hinges: [(at: V2, span: Float)] = []

    init(_ name: String, _ room: Parlour, _ door: Int, _ grid: ShopGrid, _ f: Front, _ leaves: Door) {
        self.name = name
        self.room = room
        self.door = door
        self.grid = grid
        x = f.door!
        ceiling = f.kind == .arch ? 3.48 : 3.15
        half = f.kind == .arch ? 0.85 : f.doorW / 2 - (f.kind == .steel ? 0.02 : 0.03)
        sill = f.kind == .arch ? 0.02 : (f.kind == .steel ? 0.06 : 0.10)
        lintel = f.top - (f.kind == .arch ? 0.08 : (f.kind == .steel ? 0.42 : f.over + 0.035))
        plane = f.kind == .arch ? -0.16 : -0.02
        sliding = f.kind == .steel || name == "tabac" || name == "cordonnier" || name == "boulangerie"
        for leaf in leaves.leaves {
            let at = local(V2(leaf.at.x, leaf.at.z))
            let w = f.kind == .arch ? Float(0.86) : f.doorW - (f.kind == .steel ? 0.04 : 0.06)
            hinges.append((at, leaf.flip ? -w : w))
        }
    }

    func local(_ p: V2) -> V2 {
        let q = p - room.p
        return V2(simd_dot(q, room.t), simd_dot(q, room.out))
    }
    func world(_ p: V2) -> V2 { room.p + room.t * p.x + room.out * p.y }
    func trades(_ hour: Float) -> Bool {
        let t = room.times
        return hour >= t.from && hour < t.to || hour + 24 >= t.from && hour + 24 < t.to
    }
    func floor(_ p: V2) -> Float? {
        let a = local(p)
        if abs(a.x - x) < half && a.y <= sill && a.y >= (plane < -0.1 ? -0.50 : -0.35) { return room.y + 0.006 }
        return a.y < 0 && a.y > -room.d - 0.03 && abs(a.x) < room.half ? room.y : nil
    }

    func slide(_ k: Float) -> V2 {
        V2((x > 0 ? -1 : 1) * (half * 2 + 0.05) * k, 0.12 * smooth(0, 0.2, k))
    }
    func leafDistance(_ p: V2, _ k: Float) -> Float {
        var best: Float = 100
        for leaf in hinges {
            let angle = sliding ? 0 : k * .pi / 2 * (leaf.span < 0 ? -1 : 1)
            let along = V2(cos(angle), -sin(angle)), normal = perp(along)
            let start = leaf.at + (sliding ? slide(k) : .zero) - normal * 0.0225
            let edge = start + along * leaf.span
            best = min(best, dist(p, closestOnSeg(start, edge, p).0) - 0.0225)
            let handle = edge - along * (leaf.span < 0 ? -0.05 : 0.05)
            best = min(best, dist(p, handle) - 0.085)
        }
        return best
    }
    func jamb(_ p: V2) -> V2 {
        let edge = x + (p.x < x ? -half : half)
        let u = abs(p.x - x) < half ? edge : p.x
        return V2(u, clampf(p.y, plane - 0.055, 0.04))
    }
    static let radius: Float = 0.30

    func clear(_ p: V2, _ r: Float, _ k: Float) -> Bool {
        if p.y < 0 && (abs(p.x) + r > room.half || p.y < -room.d - 0.03 + r) { return false }
        if name == "primeur" && p.y > -0.30 && p.y < 0.82 + r {
            let z = max(0, p.y - 0.82)
            if hypot(max(0, min(p.x - 0.52, 1.56 - p.x)), z) < r { return false }
        }
        if dist(p, jamb(p)) < r || leafDistance(p, k) < r { return false }
        return grid.nearest(p, r) == nil
    }

    /// Short steps also stop a sprint crossing a thin leaf. Slide along a wall when the diagonal is blocked.
    func move(_ from: V2, _ to: V2) -> V2 {
        let n = max(1, Int(ceil(dist(from, to) / 0.065)))
        let step = (to - from) / Float(n)
        var p = from
        for _ in 0..<n {
            if clear(p + step, Self.radius, opening) {
                p += step
            } else if clear(p + V2(step.x, 0), Self.radius, opening) {
                p.x += step.x
            } else if clear(p + V2(0, step.y), Self.radius, opening) {
                p.y += step.y
            }
        }
        return p
    }
}

extension ShopFloor {
    // Visitors can use the usual route only if there is room to wait off to one side.
    func browsing(_ deep: Float, _ guests: [Guest]) -> V2? {
        let start = V2(x, -deep - 0.02)
        for offset in [Float(0.74), -0.74, 0.96, -0.96] {
            let end = start + V2(offset, 0)
            if guests.contains(where: { dist(end, V2($0.x, $0.z)) < 0.54 }) { continue }
            if (0...10).allSatisfy({ clear(mix2(start, end, Float($0) / 10), 0.22, 1) })
                && (0...10).allSatisfy({ leafDistance(end, Float($0) / 10) >= 0.27 })
            {
                return world(end)
            }
        }
        return nil
    }

    func takesStep(_ p: V2) -> Bool {
        let a = local(p)
        if a.y < 0 { return a.y > -room.d - 0.04 && abs(a.x) < room.half }
        return a.y < (name == "primeur" ? 1.32 : 0.72) && abs(a.x - x) < half + 0.12
    }

    /// Keep the head, shoulder and lens on the same side of each obstruction.
    func sight(_ a: V3, _ b: V3, _ radius: Float = 0.085) -> Float {
        func point(_ v: V3) -> V3 { v3(local(V2(v.x, v.z)), v.y - room.y + 0.12) }
        let start = point(a), end = point(b), n = max(1, Int(ceil(simd_distance(start, end) / 0.035)))
        for i in 1...n {
            let q = mix3(start, end, Float(i) / Float(n)), p = V2(q.x, q.z)
            let outside = q.z > 0.04 + radius
            if outside && (!sliding || q.z > 0.25 + radius) { continue }
            let frame = dist(p, jamb(p)) < radius || q.y > lintel - radius && abs(q.z - plane) < radius + 0.07
            let wall = q.z < 0 && (abs(q.x) > room.half - radius || q.z < -room.d + radius - 0.03 || q.y > ceiling - radius)
            if wall || frame || leafDistance(p, opening) < radius || q.y < 0.12 + radius || grid.nearest(p, radius, eye: q.y) != nil {
                return Float(i - 1) / Float(n)
            }
        }
        return 1
    }
}

extension Game {
    var insideShop: ShopFloor? {
        guard player.vehicle == nil, let s = shop, s.local(player.pos).y < 0 else { return nil }
        return s
    }
    func findShop() -> ShopFloor? {
        let p = player.pos
        if player.vehicle != nil || city.interiors.isEmpty { return nil }
        for s in city.interiors where simd_distance_squared(p, s.room.p) < 50 {
            let a = s.local(p)
            if a.y >= 0 {
                if a.y < 1.9 && abs(a.x - s.x) < s.half + 0.35 { return s }
            } else if abs(a.x) < s.room.half && a.y > -s.room.d - 0.03 {
                if s.name == "disquaire" && a.x > 0.72 && a.y < -1.63 { continue }
                return s
            }
        }
        return nil
    }
    func shopStep(_ from: V2, _ to: V2) -> (V2, V2)? {
        guard let s = shop, s.takesStep(from) else { return city.resolve(to, 0.34, y: player.y) }
        let a = s.local(from), b = s.local(to)
        // Let the free end pass before walking out towards an opening leaf.
        if !s.sliding && s.opening < 0.99 && b.y > a.y && a.y < s.plane - 1.28 && b.y >= s.plane - 1.28
            && abs(a.x - s.x) < s.half + 0.1
        {
            return (from, -s.room.out)
        }
        var p = s.move(a, b)
        // A car on the pavement can still block the way out.
        if p.y > -0.30 {
            let q = s.world(p)
            if beside(q, player.y, 0.30).contains(where: { $0.out(q, 0.30) != nil }) { p = a }
        }
        if simd_distance_squared(p, b) < 1e-10 { return nil }
        let q = s.world(p)
        return (q, norm(q - to))
    }

    func shopReach(_ s: ShopFloor, _ d: V2) -> (n: V2, room: Float)? {
        let a = s.local(player.pos)
        life.doors.approach(s, d)
        player.held = false
        player.leant = 0
        guard !s.sliding, s.trades(sky.hour), a.y > s.plane, a.y - s.plane < 0.82,
            abs(a.x - s.x) < s.half, simd_dot(d, s.room.out) < -0.4, s.opening < 0.55
        else { return nil }
        player.leant = 0.12
        return (s.room.out, max(0, a.y - s.plane - 0.34))
    }
}

import Foundation
import simd

/// First opaque hits between the lapels. OPENING=1 prints the maps during people fitting.
enum Opening {
    struct Piece {
        let garment: Wear.Kind?
        let source: String
        let line: Int
    }

    // Keep the emit sites out of the vertex format and the closet.
    final class Trace {
        var garment: Wear.Kind?
        var edges: [[V3]] = []
        var starts: [(Int, Piece)] = []

        func mark(_ first: Int, _ name: String, _ line: Int = 0) {
            let source = String(name.prefix { $0 != "(" })
            starts.append((first, Piece(garment: garment, source: source, line: line)))
        }
    }

    static func open(_ w: Persona) -> Bool {
        if let outer = w.outfit.first(where: { $0.over }) {
            return (outer.kind == .jacket || outer.kind == .coat) && outer.open > 0
        }
        // Two jackets are part of the body scan.
        return w.body == "m05" || w.body == "f05"
    }

    private enum Layer {
        case outside, skin, shirt, scarf, strap, other, miss
    }

    private static func layer(_ scanned: Bool, _ piece: Piece, _ code: UInt32) -> Layer {
        if piece.garment == .police || piece.garment == .apron { return .outside }
        if code == Cast.Kind.face.rawValue << 4 { return .skin }
        if scanned && (code == 0 || code == 6) { return .outside }
        if code == 0 || code == 4 || piece.source == "Lining.sew shirt" && code == Cast.Kind.made.rawValue << 4 { return .shirt }
        if piece.garment == .scarf { return .scarf }
        if piece.source == "strap" { return .strap }
        if piece.garment == .coat || piece.garment == .jacket {
            if ["show", "turned", "lapel", "collar", "seam", "button"].contains(piece.source) { return .outside }
        }
        return .other
    }

    private static let width = 240, height = 360, top = 60

    // One ray per square millimetre on the plane through the chin. Reciprocal depth is linear after projection.
    private struct Rays {
        let eye: V3, neck: V3
        var id = [Int](repeating: -1, count: width * height)
        var shell = [Bool](repeating: false, count: width * height)
        var depth = [Float](repeating: 0, count: width * height)

        func project(_ p: V3) -> V3 {
            let z = 1 / (eye.z - p.z)
            return V3(Float(width / 2) + 900 * p.x * z, Float(top) - 1000 * (eye.y - neck.y) + 900 * (eye.y - p.y) * z, z)
        }

        mutating func cast(_ v: [PV], _ ix: [UInt32], _ material: [Layer]) {
            let p = v.map { project(V3($0.px, $0.py, $0.pz)) }
            for t in stride(from: 0, to: ix.count, by: 3) {
                let a = p[Int(ix[t])], b = p[Int(ix[t + 1])], c = p[Int(ix[t + 2])]
                let y0 = max(0, Int(ceil(min(a.y, b.y, c.y)))), y1 = min(height - 1, Int(max(a.y, b.y, c.y)))
                if y0 > y1 { continue }
                let x0 = max(0, Int(ceil(min(a.x, b.x, c.x)))), x1 = min(width - 1, Int(max(a.x, b.x, c.x)))
                let u = b - a, r = c - a, d = u.x * r.y - r.x * u.y
                if x0 > x1 || d >= 0 { continue }
                for y in y0...y1 {
                    for x in x0...x1 {
                        let dx = Float(x) - a.x, dy = Float(y) - a.y
                        let h = (dx * r.y - dy * r.x) / d, m = (dy * u.x - dx * u.y) / d
                        if h < -1e-5 || m < -1e-5 || h + m > 1.00001 { continue }
                        let z = a.z + h * u.z + m * r.z, i = y * width + x
                        if material[Int(ix[t])] == .outside { shell[i] = true }
                        if z > depth[i] {
                            depth[i] = z
                            id[i] = t
                        }
                    }
                }
            }
        }

        func edge(_ path: [V3]) -> [Float] {
            let screen = path.map(project)
            var end = [Float](repeating: Float(width / 2), count: height)
            for (a, b) in zip(screen, screen.dropFirst()) where b.y > a.y {
                let lo = max(0, Int(ceil(a.y))), hi = min(height, Int(ceil(b.y)))
                if hi <= lo { continue }
                for y in lo..<hi { end[y] = mix(a.x, b.x, (Float(y) - a.y) / (b.y - a.y)) }
            }
            return end
        }

        func opening(_ layers: [Layer], _ paths: [[V3]]) -> [Bool] {
            // Follow each lapel behind straps and fringes. A loose triangle cannot define the opening.
            var outside = [Bool](repeating: false, count: id.count)
            var stack = id.indices.filter { shell[$0] && ($0 % width == 0 || $0 % width == width - 1) }
            while let j = stack.popLast() {
                if outside[j] { continue }
                outside[j] = true
                for k in [j - 1, j + 1, j - width, j + width]
                where id.indices.contains(k) && !outside[k] && shell[k] && abs(k % width - j % width) <= 1 {
                    stack.append(k)
                }
            }
            for i in outside.indices where layers[i] != .outside { outside[i] = false }
            let ends = paths.map(edge)
            var inside = [Bool](repeating: false, count: id.count)
            for y in 0..<height {
                let centre = y * width + width / 2
                var left = centre, right = centre
                while left > y * width && !outside[left] { left -= 1 }
                while right < y * width + width - 1 && !outside[right] { right += 1 }
                if !outside[left] || !outside[right] || right - left < 2 { continue }
                if ends.count == 2 {
                    // The sewn front edges bound the opening even where a strap hides a lapel.
                    left = max(left, y * width + Int(floor(ends[0][y])))
                    right = min(right, y * width + Int(ceil(ends[1][y])))
                } else if y < top {
                    // The collar rises behind the throat. Stop at the silhouette above the shoulders.
                    while left < centre && (depth[left + 1] == 0 || eye.z - 1 / depth[left + 1] < neck.z) { left += 1 }
                    while right > centre && (depth[right - 1] == 0 || eye.z - 1 / depth[right - 1] < neck.z) { right -= 1 }
                }
                if right - left > 1 {
                    for i in (left + 1)..<right { inside[i] = true }
                }
            }
            return inside
        }
    }

    static func grid(_ w: Persona, _ k: Cast.Skel, _ s: Cast.Soup, _ level: Int) -> [String] {
        let neck = k.pos[k.at("Neck")], v = s.v, ix = s.o
        let jaw = v.filter { $0.aux >> 24 == 16 && abs($0.u - 0.5) < 0.075 && (0.45...0.53).contains($0.v) }
        guard let trace = s.trace, let chin = jaw.min(by: { $0.py - 0.5 * $0.pz < $1.py - 0.5 * $1.pz }) else {
            return ["missing trace or chin"]
        }
        if w.outfit.contains(where: { $0.over }) && trace.edges.count != 2 { return ["missing front edges"] }
        var rays = Rays(eye: V3(0, chin.py, chin.pz + 0.9), neck: neck)
        var material = [Layer](repeating: .other, count: v.count)
        var label = [String](repeating: "", count: v.count)
        for (i, entry) in trace.starts.enumerated() {
            let end = i + 1 < trace.starts.count ? trace.starts[i + 1].0 : v.count
            let piece = entry.1
            var names: [UInt32: (Layer, String)] = [:]
            for j in entry.0..<end {
                let code = v[j].aux >> 24
                if names[code] == nil {
                    let owner = piece.garment.map { String(describing: $0) } ?? (piece.source == "head" ? w.head : w.body)
                    let kind = Cast.Kind(rawValue: code >> 4)!
                    let line = piece.line == 0 ? "" : " emit L\(piece.line)"
                    names[code] = (layer(trace.edges.isEmpty, piece, code), "\(kind) \(code & 15) \(owner) \(piece.source)\(line)")
                }
                (material[j], label[j]) = names[code]!
            }
        }
        rays.cast(v, ix, material)
        let id = rays.id
        let layers = id.map { $0 < 0 ? Layer.miss : material[Int(ix[$0])] }
        let labels = id.map { $0 < 0 ? "air" : label[Int(ix[$0])] }
        let inside = rays.opening(layers, trace.edges)
        let count = inside.filter { $0 }.count
        let map = ProcessInfo.processInfo.environment["OPENING"]
        if map == "1" || map == "full" {
            let legend = Set(labels).sorted()
            let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
            func symbol(_ i: Int) -> Character { i < alphabet.count ? alphabet[i] : "?" }
            print(w.name, level, "chin", rays.eye - neck, "rays", count)
            var totals = [String: Int]()
            for i in id.indices where inside[i] { totals[labels[i], default: 0] += 1 }
            for (j, k) in legend.enumerated() { print(symbol(j), k, totals[k] ?? 0) }
            for y in stride(from: 0, to: height, by: map == "full" ? 1 : 5) {
                var row = ""
                for x in stride(from: 0, to: width, by: map == "full" ? 1 : 3) {
                    row.append(symbol(legend.firstIndex(of: labels[y * width + x])!))
                }
                print(String(format: "%4d", top - y), row)
            }
        }
        if count == 0 { return ["no opening"] }
        // Adjacent hits on the same surface belong together. A patch clipped by the lapel is not an island.
        // A fringe can split the visible part of one triangle into several windows.
        var hits = [[Int]](repeating: [], count: ix.count / 3)
        for i in id.indices where inside[i] && id[i] >= 0 { hits[id[i] / 3].append(i) }
        var errors: [String] = []
        var visited = [Bool](repeating: false, count: id.count)
        for i in id.indices where inside[i] && !visited[i] {
            let layer = layers[i]
            var stack = [i], size = 0, border = false
            visited[i] = true
            while let j = stack.popLast() {
                size += 1
                if id[j] >= 0 {
                    let t = id[j] / 3
                    for k in hits[t] where !visited[k] {
                        stack.append(k)
                        visited[k] = true
                    }
                    hits[t] = []
                }
                for dy in -1...1 {
                    for dx in -1...1 {
                        let k = j + dy * width + dx
                        if !id.indices.contains(k) || !inside[k] {
                            border = true
                            continue
                        }
                        if layers[k] != layer || visited[k] { continue }
                        visited[k] = true
                        stack.append(k)
                    }
                }
            }
            let island = !border && size < 150
            if layer == .other || layer == .miss || layer == .outside || island {
                errors.append("\(labels[i]) \(size) mm² at \(i%width-width/2),\(top-i/width) t\(id[i]/3)")
            }
        }
        return errors
    }

    static func check(_ cast: Cast, _ company: [Persona]) -> (Bool, String) {
        let people = company.filter(open)
        var failures: [String] = [], meshes = 0
        for w in people {
            let k = cast.skel(w.body)
            // Rebuild the opaque triangles on the CPU so a cached wardrobe still has emit sites.
            for (l, s) in cast.finish(w, tracing: true).lods.enumerated() {
                let errors = grid(w, k, s, l)
                if !errors.isEmpty { failures.append("\(w.name) L\(l) " + errors.joined(separator: ", ")) }
                meshes += 1
            }
        }
        return (
            !people.isEmpty && meshes == 3 * people.count && failures.isEmpty,
            "Jacket openings on \(people.count) people (\(meshes) meshes), \(failures.count) failed material or 1.5 cm² island checks. "
                + failures.joined(separator: ", ")
        )
    }
}

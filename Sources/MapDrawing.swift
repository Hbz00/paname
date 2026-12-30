import CoreText
import Foundation
import simd

/// The map is north up. Drawing coordinates start at the top left, AppKit points at the bottom left.
struct MapFrame: Equatable {
    var size: CGSize, centre: V2, scale: Float
    var player: V2?, goal: V2?
    var route = [V2]()
    var stories = [V2](), givers = [Int](), counters = [V2](), closed = [V2](), finds = [V2](), garage: V2?
    var half: V2 { V2(Float(size.width), Float(size.height)) / 2 }
    func project(_ p: V2) -> V2 { (p - centre) * scale + half }
    func world(_ p: V2) -> V2 { (p - half) / scale + centre }
    func offset(_ point: CGPoint) -> V2 { V2(Float(point.x), Float(size.height) - Float(point.y)) - half }

    static func minimum(_ span: V2, _ size: CGSize) -> Float {
        min(Float(size.width) * 0.96 / span.x, Float(size.height) * 0.96 / span.y)
    }
    static let maximum: Float = 2.6
    mutating func zoom(_ factor: Float, around point: V2, minimum: Float) {
        let before = scale
        scale = clampf(scale * factor, minimum, Self.maximum)
        centre += point * (1 / before - 1 / scale)
    }

    mutating func constrain(_ lo: V2, _ hi: V2, _ dt: Float) {
        let mid = (lo + hi) / 2
        let view: V2 = half * (0.8 / scale)
        let margin = simd_max((hi - lo) / 2 - view, V2.zero)
        let focus = mix2(mid, player ?? mid, smooth(1, 1.8, scale / Self.minimum(hi - lo, size)))
        let target = simd_clamp(centre, simd_min(mid - margin, focus), simd_max(mid + margin, focus))
        let delta = (centre - target) * scale
        if len(delta) < 0.5 {
            centre = target
        } else {
            centre = target + simd_clamp(delta, V2(repeating: -64), V2(repeating: 64)) * exp(-dt * 15) / scale
        }
    }
}

/// The signs of both maps: a triangle is somebody who has something to do, a diamond a counter, a square the garage.
enum MapPin {
    case giver, counter, garage, find, shut, goal
    func draw(_ c: CGContext, _ q: CGPoint, _ paper: CGColor) {
        let p: [(CGFloat, CGFloat)]
        switch self {
        case .giver: p = [(0, -11), (11, 9), (-11, 9)]
        case .goal: p = [(-11, -9), (11, -9), (0, 11)]
        case .counter: p = [(0, -9), (9, 0), (0, 9), (-9, 0)]
        case .garage: p = [(-7, -7), (7, -7), (7, 7), (-7, 7)]
        case .find: p = [(0, -6), (6, 0), (0, 6), (-6, 0)]
        case .shut: p = [(-9, -3.5), (9, -3.5), (9, 3.5), (-9, 3.5)]
        }
        let path = Paper.polygon(p.map { ($0.0 + q.x, $0.1 + q.y) })
        c.setLineJoin(.miter)
        c.setLineWidth(6)
        c.setStrokeColor(Paper.ink)
        c.addPath(path)
        c.strokePath()
        c.setFillColor(paper)
        c.addPath(path)
        c.fillPath()
    }
}

/// All screen bounds include the halo. Oriented boxes let two parallel streets share a narrow block.
struct MapLabel {
    let text: String, centre: V2, axis: V2, half: V2
    func radius(_ d: V2) -> Float { abs(simd_dot(axis, d)) * half.x + abs(cross2(axis, d)) * half.y }
    func intersects(_ other: Self) -> Bool {
        let d = other.centre - centre
        if simd_length_squared(d) > pow(len(half) + len(other.half), 2) { return false }
        for u in [axis, perp(axis), other.axis, perp(other.axis)] {
            if abs(simd_dot(u, d)) >= radius(u) + other.radius(u) { return false }
        }
        return true
    }
}

/// Keep connected lengths of a street together even where the survey split it into short edges.
struct MapStreet {
    var name: String, rank: Int, points: [V2], s: [Float] = [0]
    var length: Float { s.last! }
    func at(_ x: Float) -> V2 {
        let i = s.dropFirst().firstIndex(where: { $0 >= x }) ?? s.count - 1
        return mix2(points[i - 1], points[i], clampf((x - s[i - 1]) / (s[i] - s[i - 1]), 0, 1))
    }
    static func streets(_ g: TownGraph) -> [Self] {
        var taken = Set<Int>(), result: [Self] = []
        for i in g.edges.indices.sorted(by: { g.edges[$0].len > g.edges[$1].len }) {
            let e = g.edges[i], name = Int(e.name)
            guard name > 0, g.names.indices.contains(name), !g.names[name].isEmpty, taken.insert(i).inserted else { continue }
            var rank = Int(e.cls)
            func follow(_ start: Int, _ before: Int) -> [V2] {
                var p = start, d = norm(g.p[start] - g.p[before]), path = [g.p[start]]
                while true {
                    var best: Int?, dot: Float = 0.75
                    for k in g.at(p) {
                        let j = Int(k)
                        guard !taken.contains(j), g.edges[j].name == e.name else { continue }
                        let score = simd_dot(d, norm(g.p[g.far(j, p)] - g.p[p]))
                        if score > dot {
                            best = j
                            dot = score
                        }
                    }
                    guard let j = best else { break }
                    taken.insert(j)
                    rank = max(rank, Int(g.edges[j].cls))
                    let next = g.far(j, p)
                    d = norm(g.p[next] - g.p[p])
                    p = next
                    path.append(g.p[p])
                }
                return path
            }
            let a = Int(e.a), b = Int(e.b)
            let path = Array(follow(a, b).reversed()) + follow(b, a)
            let title = g.names[name]
            if title.hasPrefix("Pont ") || title.hasPrefix("Place ") || title.hasPrefix("Carrefour ") { rank = 4 }
            var street = Self(name: title, rank: rank, points: path)
            for j in path.indices.dropFirst() { street.s.append(street.s[j - 1] + dist(path[j - 1], path[j])) }
            result.append(street)
        }
        return result.sorted { ($0.rank, $0.length) > ($1.rank, $1.length) }
    }
}

final class MapDrawing {
    let streets: [MapStreet], districts: [(String, V2)], graph: TownGraph, closed: [V2]
    private let graphFillRule: CGPathFillRule
    private var fills: [(CGPath, CGRect, Int)] = [], boundary = CGMutablePath()
    private let palette = Paper.land
    private static func point(_ p: V2) -> CGPoint { CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) }

    init(_ town: Town) {
        graphFillRule = town.file.wholeSixth ? .evenOdd : .winding
        graph = town.graph
        var ways = MapStreet.streets(graph)
        // The pedestrian deck at the Institut has no named road edge.
        for b in town.bridges where b.iron && dist(b.a + b.d * b.long / 2, V2(1450, -225)) < 115 {
            ways.insert(MapStreet(name: "Pont des Arts", rank: 4, points: [b.a, b.a + b.d * b.long], s: [0, b.long]), at: 0)
        }
        streets = ways
        closed = town.rim?.closedBridges ?? []
        var places = town.districts.filter {
            !$0.0.hasPrefix("Rue ") && !$0.0.hasPrefix("Quai ") && $0.0 != "Pont Neuf" && $0.0 != "Luxembourg"
        }
        if town.file.wholeSixth { places.insert(("Jardin du Luxembourg", V2(1280, 1090)), at: 0) }
        districts = places.filter { town.known($0.1) }
        if town.file.wholeSixth {
            town.map { rings, k in
                let path = CGMutablePath()
                for ring in rings where ring.count >= 3 {
                    path.addLines(between: ring.map { CGPoint(x: CGFloat($0.x) / 1000, y: CGFloat($0.y) / 1000) })
                    path.closeSubpath()
                }
                fills.append((path, path.boundingBoxOfPath, k))
            }
        } else {
            // The first release stores the surveyed edge on triangles. Batch nearby triangles by colour.
            var batches: [Int: CGMutablePath] = [:]
            town.chart { k, points in
                let id = City.key(points[0], 128) * 8 + k
                let path = batches[id] ?? CGMutablePath()
                path.addLines(between: points.map(Self.point))
                path.closeSubpath()
                batches[id] = path
            }
            for (id, path) in batches.sorted(by: { ($0.key & 7) < ($1.key & 7) }) {
                fills.append((path, path.boundingBoxOfPath, id & 7))
            }
        }
        // The fence separates the survey from invented ground, including on the old rectangular cut.
        for l in town.lays.values {
            let t = l.top, o = V2(Float(l.x), Float(l.z)) * 256
            func known(_ i: Int) -> Bool {
                let a = Int(t.area[i])
                return l.real.indices.contains(a) && l.real[a]
            }
            for i in 0..<t.count where known(i) {
                for k in 0..<3 {
                    let j = Int(t.nb[i * 3 + k])
                    if j < 0 || known(j) { continue }
                    boundary.move(to: Self.point(o + t.p(i, k)))
                    boundary.addLine(to: Self.point(o + t.p(i, (k + 1) % 3)))
                }
            }
        }
    }

    func draw(_ frame: MapFrame) -> (CGImage, [MapLabel]) {
        let size = frame.size, scale = CGFloat(frame.scale)
        let density = min(2, 3000 / size.width, 2000 / size.height)
        let w = Int((size.width * density).rounded(.up)), h = Int((size.height * density).rounded(.up))
        let origin = frame.world(.zero),
            window = CGRect(origin: Self.point(origin), size: CGSize(width: size.width / scale, height: size.height / scale))
        var labels: [MapLabel] = []
        let image = tex(w, h) { c in
            c.scaleBy(x: CGFloat(w) / size.width, y: CGFloat(h) / size.height)
            c.r(0, 0, size.width, size.height, Paper.white)
            c.saveGState()
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: -window.minX, y: -window.minY)
            // The first district has overlapping triangles. Smoothing every internal edge is costly and leaves seams.
            if graphFillRule == .winding || density > 1.5 { c.setShouldAntialias(false) }
            for (path, box, k) in fills where window.intersects(box) {
                c.addPath(path)
                c.setFillColor(palette[k])
                c.fillPath(using: graphFillRule)
            }
            c.setShouldAntialias(true)
            c.setLineCap(.round)
            let roads = graph.near(frame.centre, frame.half.max() / frame.scale + 35)
            let colors = [Paper.lane, Paper.street, Paper.avenue]
            for pass in -1...2 {
                for id in roads {
                    let e = graph.edges[id], rank = min(Int(e.cls), 2)
                    if pass >= 0 && rank != pass { continue }
                    let a = Self.point(graph.p[Int(e.a)]), b = Self.point(graph.p[Int(e.b)])
                    let width = e.cars ? max(CGFloat(e.wide), 1.6 / scale) : 1.5
                    let color = pass < 0 ? Paper.white : (e.cars ? colors[rank] : Paper.path)
                    c.line(a.x, a.y, b.x, b.y, width + (pass < 0 ? 1.6 / scale : 0), color)
                }
            }
            c.setStrokeColor(Paper.path)
            c.setLineWidth(1.6 / scale)
            c.addPath(boundary)
            c.strokePath()
            c.restoreGState()
            var reserved: [MapLabel] = []
            for p in [frame.player, frame.goal].compactMap({ $0 }) {
                reserved.append(MapLabel(text: "", centre: frame.project(p), axis: V2(1, 0), half: V2(18, 18)))
            }
            func pin(_ p: V2, _ shape: MapPin, _ paper: CGColor) {
                let a = frame.project(p), q = Self.point(a)
                guard q.x >= 0 && q.x <= size.width && q.y >= 0 && q.y <= size.height else { return }
                shape.draw(c, q, paper)
                reserved.append(MapLabel(text: "", centre: a, axis: V2(1, 0), half: V2(12, 12)))
            }
            for p in closed { pin(p, .shut, Paper.white) }
            for p in frame.finds { pin(p, .find, Paper.fold) }
            for p in frame.closed { pin(p, .counter, Paper.street) }
            for p in frame.counters { pin(p, .counter, Paper.white) }
            for (i, p) in frame.stories.enumerated() {
                pin(p, .giver, Paper.people[frame.givers.indices.contains(i) ? frame.givers[i] : 0])
            }
            if let p = frame.garage { pin(p, .garage, Paper.white) }
            labels = lettering(c, frame, reserved)
        }
        return (image, labels)
    }

    func lettering(_ c: CGContext, _ frame: MapFrame, _ reserved: [MapLabel]) -> [MapLabel] {
        var labels: [MapLabel] = []
        let scale = frame.scale, half = frame.half
        let zoom = min(1.25, max(0.92, half.y / 390))
        // The live route sits above this sheet. Leave room for its stroke between the names.
        let route = zip(frame.route, frame.route.dropFirst()).map { a, b -> MapLabel in
            let d = (b - a) * scale
            return MapLabel(text: "", centre: frame.project((a + b) / 2), axis: norm(d), half: V2(len(d) / 2 + 4, 4))
        }
        /// a name in Charter, or in cut letters, around its own middle
        typealias Shape = (box: CGRect, path: CGPath)
        func shape(_ path: CGPath) -> Shape {
            let b = path.boundingBoxOfPath
            var t = CGAffineTransform(translationX: -b.midX, y: -b.midY)
            return (b.offsetBy(dx: -b.midX, dy: -b.midY), path.copy(using: &t)!)
        }
        func line(_ text: String, _ points: Float, _ font: String = "Charter-Bold") -> Shape {
            let l = Paper.line(text, CTFontCreateWithName(font as CFString, CGFloat(points * zoom), nil), Paper.ink),
                path = CGMutablePath()
            for run in CTLineGetGlyphRuns(l) as! [CTRun] {
                let n = CTRunGetGlyphCount(run), look = CTRunGetAttributes(run) as NSDictionary, f = look[kCTFontAttributeName] as! CTFont
                var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
                CTRunGetGlyphs(run, CFRange(), &glyphs)
                CTRunGetPositions(run, CFRange(), &at)
                for i in 0..<n {
                    let t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: at[i].x, ty: 0)
                    if let g = CTFontCreatePathForGlyph(f, glyphs[i], nil) { path.addPath(g, transform: t) }
                }
            }
            return shape(path)
        }
        func cut(_ text: String, _ points: Float) -> Shape {
            shape(Cut.word(Paper.proper(text, french: true), CGFloat(points * zoom)).path)
        }
        func put(_ text: String, _ l: Shape, _ p: V2, _ d: V2, _ color: CGColor, _ halo: CGColor) {
            let b = l.box
            let axis = d.x < 0 ? -d : d
            let size = V2(Float(b.width) / 2 + 6, Float(b.height) / 2 + 4)
            func fits(_ label: MapLabel) -> Bool {
                let limit = half - V2(label.radius(V2(1, 0)), label.radius(V2(0, 1)))
                let q = label.centre
                return abs(q.x - half.x) < limit.x && abs(q.y - half.y) < limit.y
                    && !reserved.contains(where: label.intersects)
                    && !labels.contains(where: { label.intersects($0) || ($0.text == text && dist(q, $0.centre) < max(500, 4 * size.x)) })
            }
            var label = MapLabel(text: text, centre: p, axis: axis, half: size)
            guard fits(label) else { return }
            if route.contains(where: label.intersects) {
                let offset = perp(axis) * (size.y + 5)
                let sides = [p - offset, p + offset].map { MapLabel(text: text, centre: $0, axis: axis, half: size) }
                guard let clear = sides.first(where: { fits($0) && !route.contains(where: $0.intersects) }) else { return }
                label = clear
            }
            labels.append(label)
            c.saveGState()
            c.translateBy(x: CGFloat(label.centre.x), y: CGFloat(label.centre.y))
            c.rotate(by: CGFloat(atan2(axis.y, axis.x)))
            c.setLineJoin(.bevel)
            c.setLineWidth(3.4)
            c.setStrokeColor(halo)
            c.setFillColor(color)
            c.addPath(l.path)
            c.strokePath()
            c.addPath(l.path)
            c.fillPath()
            c.restoreGState()
        }
        for pass in 0...1 {
            if pass == 0 {
                for (text, point) in districts where text.hasPrefix("Jardin") {
                    let p = frame.project(point)
                    if abs(p.x - half.x) > half.x || abs(p.y - half.y) > half.y { continue }
                    put(text, cut(text, 15), p, V2(1, 0), Paper.ink, Paper.garden)
                }
                for (point, angle) in [(V2(1455, -214), Float(0.34)), (V2(1740, 104), 0.70), (V2(1200, -264), 0.27)] {
                    put(
                        "La Seine", cut("La Seine", 16), frame.project(point), V2(cos(angle), sin(angle)), Paper.ink, Paper.water)
                }
            }
            if pass == 1 {
                for (text, point) in districts where !text.hasPrefix("Jardin") {
                    let p = frame.project(point)
                    if abs(p.x - half.x) > half.x || abs(p.y - half.y) > half.y { continue }
                    put(text, cut(text, 14), p, V2(1, 0), Paper.ink, Paper.white)
                }
            }
            for street in streets where (street.rank >= 2) == (pass == 0) {
                let rank = street.rank
                if (rank == 0 && scale < 0.99) || (rank == 1 && scale < 0.60) { continue }
                let title = street.name, place = rank == 4
                let l = line(title, place ? 13 : (rank >= 2 ? 13 : 11.5), place ? "Charter-BoldItalic" : "Charter-Bold")
                let width = Float(l.box.width) + 2
                let r = width / (2 * scale)
                if street.length < r * (title.hasPrefix("Pont ") ? 0.04 : (place ? 0.45 : 2.05)) { continue }
                let mid = street.length / 2, step = max(28, width * 0.55) / scale
                for j in 0...Int(mid / step) {
                    for sign: Float in j == 0 ? [1] : [1, -1] {
                        let s = mid + sign * Float(j) * step
                        if !place && min(s, street.length - s) < r { continue }
                        let p = frame.project(street.at(s))
                        if abs(p.x - half.x) > half.x || abs(p.y - half.y) > half.y { continue }
                        let bridge = title.hasPrefix("Pont ")
                        let a = street.at(s - r), b = street.at(s + r), d = norm(b - a)
                        if !place && (dist(a, b) < 1.92 * r || abs(cross2(street.at(s) - a, d)) * scale > 5) { continue }
                        put(title, l, p, place && !bridge ? V2(1, 0) : d, Paper.ink, Paper.white)
                    }
                }
            }
        }
        return labels
    }
}

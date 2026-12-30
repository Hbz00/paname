import Foundation

struct Traffic {
    let roads: [Shape]
    let lines = Segs(8000)
    let names: [Set<String>]

    static func key(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).filter(\.isLetter)
    }

    init(_ roads: [Shape]) {
        self.roads = roads
        names = roads.map { s in
            Set(["gauche", "droite"].map { Traffic.key(s.text("nom_voie_ban_" + $0)) })
        }
        for (i, s) in roads.enumerated() where s.text("nature").hasPrefix("Route") {
            lines.add(s.rings[0], i, closed: false)
        }
    }

    // Orientation is relative to the surveyed polyline, not to increasing house numbers.
    func direction(_ a: MM, _ b: MM, _ street: String) -> Int? {
        let name = Traffic.key(street)
        guard !name.isEmpty else { return nil }
        let u = unit(D(b) - D(a))
        let k = lines.nearest((D(a) + D(b)) / 2, 8500) { j in
            let line = lines.s[j]
            return names[line.id].contains(name) && abs(dot(u, unit(line.b - line.a))) > 0.88
        }.i
        guard k >= 0 else { return nil }
        let line = lines.s[k]
        let sign = dot(u, line.b - line.a) < 0 ? -1 : 1
        switch roads[line.id].text("sens_de_circulation") {
        case "Double sens": return 0
        case "Sens direct": return sign
        case "Sens inverse": return -sign
        default: return nil
        }
    }
}

extension Town {
    // The medial line changes its sampling when a junction is added. Replace whole chains
    // between shared junctions, so a new sample cannot disconnect an old street.
    func splice(_ prior: PlanFile) {
        var current = file
        // A clipped medial line often samples the same junction a millimetre
        // away. Match mutual nearest neighbours before finding whole chains.
        let released = Dots(4000, prior.nodes.map(\.p))
        let survey = Dots(4000, current.nodes.map(\.p))
        for i in current.nodes.indices {
            let p = survey.p[i]
            guard let j = released.around(p, 2250).first?.i else { continue }
            let q = released.p[j]
            if within([Area.original], q), away(D(q), Area.original) > 10000,
                survey.around(q, 2250).first?.i == i
            {
                current.nodes[i] = prior.nodes[j]
            }
        }
        let common = Set(current.nodes.map(\.p)).intersection(prior.nodes.map(\.p))
        func chains(_ f: PlanFile) -> [Bool] {
            var at = [[Int]](repeating: [], count: f.nodes.count)
            for (i, e) in f.edges.enumerated() {
                at[e.a].append(i)
                at[e.b].append(i)
            }
            var seen = f.edges.map { _ in false }
            var result = seen
            for i in f.edges.indices where !seen[i] {
                var queue = [i], group: [Int] = []
                var inner = true
                while let j = queue.popLast() {
                    if seen[j] { continue }
                    seen[j] = true
                    group.append(j)
                    let e = f.edges[j]
                    for v in [e.a, e.b] {
                        let p = f.nodes[v].p
                        if !within([Area.original], p) || away(D(p), Area.original) < 5000 { inner = false }
                        if !common.contains(p) { queue += at[v] }
                    }
                }
                for j in group { result[j] = inner }
            }
            return result
        }
        file.nodes = []
        file.edges = []
        file.names = prior.names
        var nodes: [MM: Int] = [:]
        for (f, reuse) in [(prior, true), (current, false)] {
            let use = chains(f)
            func vertex(_ i: Int) -> Int {
                let q = f.nodes[i]
                if let k = nodes[q.p] { return k }
                nodes[q.p] = file.nodes.count
                file.nodes.append(q)
                return file.nodes.count - 1
            }
            for (i, e) in f.edges.enumerated() where use[i] == reuse {
                var piece = e
                piece.a = vertex(e.a)
                piece.b = vertex(e.b)
                let name = f.names[e.name]
                if !file.names.contains(name) { file.names.append(name) }
                piece.name = file.names.firstIndex(of: name)!
                file.edges.append(piece)
            }
        }
    }

    func traffic(_ ign: Traffic) {
        guard let old = district?.file else { return }
        var matched = Set<String>(), differ = Set<String>()
        for e in old.edges where e.flags & PlanEdge.closed == 0 {
            let name = old.names[e.name]
            guard let d = ign.direction(old.nodes[e.a].p, old.nodes[e.b].p, name) else { continue }
            matched.insert(name)
            if d != e.flags & PlanEdge.oneway { differ.insert(name) }
        }
        log.note("first district direction differences", differ.sorted().joined(separator: ", "))
        trafficReport.append("IGN: \(differ.count) of \(matched.count) matched first-district street names disagree on at least one piece")
        splice(old)
        // At a clipped end the centreline can survive pruning even beyond the driveable surface.
        // Keep such a stub for its width, but do not route vehicles past the last safe point.
        for i in file.edges.indices {
            let e = file.edges[i]
            let a = file.nodes[e.a].p, b = file.nodes[e.b].p
            if Area.core(a) && Area.core(b) { continue }
            if e.cls == 3 {
                let width = net.across((D(a) + D(b)) / 2, unit(D(b) - D(a)))
                file.edges[i].wide = max(e.wide, min(Int(width / 10), 2600))
            }
            if e.flags & PlanEdge.closed == 0 && drive.least([D(a), D(b)], e.flags & PlanEdge.over != 0) < 755 {
                file.edges[i].flags |= PlanEdge.closed
                log.note("unsafe end", "\(file.names[e.name]) \(Log.place(a)) to \(Log.place(b))")
            }
        }
        var adj = [[Int]](repeating: [], count: file.nodes.count)
        for (i, e) in file.edges.enumerated() where e.flags & PlanEdge.closed == 0 {
            adj[e.a].append(i)
            adj[e.b].append(i)
        }
        var one = file.edges.map { _ in false }
        func reach(_ start: Int, _ back: Bool) -> [Bool] {
            var seen = file.nodes.map { _ in false }, stack = [start]
            seen[start] = true
            while let v = stack.popLast() {
                for i in adj[v] {
                    let e = file.edges[i]
                    if one[i] && (e.a == v) == back { continue }
                    let u = e.a == v ? e.b : e.a
                    if !seen[u] {
                        seen[u] = true
                        stack.append(u)
                    }
                }
            }
            return seen
        }
        let root = adj.indices.max { adj[$0].count < adj[$1].count }!
        let connected = reach(root, false)
        var requests: [(Int, Int)] = []
        var applied = 0, conflict = 0
        for i in file.edges.indices {
            var e = file.edges[i]
            if !connected[e.a] { file.edges[i].flags |= PlanEdge.closed }
            if file.edges[i].flags & PlanEdge.closed != 0 { continue }
            let a = file.nodes[e.a].p, b = file.nodes[e.b].p
            let existing = within([Area.original], R((D(a) + D(b)) / 2))
            if !existing, let d = ign.direction(a, b, file.names[e.name]) {
                e.flags &= ~(PlanEdge.thought | PlanEdge.seen | PlanEdge.oneway)
                if d < 0 { swap(&e.a, &e.b) }
                if d != 0 { e.flags |= PlanEdge.oneway }
                file.edges[i] = e
                applied += 1
                if d != 0 { requests.append((1, i)) }
            } else if e.flags & PlanEdge.oneway != 0 {
                requests.append((existing ? 0 : 2, i))
            }
        }
        // Keep the two-way escape at a cut street if its real return route is outside the file.
        for (priority, i) in requests.sorted(by: { $0 < $1 }) {
            one[i] = true
            let e = file.edges[i]
            if !reach(e.b, false)[e.a] {
                one[i] = false
                file.edges[i].flags &= ~(PlanEdge.oneway | PlanEdge.thought | PlanEdge.seen)
                if priority == 1 { conflict += 1 }
                log.note("return route", "\(file.names[e.name]) at \(Log.place(file.nodes[e.a].p)) kept two-way")
            }
        }
        trafficReport.append("IGN directions applied to \(applied - conflict) new pieces, \(conflict) need a return route")
    }
}

extension Town {
    // Pruning the medial axis removes short ends at the rim. Trace their remaining surveyed
    // length, including disconnected fragments, as closed roads with no through route.
    func rimStreets(_ ign: Traffic) {
        let existing = Segs(8000)
        for e in file.edges { existing.add(D(file.nodes[e.a].p), D(file.nodes[e.b].p)) }
        for q in street.parts where q.label.kind == .road && q.area > 5 {
            let ring = q.rings[0], p = D(inner(ring))
            if Area.core(R(p)) { continue }
            let toLine = existing.nearest(p, 15_000).d
            if toLine < 15000 && (away(p, box) > 6000 || toLine < 2500) { continue }
            let near = ign.lines.nearest(p, 18_000)
            guard near.i >= 0 else { continue }
            let road = ign.lines.s[near.i], u = unit(road.b - road.a)
            func toEnd(_ d: P2) -> P2 {
                var a = p
                while within(q.rings, R(a + d * 250)) { a += d * 250 }
                return a
            }
            let a = toEnd(-u), b = toEnd(u)
            if len(b - a) < 500 { continue }
            let w = len(toEnd(inward(u)) - toEnd(-inward(u)))
            let name = ign.roads[road.id].text("nom_voie_ban_gauche")
            if !file.names.contains(name) { file.names.append(name) }
            let i = file.nodes.count
            for v in [R(a), R(b)] { file.nodes.append(PlanNode(p: v, y: Int(height(at: v).rounded()))) }
            file.edges.append(
                PlanEdge(a: i, b: i + 1, cls: 0, wide: Int(w / 10), flags: PlanEdge.closed, name: file.names.firstIndex(of: name)!))
            log.note("cut road", "\(name) at \(Log.place(p))")
        }
    }
}

import Foundation

/// The shortest way from a to b on ground for which `ok` holds, in straight pieces; it keeps a little off the walls. nil: there is none within the box
func route(_ a: P2, _ b: P2, _ lo: P2, _ hi: P2, _ ok: (P2) -> Bool) -> [P2]? { func sees(_ u: P2, _ v: P2) -> Bool { let l = len(v - u), n = max(1, Int((l / 100).rounded(.up))); for k in 0...n where !ok(u + (v - u) * (Double(k) / Double(n))) { return false }; return true }; if sees(a, b) { return [a, b] }
    for g in [250.0, 125] { let w = Int((hi.x - lo.x) / g) + 2, h = Int((hi.y - lo.y) / g) + 2; if w * h > 1_000_000 { return nil }; func at(_ k: Int) -> P2 { lo + P2(Double(k % w), Double(k / w)) * g }; var free = [Int8](repeating: -1, count: w * h); func on(_ k: Int) -> Bool { if free[k] < 0 { free[k] = ok(at(k)) ? 1 : 0 }; return free[k] == 1 }
        func cell(_ p: P2) -> Int? { let x = Int(((p.x - lo.x) / g).rounded()), y = Int(((p.y - lo.y) / g).rounded()); var best: (Double, Int)? = nil; for v in max(0, y - 2)...max(0, min(h - 1, y + 2)) { for u in max(0, x - 2)...max(0, min(w - 1, x + 2)) { let k = v * w + u, d = len(at(k) - p); if on(k) && d < (best?.0 ?? 1e9) && sees(p, at(k)) { best = (d, k) } } }; return best?.1 }
        guard let s = cell(a), let e = cell(b) else { continue }; var best = [Float](repeating: .infinity, count: w * h), from = [Int32](repeating: -1, count: w * h), heap: [(Float, Int32)] = [(0, Int32(s))]; best[s] = 0
        func push(_ x: (Float, Int32)) { heap.append(x); var i = heap.count - 1; while i > 0 { let u = (i - 1) / 2; if (heap[u].0, heap[u].1) <= (heap[i].0, heap[i].1) { break }; heap.swapAt(u, i); i = u } }
        func pop() -> (Float, Int32) { let t = heap[0], l = heap.removeLast(); if !heap.isEmpty { heap[0] = l; var i = 0; while true { var m = i; for c in [2 * i + 1, 2 * i + 2] where c < heap.count && (heap[c].0, heap[c].1) < (heap[m].0, heap[m].1) { m = c }; if m == i { break }; heap.swapAt(i, m); i = m } }; return t }
        while !heap.isEmpty { let (c, k32) = pop(), k = Int(k32); if c > best[k] { continue }; if k == e { break }; let x = k % w, y = k / w; for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] { let u = x + dx, v = y + dy; if u < 1 || v < 1 || u >= w - 1 || v >= h - 1 { continue }; let j = v * w + u; if !on(j) || (dx != 0 && dy != 0 && !(on(y * w + u) && on(v * w + x))) { continue }; let wall = !(on(j - 1) && on(j + 1) && on(j - w) && on(j + w)), n = c + (dx != 0 && dy != 0 ? 1.4142 : 1) * (wall ? 1.8 : 1); if n < best[j] { best[j] = n; from[j] = k32; push((n, Int32(j))) } } }
        if from[e] < 0 && e != s { continue }; var q = [b, at(e)], k = e; while k != s { k = Int(from[k]); q.append(at(k)) }; q.append(a); q.reverse()
        var o = [q[0]], i = 0; while i < q.count - 1 { var j = i + 1, k = min(q.count - 1, i + 160); while k > j { if sees(q[i], q[k]) { j = k }; k -= 1 }; o.append(q[j]); i = j }; return o }
    return nil }

extension Built {
    /// the way through this house from one place inside to another, never out of its walls
    func way(_ a: P2, _ b: P2) -> [P2]? { let c = rings[0].map(D); return route(a, b, P2(c.map(\.x).min()! - 500, c.map(\.y).min()! - 500), P2(c.map(\.x).max()! + 500, c.map(\.y).max()! + 500)) { within(self.rings, R($0)) } }
    /// the middle of the longest wall shared with house n, and the direction from there into this one
    func shared(_ n: Int) -> (P2, P2)? { var best = 600.0, o: (P2, P2)? = nil; for (r, q) in party.enumerated() { for (j, x) in q.enumerated() where x == n { let (u, v) = ends(r, j), l = len(v - u); if l > best { best = l; o = ((u + v) / 2, inward(unit(v - u))) } } }; return o } }

extension Walks {
    /// joins a place to the paths of its ground, on that ground all the way; false: that cannot be done
    func tie(_ v: Int, _ g: Int, _ w: Double, _ f: Int) -> Bool { guard let m = onto(p[v], g) else { return false }; if m == v { return true }; let a = p[v], b = p[m], start = on(R(a), g) ? 0.0 : 30; func ok(_ q: P2) -> Bool { on(R(q), g) || len(q - a) < start || len(q - b) < 30 }; let l = len(b - a), n = max(1, Int(l / 100)); if l < start + 20 || (0...n).allSatisfy({ ok(a + (b - a) * (Double($0) / Double(n))) }) { link(v, m, w, f); return true }
        let lo = P2(min(a.x, b.x), min(a.y, b.y)) - P2(12_000, 12_000), hi = P2(max(a.x, b.x), max(a.y, b.y)) + P2(12_000, 12_000); guard let q = route(a, b, lo, hi, ok) else { return false }; chain(v, q, m, w, f); return true }
    /// links along a line from node a to node b
    func chain(_ a: Int, _ q: [P2], _ b: Int, _ w: Double, _ f: Int) { var l = a; for k in q.indices.dropFirst().dropLast() { let n = node(q[k], level[a]); link(l, n, w, f); l = n }; link(l, b, w, f) } }

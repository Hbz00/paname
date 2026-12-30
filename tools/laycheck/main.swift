import Foundation
import simd
// what the ground of the real town comes to, without a picture: decks, drops, heights, time
setbuf(stdout, nil)
let file = PlanFile.open(URL(fileURLWithPath: CommandLine.arguments[1]))!, tiles = file.places.map { file.tile($0.0, $0.1)! }
var ms: [Double] = [], deck: [String: Double] = [:], worst = 0.0, n10 = 0, n = 0, tri = 0; var comps: [V2] = []; var lays: [TownLay] = []
for t in tiles { let t0 = CFAbsoluteTimeGetCurrent(), l = TownLay(t, lanes: []); ms.append((CFAbsoluteTimeGetCurrent() - t0) * 1000); tri += l.top.count + l.low.count; lays.append(l); let T = l.top, o = V2(Float(t.x), Float(t.z)) * 256
    var ex: [Int32: [MM: Int]] = [:]; for (i, a) in t.areas.enumerated() where !a.y.isEmpty { var d: [MM: Int] = [:]; for (r, y) in zip(a.rings, a.y) { for (p, v) in zip(r, y) { d[p] = v } }; ex[Int32(i)] = d }
    for q in 0..<T.count { let k = T.kind[q], a = T.p(q, 0), b = T.p(q, 1), c = T.p(q, 2), m2 = Double(cross2(b - a, c - a)) / 2; if T.under[q] && k != .open { deck["\(k)", default: 0] += m2; let m = (a + b + c) / 3 + o; comps.append(m) }
        if let d = ex[T.area[q]] { for j in 0..<3 { let p = T.p(q, j), m = MM(t.lo.x + Int((p.x * 1000).rounded()), t.lo.y + Int((p.y * 1000).rounded())); if let v = d[m] { n += 1; let e = abs(Double(T.y[q * 3 + j]) * 100 - Double(v)); worst = max(worst, e); if e > 3 { n10 += 1 } } } } } }
print("ms a square:", ms.map { Int($0) }, "sum", Int(ms.reduce(0, +)), "triangles", tri); print("corners checked \(n), worst \(worst) cm, over 3 cm: \(n10)"); print("ground over the lower level, m2:", deck.map { ($0.key, Int($0.value)) })
var g: [Int: [V2]] = [:]; for p in comps { g[Int(p.x / 20) * 1000 + Int(p.y / 20) + 500, default: []].append(p) }; print("decks by 20 m cells:", g.keys.sorted().map { "\($0 / 1000 * 20),\(($0 % 1000 - 500) * 20):\(g[$0]!.count)" }.joined(separator: " "))
let G = TownGraph(file); for e in G.edges where Int(e.flags) & PlanEdge.bridge != 0 { print("bridge \(G.p[Int(e.a)]) \(G.p[Int(e.b)]) wide \(e.wide) flags \(e.flags) level \(G.level[Int(e.a)]) \(G.level[Int(e.b)])") }

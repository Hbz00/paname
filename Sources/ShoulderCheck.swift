import Foundation
import simd

// Look through the back in chest space. The open fronts can legitimately show the shirt.
enum ShoulderCheck {
    static func check(_ cast: Cast, _ company: [Persona]) -> (Bool, String) {
        var names = Set<String>()
        let people = company.filter { names.insert($0.name).inserted }.filter {
            $0.outfit.contains { $0.kind == .coat || $0.kind == .jacket }
        }
        cast.prepare(people)
        var failures = [String]()
        var total = [Int](repeating: 0, count: 5), tested = 0
        for w in people {
            guard let b = Body(w), let a = Astride(b, tall: w.tall) else { continue }
            let g = b.rig, base = Node(), dt: Float = 1 / 60
            base.addChildNode(b.node)
            var poses = [(Int, [simd_float4x4])]()
            func pose(_ k: Int) { poses.append((k, g.palette)) }
            Fitting.walk(b, base, 1, { _ in 1.35 }) { i, _ in if i % 10 == 9 { pose(4) } }
            b.saddle(.ride, a, V3(0, 0.10, -0.33), matrix_identity_float4x4, nil, dt)
            pose(2)
            for back in [false, true] {
                for t: Float in [0, 0.14, 0.28, 0.42, 0.55, 0.78] {
                    let p = Pose.fall(1.2, left: Pose.rising - t, back: back)
                    b.apply(p, p, speed: 0, scene: nil, dt, 60)
                    pose(t == 0 ? 0 : 1)
                }
            }
            for v: Float in [1.8, 2.35, 2.9] {
                var p = Pose.fall(1.2, left: 2, back: false)
                p.aL = V3(-v, 0, 0.18)
                p.aR = V3(-v, 0, -0.18)
                b.apply(p, p, speed: 0, scene: nil, dt, 60)
                pose(3)
            }
            let neck = g.pivot[g.parent[g.head]]
            var count = [Int](repeating: 0, count: 5)
            for s in cast.finish(w, tracing: true).lods {
                guard let trace = s.trace else { continue }
                var shirt = [Int](), outside = Set<Int>()
                for (i, t) in trace.starts.enumerated() {
                    let end = i + 1 < trace.starts.count ? trace.starts[i + 1].0 : s.v.count
                    for j in t.0..<end {
                        let v = s.v[j]
                        if t.1.source == "show" && (t.1.garment == .jacket || t.1.garment == .coat) { outside.insert(j) }
                        if (v.aux >> 24 == 0 || v.aux >> 24 == 4 || v.aux >> 24 == 1 || t.1.source == "Lining.sew shirt")
                            && v.py > neck.y - 0.29 && v.pz < neck.z && abs(v.px) < 0.235
                        {
                            shirt.append(j)
                        }
                    }
                }
                // Only triangles covering the shoulder band can hide these vertices.
                let tri = stride(from: 0, to: s.o.count, by: 3).filter {
                    outside.contains(Int(s.o[$0])) && s.v[Int(s.o[$0])].py > neck.y - 0.36
                }
                if tri.isEmpty { continue }
                tested += 1
                for (kind, palette) in poses {
                    let local = palette[g.chest].inverse
                    func at(_ i: Int) -> V3 {
                        let v = s.v[i], p = V4(v.px, v.py, v.pz, 1)
                        var q = V4.zero
                        for j in i * 8..<i * 8 + 4 where s.sk[j + 4] > 0 { q += (palette[Int(s.sk[j])] * p) * (Float(s.sk[j + 4]) / 255) }
                        let x = local * q
                        return V3(x.x, x.y, x.z)
                    }
                    var points = [V3](repeating: .zero, count: s.v.count)
                    for i in outside { points[i] = at(i) }
                    for i in shirt {
                        let p = at(i)
                        var front: Float = 10
                        for j in tri {
                            let a = points[Int(s.o[j])], c = points[Int(s.o[j + 1])], d = points[Int(s.o[j + 2])]
                            if p.x < min(a.x, c.x, d.x) || p.x > max(a.x, c.x, d.x) || p.y < min(a.y, c.y, d.y) || p.y > max(a.y, c.y, d.y)
                            {
                                continue
                            }
                            let e = c - a, f = d - a, h = p - a
                            let z = e.x * f.y - e.y * f.x
                            if abs(z) < 1e-10 { continue }
                            let u = (h.x * f.y - h.y * f.x) / z, v = (e.x * h.y - e.y * h.x) / z
                            if u >= 0 && v >= 0 && u + v <= 1 { front = min(front, a.z + u * e.z + v * f.z) }
                        }
                        if front < neck.z && p.z < front {
                            count[kind] += 1
                        }
                    }
                }
            }
            if count.contains(where: { $0 > 0 }) { failures.append("\(w.name) \(count)") }
            for i in total.indices { total[i] += count[i] }
        }
        return (
            tested == 3 * people.count && !people.isEmpty && total.allSatisfy { $0 == 0 },
            "\(people.count) jackets and coats, \(tested) meshes. Back shirt vertices outside when lying, rising, riding, arms up and walking \(total). "
                + failures.joined(separator: ", ")
        )
    }
}

import Foundation
import simd

/// One head made without any scan: a distance field carved like clay, coloured by hand. It exists to be compared with the scanned heads (test person `code`); nobody in the street wears it.
enum Sculpt {
    private typealias F = Field
    /// origin between the eyeballs, x to the person's left, z forward
    private static func clay(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z)
        // skull, forehead
        var d = F.ell(p, V3(0, 0.030, -0.076), V3(0.0745, 0.092, 0.097))
        d = F.un(d, F.ell(p, V3(0, 0.040, -0.036), V3(0.063, 0.052, 0.053)), 0.030)
        // face, jaw, chin
        d = F.un(d, F.ell(p, V3(0, -0.036, -0.036), V3(0.0560, 0.078, 0.052)), 0.030)
        d = F.un(d, F.cone(a, V3(0, -0.094, -0.004), V3(0.0465, -0.066, -0.060), 0.0165, 0.0165), 0.026)
        d = F.un(d, F.ell(p, V3(0, -0.1000, 0.0050), V3(0.0175, 0.0130, 0.0120)), 0.016)
        // cheekbone, cheek
        d = F.un(d, F.ell(a, V3(0.0430, -0.0260, -0.0060), V3(0.0200, 0.0150, 0.0170)), 0.022)
        d = F.un(d, F.ell(a, V3(0.0300, -0.0440, 0.0020), V3(0.0170, 0.0180, 0.0130)), 0.022)
        // brow, socket
        d = F.un(d, F.cone(a, V3(0.0110, 0.0205, 0.0125), V3(0.0430, 0.0205, -0.0030), 0.0068, 0.0060), 0.014)
        d = F.cut(d, -F.ell(a, V3(0.0320, 0.0010, 0.0215), V3(0.0195, 0.0135, 0.0150)), 0.011)
        // nose
        d = F.un(d, F.cone(p, V3(0, 0.0060, 0.0125), V3(0, -0.0340, 0.0285), 0.0058, 0.0076), 0.011)
        d = F.un(d, F.ell(p, V3(0, -0.0370, 0.0310), V3(0.0088, 0.0076, 0.0086)), 0.007)
        d = F.un(d, F.ell(a, V3(0.0108, -0.0400, 0.0205), V3(0.0058, 0.0056, 0.0080)), 0.005)
        d = F.cut(d, -F.ell(a, V3(0.0062, -0.0462, 0.0225), V3(0.0034, 0.0040, 0.0056)), 0.003)
        // the roundness of the teeth, the groove under the nose
        d = F.un(d, F.ell(p, V3(0, -0.0650, 0.0020), V3(0.0270, 0.0200, 0.0165)), 0.012)
        d += 0.0011 * exp(-pow(p.x / 0.0030, 2)) * smooth(-0.058, -0.053, p.y) * smooth(-0.044, -0.049, p.y)
        // lips
        let bow: Float = -0.0600 - 0.0016 * exp(-pow(p.x / 0.0035, 2))
        d = F.un(d, F.cone(a, V3(0.0045, bow, 0.0160), V3(0.0215, -0.0650, 0.0060), 0.0044, 0.0018), 0.0040)
        d = F.un(d, F.cone(a, V3(0, -0.0712, 0.0150), V3(0.0180, -0.0670, 0.0075), 0.0052, 0.0020), 0.0040)
        d = F.cut(d, -F.cone(a, V3(0, -0.0655, 0.0245), V3(0.0235, -0.0658, 0.0095), 0.0022, 0.0010), 0.0045)
        // lids: a thin skin over the eyeball, open in an almond
        let e = V3(0.0315, 0, 0), q = a - e, r = simd_length(q), t = clampf(q.x / 0.0150, -1, 1),
            hi: Float = 0.0052 * pow(max(1 - t * t, 0), 0.62) + 0.0006 * t, lo: Float = -0.0048 * pow(max(1 - t * t, 0), 0.75) + 0.0006 * t
        let lid = abs(r - 0.0134) - 0.0011, open = min(hi - q.y, q.y - lo, 0.02 - abs(q.x))
        if q.z > 0 { d = F.un(d, F.cut(lid, max(open, 0) > 0 ? open : max(open, -0.02), 0.0012), 0.0035) }
        if q.z > 0 { d += 0.0010 * exp(-pow((q.y - hi - 0.0042) / 0.0011, 2)) * smooth(0.016, 0.010, abs(q.x)) }
        d = F.cut(d, -(r - 0.0125), 0.0006)
        var ear = F.ell(a - V3(0, 0, 0), V3(0.0770, -0.0060, -0.0720), V3(0.0075, 0.0300, 0.0170))
        ear = F.cut(ear, -F.ell(a, V3(0.0850, -0.0020, -0.0690), V3(0.0065, 0.0205, 0.0100)), 0.003)
        ear = F.un(ear, F.ell(a, V3(0.0745, -0.0060, -0.0560), V3(0.0040, 0.0060, 0.0035)), 0.003)
        d = F.un(d, ear, 0.005)
        let neck = F.un(
            F.cone(p, V3(0, -0.080, -0.070), V3(0, -0.215, -0.092), 0.0480, 0.0500),
            F.cone(a, V3(0.0500, -0.060, -0.080), V3(0.0100, -0.205, -0.050), 0.0095, 0.0070), 0.018)
        d = F.un(d, neck, 0.018)
        return F.cut(d, -0.205 - p.y, 0.002)
    }
    /// share of melanin and blood, painted on by place; 1 is the person's own tone
    private static func paint(_ p: V3) -> V3 {
        let a = V3(abs(p.x), p.y, p.z)
        func g(_ c: V3, _ r: V3) -> Float { exp(-simd_length_squared((a - c) / r)) }
        var c = V3(0.80, 0.80, 0.80)
        let red =
            0.55 * g(V3(0.036, -0.034, 0.004), V3(0.017, 0.013, 0.02)) + 0.60 * g(V3(0, -0.038, 0.032), V3(0.011, 0.009, 0.014)) + 0.7
            * g(V3(0.077, -0.006, -0.07), V3(0.012, 0.03, 0.02)) + 0.3 * g(V3(0, -0.10, 0.012), V3(0.014, 0.010, 0.02))
        c *= V3(1 + 0.08 * red, 1 - 0.22 * red, 1 - 0.25 * red)
        c *=
            1 - V3(0.16, 0.20, 0.17) * g(V3(0.031, -0.0125, 0.010), V3(0.012, 0.005, 0.02)) - V3(0.12, 0.18, 0.20)
            * g(V3(0.031, 0.011, 0.010), V3(0.014, 0.006, 0.02))
        let u = clampf(a.x / 0.0225, 0, 1), top: Float = -0.0575 - 0.0055 * u * u + 0.0012 * exp(-pow((a.x - 0.0045) / 0.003, 2)),
            low: Float = -0.0772 + 0.0100 * u * u,
            lip =
                smooth(top + 0.0008, top - 0.0008, p.y) * smooth(low - 0.0010, low + 0.0010, p.y) * smooth(0.0235, 0.0215, a.x)
                * smooth(0, 0.004, p.z)
        c = mix3(c, V3(0.70, 0.36, 0.36), lip * 0.85)
        c *= 1 - 0.65 * lip * exp(-pow((p.y + 0.0655) / 0.0007, 2))
        let q = a - V3(0.0315, 0, 0), r = simd_length(q)
        c = mix3(c, V3(0.62, 0.30, 0.26), smooth(0.0132, 0.0126, r) * smooth(0, 0.004, q.z))
        return c
    }
    static func head(_ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let mid = V3(0, k.pos[k.at("LEye")].y, k.pos[k.at("LEye")].z), hb = UInt32(k.at("Head")), nb = UInt32(k.at("Neck")),
            sp = UInt32(k.at("Spine2")),
            m = Field.mesh(clay, V3(-0.092, -0.21, -0.180), V3(0.092, 0.130, 0.060), [0.00165, 0.0045, 0.010][l])
        let first = UInt32(s.v.count)
        for i in m.p.indices {
            let p = m.p[i], n = smooth(-0.075, -0.125, p.y - p.z * 0.35), b = smooth(-0.165, -0.215, p.y), wn = UInt32((n - b * n) * 255),
                wb = UInt32(b * n * 255)
            _ = s.add(
                p + mid, m.n[i], V2(p.x, p.y), col: paint(p), ao: 0.25 + 0.75 * m.ao[i], mat: M.skin.rawValue, kind: .hand, sub: 3,
                sk: (hb | nb << 8 | sp << 16, (255 - wn - wb) | wn << 8 | wb << 16))
        }
        s.o += m.i.map { $0 + first }
        // lashes along the edge of the upper lid
        if l == 0 {
            for sd in [Float(1), -1] {
                var top: [UInt32] = [], tip: [UInt32] = []
                for i in 0...16 {
                    let t = Float(i) / 8 - 1, x = t * 0.0142, y = 0.0052 * pow(max(1 - t * t, 0), 0.62) + 0.0006 * t,
                        z = max(0.0141 * 0.0141 - x * x - y * y, 0).squareRoot(), c = mid + V3(sd * (0.0315 + x), y, z)
                    for (j, o) in [V3(0, 0, 0), V3(sd * x * 0.16, 0.0012, 0.0036)].enumerated() {
                        let v = s.add(
                            c + o, V3(0, 0.5, 0.86), V2(Float(i) / 16, Float(j)), col: V3(0.008, 0.006, 0.005), mat: M.hair.rawValue,
                            kind: .made, sub: 10, sk: (hb, 255))
                        if j == 0 { top.append(v) } else { tip.append(v) }
                    }
                }
                for i in 0..<16 {
                    let q = [top[i], top[i + 1], tip[i], top[i + 1], tip[i + 1], tip[i]]
                    s.o += q
                    s.o += [q[0], q[2], q[1], q[3], q[5], q[4]]
                }
            }
        }
    }
}

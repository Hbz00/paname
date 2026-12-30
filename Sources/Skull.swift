import Foundation
import simd

/// The shape of a head: proportions, bones, soft parts, eyes. Every head starts from a scan and is carved from there.
extension Persona {
    /// what makes a face somebody's: every number is a share of a marked but natural difference, about -1.5...1.5, on top of the proportions of a grown woman or man
    struct Form {
        /// the skull and the frame: width at the temples, the cheekbones, the jaw and the chin; heights of forehead, middle and lower face; depths of brow, forehead, cheekbone, chin and mouth
        var skullW: Float = 0, skullH: Float = 0, skullL: Float = 0, wide: Float = 0, jaw: Float = 0, chinW: Float = 0, fore: Float = 0,
            mid: Float = 0, long: Float = 0, brow: Float = 0, slope: Float = 0, bones: Float = 0, chinOut: Float = 0, muzzle: Float = 0
        /// the soft parts
        var cheek: Float = 0, noseW: Float = 0, noseL: Float = 0, noseOut: Float = 0, bridge: Float = 0, hump: Float = 0, tip: Float = 0,
            lipUp: Float = 0, lipLow: Float = 0, mouthW: Float = 0, mouthY: Float = 0, corner: Float = 0, browH: Float = 0
        var bridgeWidth: Float = 0, arch: Float = 0, density: Float = 0
        /// the eyes: how far apart, how long the slit, how far open, outer corner up or down, how deep, how heavy the lid
        var eyeGap: Float = 0, eyeSize: Float = 0, eyeOpen: Float = 0, eyeTilt: Float = 0, eyeDeep: Float = 0, lidTop: Float = 0
        var ears: Float = 0, earSize: Float = 0, neck: Float = 0, sag: Float = 0
        /// which way this face is not the same on both sides
        var askew: Float = 0, jawTilt: Float = 0, browTilt: Float = 0, smileTilt: Float = 0, earTilt: Float = 0
        /// all that tells two faces apart, by how much it shows
        var all: [Float] {
            [
                skullW * 0.5, skullH * 0.4, wide, jaw, chinW * 0.6, fore * 0.8, mid * 0.7, long, brow * 0.7, bones * 0.6, chinOut * 0.6,
                cheek, noseW, noseL * 0.8, noseOut * 0.7, bridge * 0.6, hump * 0.6, tip * 0.8, lipUp * 0.7, lipLow * 0.7, mouthW * 0.8,
                browH * 0.5, eyeGap * 0.7, eyeSize, eyeOpen * 0.8, eyeTilt * 0.8, eyeDeep * 0.6, lidTop * 0.7, ears * 0.5, earSize * 0.4
            ]
        }
        /// a trait added to a face
        mutating func add(_ k: WritableKeyPath<Form, Float>, _ v: Float) { self[keyPath: k] += v }
    }
    /// where an eyeball lies compared with the scan, how much longer and higher the slit between the lids is, and how far it is turned
    func eye(_ sd: Float) -> (at: V3, wide: Float, high: Float, turn: Float) {
        let f = form, z = V3(0, -0.04, -0.07), c = V3(sd * (female ? 0.030 : 0.032), 0, 0)
        var at = V3(sd * (f.eyeGap * 0.0021 + (female ? 0.0004 : 0)), sd * f.browTilt * 0.0005, -f.eyeDeep * 0.0021)
        at += (c + at - z) * (headSize - 1)
        return (
            at, (streetFace ? (female ? 1.15 : 1.07) : (female ? 1.12 : 1.08)) + f.eyeSize * (streetFace ? 0.045 : 0.070),
            (female ? 1.04 : 1.02) + f.eyeOpen * 0.10 + f.eyeSize * 0.03,
            sd * (f.eyeTilt * 0.075 + (female ? 0.020 : 0))
        )
    }
    /// how far the ear stands from the middle of the head, for what hangs on it
    var earX: Float { ((female ? 0.0755 : 0.0785) + (female ? -0.0055 : -0.0030) + form.skullW * 0.0026 + form.wide * 0.0020) * headSize }
}

/// The carving of one head: every point of a scanned head goes through `shape`. All places are measured from the middle between the eyes, x to the person's left, y up, z forward.
struct Clay {
    let f: Persona.Form, w: Persona, woman: Bool, nose: V3, base: V3, mouth: V3, chin: V3, brow: V3, eyeX: Float, R: Float,
        eyes: [(at: V3, wide: Float, high: Float, turn: Float)], ear: V3
    private var earTo: V3
    private let rise, compression, out: Float
    private var shorter: Float = 0, rootDrop: Float = 0, lengthen: Float = 0, recess: Float = 0, project: Float = 0
    /// where nose, mouth and chin of this head are, found by their place in the common picture; `m` the maps of all scans of that sex
    init(_ w: Persona, _ own: [V3], _ m: [[V3]], _ eyeX: Float, _ R: Float) {
        self.w = w
        var form = w.form
        if w.streetFace {
            // The scan already contributes most of the profile.
            form.noseL *= 0.55
            form.noseW *= 0.62
            form.noseOut *= 0.52
            form.tip *= 0.55
            form.bridge *= 0.58
            form.hump *= 0.62
            form.brow *= 0.46
            form.browH *= 0.62
            form.mid *= 0.52
            if w.female {
                form.wide *= 0.78
                form.skullH *= 0.68
                form.fore *= 0.70
                form.skullW *= 0.80
            }
        }
        f = form
        woman = w.female
        self.eyeX = eyeX
        self.R = R
        eyes = [w.eye(1), w.eye(-1)]
        func at(_ u: V2) -> V3 {
            guard let a = Cast.sample(own, u) else { return .zero }
            var p = a
            for (j, q) in m.enumerated() where w.mixed[j] != 0 { if let b = Cast.sample(q, u) { p += (b - a) * w.mixed[j] } }
            return p
        }
        nose = (0..<5).map { at(V2(0.5, 0.325 + 0.01 * Float($0))) }.max { $0.z < $1.z }! * V3(0, 1, 1)
        base = at(V2(0.5, 0.372)) * V3(0, 1, 1)
        mouth = at(V2(0.5, 0.4075)) * V3(0, 1, 1)
        chin = at(V2(0.5, 0.470)) * V3(0, 1, 1)
        brow = at(V2(0.425, 0.250))
        ear = V3(woman ? 0.076 : 0.079, -0.010, woman ? -0.082 : -0.092)
        earTo = ear
        var lift = f.tip * 0.0036 - f.noseL * 0.0034 - f.sag * 0.0018
        if nose.y + lift - base.y > 0.014 { lift -= woman ? 0.0026 : 0.0032 }
        rise = clampf(lift, -0.005, 0.003)
        out = clampf(f.noseOut * 0.0042 + f.noseL * 0.0012, -0.003, 0.0045)
        compression = 0.10 + 0.18 * smooth(0.010, 0.017, nose.y - base.y + rise)
        // The mixed scans start with different bridge heights and lip projections.
        let foot = shape(base), lip = shape(at(V2(0.5, 0.390))), peak = shape(at(V2(0.5, 0.341)))
        rootDrop = (woman ? 0.007 : 0.005) * smooth(-0.042, -0.046, foot.y)
        shorter = clampf((-foot.y - 0.047) * 0.65, 0, 0.006)
        recess = clampf(0.0028 - (lip.z - foot.z), 0, 0.004)
        if w.streetFace {
            // Leave space between a raised tip and a thin or receding upper lip.
            let shortfall = (woman ? 0.0037 : 0.0033) - (lip.z - foot.z + recess)
            recess += clampf(shortfall, 0, 0.0015)
            rootDrop += clampf(-foot.y - rootDrop - 0.043, -0.002, 0.002)
        }
        let depth = peak.z - foot.z + recess
        project = clampf(depth, w.streetFace ? 0.0156 : 0.0146, 0.0170) - depth
        // At the chin the scan mix fades back to the head.
        let uv = V2(0.5, woman ? 0.472 : 0.50)
        let jaw = shape(mix3(at(uv), Cast.sample(own, uv) ?? chin, smooth(0.70, 1, (uv.y - 0.32) / 0.178)))
        // Only extend a short lower third. Allow a millimetre for the coarse map.
        let deficit = jaw.y - 2 * shape(base).y
        if deficit > 0.001 { lengthen = min(deficit, woman ? 0.007 : 0.004) }
        let d = bend(ear)
        earTo = ear + d
    }
    /// how far bone and flesh move a point, eyes and ears left out
    private func bend(_ p: V3) -> V3 {
        let s: Float = p.x >= 0 ? 1 : -1, ax: Float = abs(p.x), y = p.y, z = p.z, q = V3(ax, y, z), old: Float = f.sag,
            fat: Float = max(w.girth, 0), thin: Float = min(w.girth, 0), F: Float = woman ? 1 : 0, M: Float = 1 - F
        let front = smooth(-0.115, -0.045, z), hold = smooth(-0.185, -0.128, y), rear = smooth(-0.02, -0.10, z),
            uneven: Float = 1 + s * f.jawTilt * 0.10
        var X: Float = 0, Y: Float = 0, Z: Float = 0
        func g(_ cx: Float, _ cy: Float, _ cz: Float, _ rx: Float, _ ry: Float, _ rz: Float) -> Float {
            let d = (q - V3(cx, cy, cz)) / V3(rx, ry, rz)
            return exp(-simd_dot(d, d))
        }
        func bell(_ c: Float, _ r: Float) -> Float {
            let d = (y - c) / r
            return exp(-d * d)
        }
        let lips = g(0, mouth.y, mouth.z, 0.030, 0.0125, 0.020),
            full: Float = (y > mouth.y ? f.lipUp - old * 0.55 : f.lipLow - old * 0.40) + 0.35 * F
        // Blend depth across the seam and taper it towards the corners.
        var fullness = full
        if w.streetFace {
            let t = smooth(-0.003, 0.003, y - mouth.y)
            fullness = mix(f.lipLow - old * 0.40, f.lipUp - old * 0.55, t) + 0.35 * F
            fullness *= mix(1, 0.62, smooth(0.008, 0.022, ax))
        }
        let down1: Float = f.mid * 0.0036 + 0.0005 * F - shorter
        let lower = w.streetFace ? smooth(0.012, -0.026, y) * smooth(-0.154, -0.113, y) * front : 0
        let nasal = smooth(0.033, 0.009, ax) * smooth(mouth.y + 0.002, base.y + 0.002, y)
        let blend = lower * (1 - nasal)
        var lowerFace = V3.zero
        if blend > 0 {
            // Scale about the midline. A fixed offset on either side pinches the chin.
            let cheek = bell(-0.033, 0.039)
            let jaw = bell(-0.076, 0.034)
            let point = bell(-0.098, 0.030) * smooth(-0.062, 0.005, z)
            let mass = w.girth * 0.40 + f.cheek * 0.45
            var breadth = (-0.053 + f.wide * 0.046) * cheek
            breadth += (-0.032 + f.jaw * 0.044) * jaw
            breadth += (f.chinW * 0.045 + 0.035) * point
            breadth += mass * 0.057 * bell(-0.050, 0.033)
            let oral = g(0, mouth.y, mouth.z - 0.005, 0.034, 0.026, 0.034)
            breadth += ((woman ? 0.115 : 0.038) + f.mouthW * 0.060) * oral
            var down = down1 * smooth(-0.004, base.y, y)
            down += (f.long * 0.0030 + lengthen + 0.0015 * F) * smooth(base.y, -0.105, y)
            down += (fat * 0.002 + old * 0.001) * jaw
            var depth = (f.bones * 0.0015 + 0.001 * F) * g(0.044, -0.027, 0, 0.029, 0.026, 0.040)
            depth += mass * 0.0032 * g(0.041, -0.051, 0, 0.029, 0.030, 0.044)
            depth += f.chinOut * 0.0024 * g(0, -0.095, 0.018, 0.029, 0.026, 0.034)
            depth += (f.muzzle * 0.002 + fullness * 0.0012) * oral
            let high = full * 0.14 * (y - mouth.y) * lips + f.mouthY * 0.0018 * oral
            lowerFace = V3(p.x * breadth, high - down, depth)
            if blend == 1 { return lowerFace }
        }
        // heights: each stretch of the face is made longer or shorter, and all beyond it moves along
        let up1: Float = f.fore * 0.0052 - 0.0045 * F, up2: Float = f.skullH * 0.0055
        Y += up1 * smooth(0.020, 0.068, y)
        Y += up2 * smooth(0.055, 0.110, y)
        let fh = front * hold,
            down2: Float = f.long * 0.0024 + 0.0010 * F + lengthen * (woman ? 2.5 / 7 : 1.5 / 4),
            down3: Float = f.long * 0.0050 + 0.0022 * F + lengthen * (woman ? 4.5 / 7 : 2.5 / 4)
        Y -= down1 * smooth(-0.004, base.y, y) * fh
        Y -= down2 * smooth(base.y, mouth.y + 0.005, y) * fh
        Y -= down3 * smooth(mouth.y - 0.008, chin.y + 0.002, y) * fh
        // widths, level by level
        let skull: Float = f.skullW * 0.0042 - 0.0055 * F - 0.0030 * M,
            zyg: Float = f.wide * 0.0046 - 0.0064 * F - 0.0030 * M + fat * 0.002,
            gone: Float = max(-0.009, f.jaw * 0.0060 - 0.0045 * F - 0.0036 * M + fat * 0.0030 + thin * 0.002), gon = chin.y + 0.030
        var wide: Float = skull * smooth(-0.035, 0.030, y) * smooth(0.004, 0.060, ax)
        wide += zyg * bell(-0.026, 0.034) * smooth(0.020, 0.060, ax) * mix(1, 0.6, rear)
        wide += uneven * gone * bell(gon, y < gon ? 0.030 : 0.045) * smooth(0.012, 0.050, ax) * smooth(-0.105, -0.065, z)
        X += s * wide
        X +=
            s * (f.chinW * 0.0040 - 0.0022 * F) * bell(chin.y, 0.017) * smooth(0.001, 0.016, ax) * smooth(chin.z - 0.055, chin.z - 0.020, z)
        Y -= f.jaw * 0.0022 * g(0.050, gon - 0.008, -0.045, 0.018, 0.018, 0.024)
        // brow, forehead, back of the head
        Z += f.brow * 0.0034 * g(0.022, 0.017, brow.z, 0.024, 0.010, 0.020)
        Z += f.brow * 0.0014 * g(0, 0.014, brow.z, 0.016, 0.010, 0.020)
        Z -= f.slope * 0.0080 * smooth(0.024, 0.080, y) * smooth(-0.03, 0.01, z)
        let lift: Float = f.browH * 0.0028 - old * 0.0012 + s * f.browTilt * 0.0005
        Y += lift * g(0.030, 0.024, brow.z - 0.004, 0.030, 0.010, 0.022)
        Z += (z + 0.02) * f.skullL * 0.060 * rear * smooth(-0.10, -0.03, y)
        // cheekbones, cheeks, what weight and hunger do
        let bone = f.bones * g(0.047, -0.022, brow.z - 0.018, 0.018, 0.013, 0.024)
        X += s * 0.0016 * bone
        Y += 0.0004 * bone
        Z += 0.0032 * bone
        let flesh: Float = f.cheek + fat * 1.1 + thin * 1.1 - old * 0.45,
            cheek = flesh * g(0.046, mouth.y + 0.010, mouth.z - 0.028, 0.018, 0.022, 0.028)
        X += s * 0.0044 * cheek
        Z += 0.0026 * cheek
        let sunk: Float = old * 0.0022 - thin * 0.0018
        X -= s * sunk * g(0.066, 0.030, brow.z - 0.040, 0.016, 0.020, 0.026)
        // nose
        X += p.x * (f.noseW - 0.25 * F) * 0.23 * g(0, nose.y - 0.006, nose.z - 0.012, 0.024, 0.014, 0.024)
        X += p.x * f.noseW * 0.06 * g(0, -0.012, nose.z - 0.014, 0.016, 0.018, 0.018)
        let tip = g(0, nose.y, nose.z, 0.014, 0.012, 0.016),
            column = g(0, base.y + 0.005, base.z + 0.007, 0.006, 0.007, 0.010),
            wings = g(0.014, base.y + 0.005, base.z, 0.009, 0.010, 0.014),
            bridge = g(0, nose.y * 0.55, nose.z - 0.010, 0.011, 0.016, 0.014),
            foot = g(0, base.y, base.z, 0.013, 0.009, 0.011)
        // Overlapping parts follow the tip without adding their full shifts twice.
        let motion: Float = 1 - (1 - tip) * (1 - 0.6 * column) * (1 - 0.5 * wings) * (1 - 0.35 * bridge) * (1 - 0.3 * foot)
        Y += clampf(rise * motion - (y - base.y) * compression * tip, -0.005, 0.003)
        Z += clampf(out * motion + project * tip - recess * foot, -0.003, 0.0045)
        // Leave a hollow between the brow and the bridge.
        let root = g(0, -0.001, brow.z, 0.008, 0.010, 0.022)
        Z -= 0.0025 * root
        Y -= rootDrop * root
        Z += smooth(0.006, -0.015, y) * f.bridge * 0.0034 * g(0, -0.006, nose.z - 0.018, 0.0125, 0.017, 0.018)
        if f.bridgeWidth != 0 {
            X += p.x * f.bridgeWidth * 0.14 * g(0, -0.012, nose.z - 0.018, 0.013, 0.018, 0.022)
        }
        Z += f.hump * 0.0021 * g(0, nose.y * 0.45, nose.z - 0.008, 0.0105, 0.0085, 0.018)
        X += f.askew * 0.0009 * g(0, nose.y, nose.z, 0.020, 0.024, 0.026)
        Y += full * 0.24 * (y - mouth.y) * lips
        Z += fullness * 0.0017 * lips
        let broad: Float = f.mouthW * 0.115 + 0.02 * F - 0.03 * M
        X += p.x * broad * g(0, mouth.y, mouth.z - 0.004, 0.034, 0.016, 0.024)
        Y += f.mouthY * 0.0026 * g(0, mouth.y, mouth.z, 0.034, 0.018, 0.024)
        let turn: Float = f.corner * 0.0016 - old * 0.0014 + s * f.smileTilt * 0.0005
        Y += turn * g(0.025, mouth.y, mouth.z - 0.008, 0.010, 0.008, 0.016)
        Z += f.muzzle * 0.0034 * g(0, mouth.y, mouth.z, 0.032, 0.022, 0.024)
        // chin, and the flesh under it
        let far: Float = f.chinOut * 0.0048
        Z += far * g(0, chin.y, chin.z, 0.024, 0.018, 0.028)
        let double: Float = (fat * 0.95 + old * 0.40 + thin * 0.35) * g(0, chin.y - 0.014, chin.z - 0.030, 0.040, 0.020, 0.036)
        Y -= 0.0105 * double
        Z += 0.0045 * double
        let neck = smooth(-0.095, -0.135, y) * smooth(-0.24, -0.18, y), nx: Float = f.neck * 0.08 + w.girth * 0.09 - 0.015 * F,
            nz: Float = f.neck * 0.06 + w.girth * 0.08
        X += p.x * neck * nx
        // The lower edge still has to reach the original collar.
        if woman {
            let taper = smooth(-0.092, -0.115, y) * smooth(-0.166, -0.130, y)
            X -= p.x * taper * ((w.streetFace ? 0.146 : 0.130) + 0.08 * max(0, f.neck - 0.25) - 0.025 * f.jaw)
        }
        Z += (z + 0.075) * neck * nz
        if blend > 0 { return mix3(V3(X, Y, Z), lowerFace, blend) }
        return V3(X, Y, Z)
    }
    /// skin in front of an eye stays outside the ball, whatever the lids were made to be, and the ball round: otherwise its white shows through them
    func clear(_ q: V3, _ ball: Bool) -> V3 {
        let s: Float = q.x >= 0 ? 1 : -1, c = V3(eyeX * s, 0, 0) + eyes[s > 0 ? 0 : 1].at, o = q - c, r = simd_length(o),
            least: Float = R * w.headSize + 0.0013
        if ball {
            let most: Float = R * w.headSize
            return r > most && r < most * 1.3 ? c + o * (most / r) : q
        }
        if r >= least || r < R * 0.90 || o.z < R * 0.35 { return q }
        return c + o * (least / r)
    }
    // Work in the shared photograph. Heights here are millimetres before the eye clearance and lip snap.
    static func detail(_ w: Persona, _ uv: V2) -> V3 {
        let a = abs(uv.x - 0.5), v = uv.y, f = w.form
        guard a < 0.21, v > 0.235, v < 0.635 else { return .zero }
        let side: Float = uv.x > 0.5 ? 1 : -1
        func bell(_ d: Float, _ width: Float) -> Float {
            let x = d / width
            return exp(-x * x)
        }
        var d = V3.zero
        // Ease the high tips of the female scans into the bridge.
        if w.streetFace && w.female && v > 0.30 && v < 0.373 {
            let tip = smooth(0.30, 0.336, v) * smooth(0.373, 0.351, v)
            d.y -= 1.05 * tip * smooth(0.046, 0.014, a) * smooth(-1.2, -0.2, f.tip - 0.65 * f.noseL)
        }
        if v < 0.33 {
            let x = (a - 0.069) / 0.039
            let span = smooth(1.1, 0.55, abs(x))
            // Follow the arch above the moving margin, clear of the socket fan.
            let top = 0.259 + 0.009 * x * x - 0.002 * f.lidTop
            let groove = (1.14 + 0.18 * f.lidTop + 0.15 * w.age) * bell(v - top, 0.007) * smooth(0.275, 0.268, v)
            let bag = (0.22 + 1.57 * f.sag + 0.12 * f.cheek) * bell(v - 0.308 + 0.005 * x * x, 0.009)
            d.z = span * (bag * smooth(0.296, 0.302, v) * smooth(0.330, 0.322, v) - groove)
        } else if v < 0.46 {
            // The scan already hollows the nostril. Deepen only the inside of the slanted opening.
            let hole = Complexion.naris(V2(a, v))
            var cut: Float = w.female ? 3.27 : (w.head == "b03" ? 2.95 : 2.61)
            if w.streetFace { cut += w.female ? 0.45 : (w.head == "b03" ? 0.30 : 0) }
            d += V3(0, 0.94, -0.34) * ((cut + 0.12 * f.noseW) * smooth(1.11, 0.17, hole))
            let channel = bell(v - 0.38, 0.007) * smooth(0.37, 0.376, v) * smooth(0.39, 0.385, v)
            d.z += channel * (0.49 * bell(a - 0.011, 0.007) - 0.59 * bell(a, 0.008)) * (1 + 0.12 * f.lipUp)
            if !w.streetFace { d.z -= 0.85 * bell(a - 0.048, 0.010) * bell(v - 0.407, 0.009) * smooth(0.397, 0.404, v) }
            let age = w.streetFace ? smooth(smooth(38, 76, 45), smooth(38, 76, 65), w.age) : smooth(0, 0.235, w.age)
            if age > 0 {
                let t = clampf((v - 0.349) / 0.072, 0, 1)
                let x = a - (0.038 + t * (0.049 - 0.015 * t))
                let depth = (w.streetFace ? 0.55 : 2.36 + 0.28 * f.sag + 0.14 * f.cheek) * age * smooth(0, 0.26, t) * smooth(1, 0.69, t)
                d.z += depth * (0.19 * bell(x - 0.020, 0.017) - bell(x, w.streetFace ? 0.028 : 0.011))
                d.y -= f.sag * (w.streetFace ? 0.75 : 2.4) * bell(a - 0.102, 0.045) * bell(v - 0.405, 0.033) * smooth(0.46, 0.435, v)
            }
        }
        if v > 0.415 {
            let lean: Float = w.streetFace ? 0.20 : 1 - 0.39 * max(0, w.girth) - 0.23 * f.sag
            let edge = 0.493 - a * 0.23
            let jaw = smooth(0.025, 0.09, a) * smooth(0.208, 0.16, a) * smooth(0.415, 0.45, v)
            let jowl = (w.streetFace ? 0.18 : 1) * f.sag * bell(a - 0.086, 0.039) * bell(v - 0.457, 0.024) * smooth(0.415, 0.435, v)
            d.x += side * (jaw * lean * (1.95 * bell(v - edge, 0.019) - 1.15 * bell(v - edge - 0.034, 0.021)) + 1.45 * jowl)
            d.y -= 2.85 * jowl
            let hollow = lean * bell(v - 0.552, 0.030) * bell(a, 0.085)
            d.y += 3.4 * hollow
            d.z -= 2.8 * hollow
            // The paired muscles converge towards the breastbone. Fade before the collar weld.
            let neck = smooth(0.49, 0.55, v) * smooth(0.635, 0.593, v)
            let cord = neck * (1.9 + 0.21 * f.neck) * bell(a - 0.151 + (v - 0.525) * 0.86, 0.032) * smooth(0.21, 0.17, a)
            d.x += side * cord * 0.68 * smooth(0, 0.06, a)
            d.z += 0.73 * cord
            if !w.female { d.z += neck * (2.75 - w.girth) * bell(a, 0.045) * bell(v - 0.586, 0.019) }
        }
        return d
    }
    // Average displacements in the scan's frame, never the surface itself.
    // Quadratic splines span 37.5 mm and keep a continuous tangent across cells.
    func fair(_ b: Cast.Base, _ p: inout [V3], _ eye: V3) {
        let n = 20
        var grid = [V4](repeating: .zero, count: n * n * n)
        var points: [Int] = []
        func basis(_ x: Float) -> V3 {
            V3(0.5 * (0.5 - x) * (0.5 - x), 0.75 - x * x, 0.5 * (0.5 + x) * (0.5 + x))
        }
        func sample(_ i: Int, _ deposit: Bool) -> V3 {
            let u = (b.p[i] - eye) * 80 + V3(10, 13, 11)
            let c = u.rounded(.toNearestOrAwayFromZero), d = u - c
            let sx = basis(d.x), sy = basis(d.y), sz = basis(d.z)
            let start = Int(c.x) - 1 + n * (Int(c.y) - 1 + n * (Int(c.z) - 1))
            let delta = V4(p[i] - b.p[i], 1)
            var result = V4.zero
            for z in 0...2 {
                for y in 0...2 {
                    let index = start + n * (y + n * z)
                    let weight = sz[z] * sy[y]
                    for x in 0...2 {
                        if deposit { grid[index + x] += delta * (sx[x] * weight) } else { result += grid[index + x] * (sx[x] * weight) }
                    }
                }
            }
            return V3(result.x, result.y, result.z) / max(0.000001, result.w)
        }
        for i in p.indices where b.role[i] == 1 {
            let q = b.p[i] - eye
            guard abs(q.x) < 0.094, q.y < 0.030, q.y > -0.14, q.z > -0.110, q.z < 0.080, b.uv[i].y < 0.60 else { continue }
            points.append(i)
            _ = sample(i, true)
        }
        for i in points {
            let u = b.uv[i], a = abs(u.x - 0.5)
            let nose = smooth(0.018, 0.060, a)
            let mouth = smooth(0.044, 0.076, a)
            let side = mix(nose, mouth, smooth(0.361, 0.392, u.y))
            let blend = max(side, smooth(0.416, 0.440, u.y)) * smooth(0.293, 0.331, u.y)
            let amount = blend * smooth(0.559, 0.490, u.y) * smooth(0.23, 0.163, a)
            if amount > 0 { p[i] = mix3(p[i], b.p[i] + sample(i, false), amount) }
        }
    }

    func shape(_ q: V3, _ uv: V2 = .zero) -> V3 {
        var p = q
        let s: Float = p.x >= 0 ? 1 : -1
        var d = bend(p)
        let pole = V3(0, -0.04, -0.07)
        // an ear keeps its form: it is moved with the head, grows and stands off as a whole
        let e = V3(ear.x * s, ear.y, ear.z), k = smooth(1.75, 1.0, simd_length((p - e) / V3(0.019, 0.036, 0.026)))
        if k > 0 {
            let r = p - e, grow: Float = f.earSize * 0.13 + f.sag * 0.06 - (woman ? 0.04 : 0)
            var t = V3((earTo.x - ear.x) * s, earTo.y - ear.y, earTo.z - ear.z) + r * grow
            t.y += s * f.earTilt * 0.0015
            t.x += s * f.ears * 0.0060 * smooth(-0.002, -0.022, r.z)
            d += (t - d) * k
        }
        // so does the eye: the ball is only moved; the lids slide on it to another length, height and slant
        let E = eyes[s > 0 ? 0 : 1], c = V3(eyeX * s, 0, 0), o = p - c, r = simd_length(o), h = 1 - smooth(R + 0.0050, R + 0.0230, r)
        if h > 0, r > 1e-5 {
            var u = o
            if r > R * 0.985 && o.z > -0.004 {
                let co = cos(E.turn), si = sin(E.turn), v = V3((o.x * co - o.y * si) * E.wide, (o.x * si + o.y * co) * E.high, o.z)
                // Ease in the slant or a small eye can fold at its inner corner.
                u = mix3(o, v * (r / simd_length(v)), smooth(R * 0.985, R + 0.0005, r))
            }
            let shift: V3 = (E.at - (c - pole) * (w.headSize - 1)) / w.headSize
            let to = c + u + shift
            d += (to - p - d) * h
        }
        p += d
        if w.headSize != 1 {
            let f = smooth(-0.19, -0.07, p.y)
            p = pole + (p - pole) * (1 + (w.headSize - 1) * f)
        }
        return p + Self.detail(w, uv) * 0.001
    }
}

extension Cast {
    /// the scanned heads in numbers, in millimetres from the middle between the eyes; for designing new ones
    func measure() {
        for n in Cast.all {
            let b = base(n, 0), k = skel(n), l = k.pos[k.at("LEye")], e = V3(0, l.y, l.z), face = UInt8(Kind.face.rawValue << 4)
            var mid: [Int: (V3, Float)] = [:], wide: [Int: Float] = [:], ear = V3(0, 0, 0), top: Float = 0, back: Float = 0,
                lid: (Float, Float, Float, Float) = (9, -9, 9, -9)
            for t in 0..<(b.tri.count / 3) where b.code[t] == face {
                for j in 0..<3 {
                    let i = Int(b.tri[t * 3 + j]), p = b.p[i] - e, u = b.uv[i], a = abs(u.x - 0.5)
                    top = max(top, p.y)
                    if p.y > -0.02 { back = min(back, p.z) }
                    if a < 0.012, u.y < 0.60 {
                        let q = Int(u.y * 50 + 0.5), d = a + abs(u.y - Float(q) / 50) * 2
                        if mid[q] == nil || mid[q]!.1 > d { mid[q] = (p, d) }
                    }
                    let atEar = simd_length(V2(a - 0.262, u.y - 0.360) / V2(0.046, 0.066)) < 1
                    if atEar {
                        if p.x > ear.x { ear = p }
                    } else if p.z > -0.095 {
                        let q = Int((p.y * 100).rounded())
                        wide[q] = max(wide[q] ?? 0, p.x)
                    }
                    if p.x > 0.012, p.x < 0.056, abs(p.y) < 0.012, a > 0.03, a < 0.12, abs(u.y - 0.2885) < 0.016 {
                        lid.0 = min(lid.0, p.x)
                        lid.1 = max(lid.1, p.x)
                    }
                }
            }
            func f(_ x: Float) -> String { String(format: "%.0f", x * 1000) }
            var m = "", w = ""
            for q in mid.keys.sorted() { m += String(format: ".%02d:", q * 2) + f(mid[q]!.0.y) + "," + f(mid[q]!.0.z) + " " }
            for q in wide.keys.sorted() where q > -20 { w += "\(q * 10):" + f(wide[q]!) + " " }
            print("\(n) eye", f(l.x), "top", f(top), "back", f(back), "ear", f(ear.x), f(ear.y), f(ear.z))
            print("  middle v:y,z", m)
            print("  half width y:x", w)
        }
    }
}

import Foundation
import simd

/// The people of this street: forty-eight invented passers-by and the named characters, each with a face, a build, an age and a wardrobe of their own.
enum Crowd {
    private static let navy = V3(0.020, 0.024, 0.038), black = V3(0.013, 0.013, 0.015), coal = V3(0.045, 0.047, 0.053),
        grey = V3(0.20, 0.205, 0.21), pale = V3(0.42, 0.42, 0.42), white = V3(0.70, 0.69, 0.66), cream = V3(0.560, 0.510, 0.420),
        camel = V3(0.245, 0.178, 0.115), beige = V3(0.400, 0.345, 0.268), khaki = V3(0.150, 0.134, 0.092), olive = V3(0.072, 0.076, 0.049),
        forest = V3(0.029, 0.049, 0.038), wine = V3(0.082, 0.021, 0.027), red = V3(0.130, 0.030, 0.028), rust = V3(0.165, 0.080, 0.050),
        pink = V3(0.400, 0.300, 0.285), lilac = V3(0.225, 0.208, 0.240), sky = V3(0.330, 0.385, 0.450), jean = V3(0.058, 0.073, 0.098),
        bleached = V3(0.225, 0.268, 0.318), teal = V3(0.040, 0.066, 0.072), brown = V3(0.080, 0.050, 0.034), tan = V3(0.185, 0.112, 0.066),
        trainer = V3(0.50, 0.49, 0.465)
    /// a set of clothes: which body, colours of its own cloth, what is worn on top. `bare`: no tights
    private struct Fit {
        var body: String, top: V3, sleeve: V3? = nil, legs: V3, shoes: V3, under = V3(0.62, 0.61, 0.58), belt = V3(0.040, 0.026, 0.018),
            pattern = 0, second = V3(0.6, 0.6, 0.6), on: [Wear] = [], ages: ClosedRange<Float> = 18...60, bare = false
    }
    private static func w(
        _ k: Wear.Kind, _ c: V3, _ weave: Int = 0, len: Float = 0.5, open: Float = 0, _ c2: V3 = V3(0.5, 0.5, 0.5), soil: Int = 0
    ) -> Wear { Wear(kind: k, col: c, weave: weave, len: len, open: open, col2: c2, soil: soil) }
    private static let women: [Fit] = [
        Fit(body: "f05", top: camel, legs: bleached, shoes: black, on: [w(.tote, brown, 5)], ages: 28...50),
        Fit(
            body: "f08", top: white, legs: jean, shoes: trainer, pattern: 8, second: navy,
            on: [w(.cross, tan, 5), w(.shades, V3(0.050, 0.026, 0.012), len: 0.6, open: 3, V3(0.030, 0.016, 0.009))], ages: 20...38),
        Fit(
            body: "f11", top: cream, legs: black, shoes: tan, second: cream,
            on: [w(.skirt, forest, 13, len: 0.80, open: 0.5), w(.tote, cream, 10, open: 1)], ages: 24...45, bare: true),
        Fit(
            body: "f05", top: coal, legs: black, shoes: black,
            on: [w(.coat, beige, 1, len: 0.75, open: 0.35), w(.scarf, pale, 0, open: 0.5)], ages: 35...62),
        Fit(
            body: "f14", top: lilac, legs: grey, shoes: brown, on: [w(.glasses, V3(0.10, 0.03, 0.02), len: 0.4), w(.cross, black, 5)],
            ages: 66...80),
        Fit(body: "f08", top: white, legs: black, shoes: trainer, on: [w(.jacket, jean, 1, len: 0.35, open: 0.5)], ages: 18...32),
        Fit(body: "f11", top: wine, legs: black, shoes: black, on: [w(.cross, brown, 5)], ages: 26...50),
        Fit(body: "f14", top: cream, legs: navy, shoes: brown, on: [w(.tote, camel, 5)], ages: 48...70),
        Fit(
            body: "f08", top: black, legs: black, shoes: black,
            on: [
                w(.jacket, V3(0.018, 0.016, 0.016), 5, len: 0.25, open: 0.5), w(.shades, black, len: 0.9, open: 2, V3(0.012, 0.012, 0.014))
            ], ages: 22...40),
        Fit(
            body: "f11", top: black, legs: black, shoes: black,
            on: [w(.skirt, rust, 9, len: 0.62, open: 0.3), w(.glasses, black, len: 0.9)], ages: 30...55),
        Fit(body: "f08", top: rust, legs: bleached, shoes: trainer, on: [w(.phones, white), w(.pack, forest, 4)], ages: 18...26),
        Fit(body: "f05", top: navy, legs: white, shoes: tan, under: sky, on: [w(.tote, white, 10, open: 1)], ages: 30...58),
        Fit(body: "f14", top: forest, legs: jean, shoes: black, ages: 25...45),
        Fit(
            body: "f08", top: pale, legs: jean, shoes: trainer,
            on: [w(.knit, V3(0.17, 0.175, 0.18), 10, len: 0.9), w(.hood, V3(0.17, 0.175, 0.18), 10), w(.pack, navy, 4)], ages: 18...27),
        Fit(body: "f11", top: navy, legs: coal, shoes: brown, on: [w(.coat, camel, 0, len: 0.6, open: 0.45)], ages: 30...60),
        Fit(
            body: "f05", top: black, legs: black, shoes: black,
            on: [w(.coat, V3(0.030, 0.032, 0.040), 8, len: 0.85), w(.scarf, red, 0, open: 0)], ages: 40...68),
        Fit(
            body: "f11", top: white, legs: black, shoes: tan,
            on: [
                w(.skirt, bleached, 1, len: 0.32), w(.shades, V3(0.16, 0.030, 0.022), len: 0.8, open: 0, V3(0.026, 0.017, 0.014)),
                w(.cross, white, 5)
            ], ages: 20...34, bare: true),
        Fit(
            body: "f14", top: grey, legs: black, shoes: black, on: [w(.puffer, navy, 4, len: 0.35), w(.scarf, cream, 3, open: 0)],
            ages: 30...62),
        Fit(
            body: "f08", top: sky, legs: black, shoes: trainer, on: [w(.jacket, olive, 4, len: 0.35, open: 0.45), w(.cap, black, 1)],
            ages: 19...33),
        Fit(
            body: "f05", top: white, legs: beige, shoes: tan, under: pink,
            on: [w(.shades, V3(0.060, 0.032, 0.016), len: 0.5, open: 2, V3(0.024, 0.017, 0.012)), w(.cross, camel, 5, open: 1)],
            ages: 32...56),
        Fit(body: "f14", top: rust, legs: coal, shoes: brown, on: [w(.beret, wine, 0), w(.glasses, tan, len: 1)], ages: 45...72),
        Fit(
            body: "f11", top: black, legs: black, shoes: black, second: white,
            on: [w(.skirt, black, 12, len: 0.7, open: 0.7), w(.tote, wine, 5)], ages: 24...50, bare: true),
        Fit(
            body: "f08", top: forest, legs: beige, shoes: trainer,
            on: [w(.knit, cream, 3, len: 0.7, open: 0.5), w(.glasses, V3(0.35, 0.22, 0.08), 1, len: 1)], ages: 24...46),
        Fit(body: "f05", top: wine, legs: jean, shoes: black, under: cream, on: [w(.pack, camel, 5)], ages: 22...44)
    ]
    private static let men: [Fit] = [
        Fit(
            body: "m08", top: white, legs: navy, shoes: trainer,
            on: [w(.shades, V3(0.30, 0.24, 0.13), len: 0.4, open: 1, V3(0.013, 0.020, 0.015))], ages: 22...45),
        Fit(body: "b03", top: navy, legs: navy, shoes: black, under: white, belt: wine, ages: 28...58),
        Fit(body: "m14", top: sky, legs: beige, shoes: tan, on: [w(.glasses, black, len: 0.4)], ages: 45...72),
        Fit(body: "m08", top: grey, legs: black, shoes: trainer, on: [w(.jacket, jean, 1, len: 0.45, open: 0.5)], ages: 19...36),
        Fit(body: "m05", top: khaki, sleeve: cream, legs: brown, shoes: brown, on: [w(.cap, coal, 0)], ages: 62...80),
        Fit(
            body: "m08", top: black, legs: jean, shoes: black, on: [w(.jacket, V3(0.020, 0.018, 0.017), 5, len: 0.35, open: 0.4)],
            ages: 24...50),
        Fit(
            body: "m14", top: white, legs: coal, shoes: black,
            on: [w(.coat, V3(0.050, 0.052, 0.058), 8, len: 0.62, open: 0.4), w(.scarf, V3(0.10, 0.105, 0.12), 0, open: 0.5)],
            ages: 34...66),
        Fit(
            body: "m08", top: pale, legs: coal, shoes: trainer,
            on: [w(.knit, V3(0.15, 0.155, 0.16), 10, len: 0.9), w(.hood, V3(0.15, 0.155, 0.16), 10), w(.pack, black, 4)], ages: 18...28),
        Fit(body: "m14", top: wine, legs: khaki, shoes: brown, on: [w(.knit, wine, 2, len: 0.5)], ages: 40...70),
        Fit(
            body: "m08", top: white, legs: jean, shoes: trainer, second: navy, on: [w(.knit, white, 7, len: 0.4), w(.tote, cream, 10)],
            ages: 20...38),
        Fit(body: "b03", top: coal, legs: coal, shoes: brown, under: sky, belt: navy, on: [w(.cross, brown, 5)], ages: 26...50),
        Fit(body: "m05", top: navy, sleeve: grey, legs: jean, shoes: brown, ages: 48...68),
        Fit(
            body: "m08", top: olive, legs: black, shoes: trainer,
            on: [w(.jacket, V3(0.030, 0.036, 0.026), 4, len: 0.40, open: 0.45), w(.phones, black)], ages: 18...30),
        Fit(
            body: "m14", top: white, legs: navy, shoes: tan,
            on: [w(.jacket, V3(0.094, 0.066, 0.045), 9, len: 0.75, open: 0.5), w(.glasses, V3(0.09, 0.04, 0.02), len: 0.9)], ages: 38...68),
        Fit(body: "m08", top: rust, legs: beige, shoes: brown, pattern: 7, second: cream, ages: 25...52),
        Fit(body: "m14", top: black, legs: black, shoes: black, on: [w(.puffer, black, 4, len: 0.3), w(.beanie, coal, 2)], ages: 22...48),
        Fit(
            body: "b03", top: V3(0.40, 0.33, 0.24), legs: V3(0.40, 0.33, 0.24), shoes: tan, under: white, belt: forest,
            on: [w(.shades, V3(0.046, 0.025, 0.013), len: 0.6, open: 0, V3(0.013, 0.013, 0.014))], ages: 35...65),
        Fit(
            body: "m08", top: navy, legs: grey, shoes: trainer, on: [w(.knit, navy, 3, len: 0.5), w(.glasses, black, len: 0.7)],
            ages: 24...50),
        Fit(
            body: "m05", top: black, sleeve: wine, legs: black, shoes: black, on: [w(.beanie, forest, 2), w(.pack, coal, 4)], ages: 24...44),
        Fit(
            body: "m14", top: grey, legs: jean, shoes: brown,
            on: [w(.jacket, teal, 4, len: 0.7), w(.hood, teal, 4, V3(0.03, 0.075, 0.08))], ages: 30...62),
        Fit(body: "m08", top: sky, legs: beige, shoes: tan, on: [w(.cross, olive, 10)], ages: 20...42),
        Fit(
            body: "b03", top: grey, legs: coal, shoes: black, under: white, belt: black, on: [w(.coat, camel, 0, len: 0.6, open: 0.5)],
            ages: 42...70),
        Fit(
            body: "m08", top: white, legs: khaki, shoes: trainer,
            on: [w(.knit, camel, 2, len: 0.7, open: 0.5), w(.tote, brown, 5, open: 1)], ages: 24...48),
        Fit(body: "m14", top: bleached, legs: coal, shoes: black, on: [w(.beret, navy, 0), w(.scarf, wine, 3, open: 0)], ages: 58...80)
    ]
    /// 0 very fair, 1 fair, 2 olive, 3 tan, 4 brown, 5 dark, 6 very dark, 7 light golden
    private static let tones: [(skin: V3, contrast: Float)] = [
        (V3(0.590, 0.405, 0.322), 1), (V3(0.545, 0.350, 0.264), 1), (V3(0.480, 0.300, 0.212), 1), (V3(0.375, 0.222, 0.146), 1),
        (V3(0.255, 0.142, 0.090), 0.95), (V3(0.162, 0.087, 0.056), 0.88), (V3(0.112, 0.059, 0.039), 0.82), (V3(0.560, 0.378, 0.270), 1)
    ]
    private static let toneF = [1, 5, 0, 1, 0, 3, 2, 1, 7, 0, 6, 2, 4, 3, 5, 1, 0, 7, 2, 1, 5, 0, 1, 3],
        toneM = [3, 1, 0, 5, 2, 1, 7, 6, 1, 0, 4, 2, 5, 1, 3, 1, 0, 7, 5, 1, 2, 1, 6, 0]
    private static let inks: [V3] = [
        V3(0.011, 0.009, 0.008), V3(0.028, 0.017, 0.011), V3(0.062, 0.034, 0.019), V3(0.125, 0.074, 0.039), V3(0.30, 0.195, 0.095),
        V3(0.150, 0.064, 0.027)
    ]
    private static let eyes: [V3] = [
        V3(0.055, 0.028, 0.014), V3(0.115, 0.058, 0.024), V3(0.145, 0.110, 0.045), V3(0.085, 0.125, 0.070), V3(0.095, 0.155, 0.210),
        V3(0.150, 0.175, 0.185)
    ]

    /// what a face can be like, in the words one would use for somebody
    private static let traits: [String: [(WritableKeyPath<Persona.Form, Float>, Float)]] = [
        "oval": [(\.jaw, -0.25), (\.wide, -0.15)],
        "round": [(\.wide, 0.75), (\.long, -0.95), (\.cheek, 1.0), (\.jaw, 0.25), (\.chinW, 0.3), (\.fore, -0.2)],
        "long": [(\.long, 1.15), (\.mid, 0.75), (\.wide, -0.75), (\.jaw, -0.45), (\.fore, 0.35), (\.skullW, -0.6)],
        "square": [(\.jaw, 1.3), (\.chinW, 1.2), (\.skullW, 0.4), (\.long, 0.1)],
        "heart": [(\.jaw, -1.1), (\.chinW, -1.0), (\.skullW, 0.7), (\.wide, 0.35), (\.bones, 0.4)],
        "diamond": [(\.bones, 1.1), (\.wide, 0.75), (\.skullW, -0.8), (\.jaw, -0.75), (\.chinW, -0.5), (\.cheek, -0.6)],
        "pear": [(\.jaw, 1.15), (\.cheek, 0.85), (\.skullW, -0.9), (\.wide, 0.1), (\.long, -0.1)],
        "gaunt": [(\.cheek, -1.35), (\.bones, 0.9), (\.skullW, -0.4), (\.jaw, -0.2), (\.long, 0.5)],
        "broad": [(\.wide, 0.95), (\.jaw, 0.8), (\.skullW, 0.8), (\.long, 0.15), (\.chinW, 0.5)],
        "aquiline": [(\.hump, 1.3), (\.bridge, 0.8), (\.noseL, 0.6), (\.noseOut, 0.4), (\.tip, -0.4)],
        "snub": [(\.tip, 1.3), (\.noseL, -0.9), (\.mid, -0.4), (\.bridge, -0.7), (\.hump, -0.8)],
        "bulb": [(\.noseW, 0.9), (\.noseOut, 0.5), (\.tip, 0.3)], "flat": [(\.bridge, -1.0), (\.noseW, 0.8), (\.noseOut, -0.8)],
        "narrow": [(\.noseW, -1.0), (\.bridge, 0.5)],
        "big": [(\.noseL, 0.8), (\.noseOut, 1.2), (\.noseW, 0.6), (\.bridge, 0.8), (\.mid, 0.5)],
        "droop": [(\.tip, -1.2), (\.noseL, 0.9), (\.noseOut, 0.3)],
        "button": [(\.noseL, -0.8), (\.noseOut, -0.6), (\.noseW, -0.4), (\.mid, -0.4)],
        "bigeyed": [(\.eyeSize, 1.1), (\.eyeOpen, 0.9), (\.eyeDeep, -0.4)], "smalleyed": [(\.eyeSize, -1.1), (\.eyeOpen, -0.5)],
        "hooded": [(\.lidTop, -1.1), (\.eyeOpen, -0.7), (\.browH, -0.9)], "deep": [(\.eyeDeep, 1.2), (\.brow, 0.9)],
        "almond": [(\.eyeTilt, 1.0), (\.eyeSize, 0.5), (\.eyeOpen, -0.2)], "down": [(\.eyeTilt, -1.2), (\.lidTop, -0.3)],
        "wideset": [(\.eyeGap, 1.2)], "close": [(\.eyeGap, -1.2)],
        "full": [(\.lipUp, 0.9), (\.lipLow, 0.9)], "thin": [(\.lipUp, -1.1), (\.lipLow, -0.7)], "pout": [(\.lipLow, 1.2), (\.lipUp, 0.2)],
        "wide": [(\.mouthW, 1.2)], "small": [(\.mouthW, -1.2)], "smiling": [(\.corner, 1.0)], "weak": [(\.chinOut, -1.2), (\.long, -0.3)],
        "strong": [(\.chinOut, 1.0), (\.long, 0.4)], "ridge": [(\.brow, 1.3), (\.slope, 0.9), (\.browH, -0.5)], "high": [(\.fore, 1.1)],
        "low": [(\.fore, -1.1)], "arched": [(\.browH, 1.2)], "outears": [(\.ears, 1.3), (\.earSize, 0.3)],
        "bigears": [(\.earSize, 1.2), (\.ears, 0.5)]
    ]
    private static let facesF = [
        "oval aquiline strong thin", "heart flat full bigeyed outears", "round snub wideset bigeyed smiling", "long big hooded deep",
        "gaunt droop thin down bigears", "diamond aquiline almond full", "square bulb close wide", "pear snub down thin hooded",
        "round flat almond small", "long narrow high small weak", "oval flat full almond high", "broad bulb close strong",
        "long aquiline bigeyed full", "heart button bigeyed pout", "diamond big wide deep", "square droop hooded low",
        "heart snub small wideset", "broad flat hooded thin", "long narrow aquiline close down", "pear bulb bigeyed wide smiling",
        "round flat hooded full", "gaunt narrow strong deep pout", "oval snub wide outears arched", "square big bigeyed full"
    ]
    private static let facesM = [
        "long big close wide", "square narrow strong", "round bulb hooded weak", "oval flat full bigeyed outears",
        "gaunt droop deep bigears thin", "heart narrow wideset small", "broad flat hooded", "diamond flat full almond",
        "pear big ridge wide", "long snub weak outears", "broad aquiline full strong", "square aquiline deep thin",
        "round flat full smalleyed", "long droop down low", "diamond aquiline deep strong", "oval bulb bigeyed pout",
        "pear aquiline smalleyed hooded weak", "square flat almond thin", "heart bulb wide hooded", "broad snub ridge small",
        "gaunt aquiline bigeyed full outears", "round narrow down thin smiling", "long flat strong full", "gaunt big hooded droop bigears"
    ]
    private static let features: [WritableKeyPath<Persona.Form, Float>] = [
        \Persona.Form.skullW, \.skullH, \.skullL, \.wide, \.jaw, \.chinW, \.fore, \.mid, \.long, \.brow, \.slope, \.bones, \.chinOut,
        \.muzzle, \.cheek, \.noseW, \.noseL, \.noseOut, \.bridge, \.hump, \.tip, \.lipUp, \.lipLow, \.mouthW, \.mouthY, \.corner,
        \.browH, \.eyeGap, \.eyeSize, \.eyeOpen, \.eyeTilt, \.eyeDeep, \.lidTop, \.ears, \.earSize
    ]

    private static func limit(_ q: inout Persona.Form, _ female: Bool) {
        if female {
            for k in [\Persona.Form.noseOut, \.noseL, \.hump, \.brow, \.chinOut] where q[keyPath: k] > 0 {
                q[keyPath: k] *= 0.55
            }
            if q.tip < 0 { q.tip *= 0.5 }
            q.brow -= 0.4
            q.slope -= 0.35
            q.browH += 0.2
            q.lipUp += 0.15
            q.lipLow += 0.15
        } else {
            q.brow += 0.2
            q.jaw += 0.15
        }
        // Keep small differences and soften traits that pile up in the same direction.
        for k in features {
            let x = q[keyPath: k], u = x / 1.15
            q[keyPath: k] = x / (1 + u * u * u * u).squareRoot().squareRoot()
        }
    }

    private static func person(_ i: Int, _ f: Fit, _ tone: Int, _ female: Bool) -> Persona {
        var r = RNG(UInt64(4000 + i * 31 + (female ? 0 : 7))), p = Persona()
        func n(_ s: Float) -> Float { (r.f() + r.f() + r.f() - 1.5) * s }
        let dark = tone == 5 || tone == 6, golden = tone == 7, age = r.r(f.ages.lowerBound, f.ages.upperBound),
            names = female ? ["f05", "f08", "f11", "f14"] : ["m05", "m08", "m14", "b03"]
        p.name = "\(female ? "f" : "m")\(i)"
        p.body = f.body
        let t = tones[tone], v = r.r(0.92, 1.08)
        p.skin = t.skin * v * V3(1, 1 + n(0.05), 1 + n(0.08))
        p.contrast = t.contrast
        p.age = smooth(38, 76, age)
        p.mood = r.r(-0.08, 0.36)
        // face
        if female {
            p.head = "f11"
            p.face = ["f05", "f08", "f14", "f11"][(i * 3 + i / 4) % 4]
            p.share = p.face == "f11" ? 0 : r.r(0.75, 1)
        } else {
            p.head = age > 56 ? ["m14", "m05"][i % 2] : (age > 40 ? ["m14", "b03", "m08", "m05"][i % 4] : ["m08", "b03"][i % 2])
            p.face = age > 45 ? names[(i * 5 + 2) % 4] : ["b03", "m08"][i % 2]
            if p.face == "m05" || p.head == "m05" && p.face != "m05" { p.share = 0.5 } else { p.share = r.r(0.4, 0.95) }
        }
        // the form follows the scan whose skin it wears, not the average of all, or everybody has the same face
        // as many draws as ever, so that bodies, hair and clothes stay who they were
        let own = names.firstIndex(of: p.head)!, main = names.firstIndex(of: p.face)!, side = (main + 1 + r.i(3)) % 4
        p.mixed[side] = r.r(-0.30, 0.40)
        if !female && age < 40 && [0, 2].contains(side) { p.mixed[side] *= 0.4 }
        p.mixed[main] = r.r(0.80, 1.05) * (female ? 1 : max(p.share, 0.5))
        p.mixed[own] = 0
        for _ in 0..<9 { _ = r.f() }
        var z = RNG(UInt64(9000 + i * 57 + (female ? 0 : 7)))
        func m(_ s: Float) -> Float { clampf((z.f() + z.f() + z.f() - 1.5) * s * 1.45, -1.25, 1.25) }
        let east = tone == 7, broad: Float = dark ? 1 : 0, eastern: Float = east ? 1 : 0, old = p.age
        var q = Persona.Form()
        // who this is: a few marked traits each, and a little chance in everything else
        let own1 = (female ? facesF : facesM)
        for t in (i < own1.count ? own1[i] : own1[(i * 7 + 3) % own1.count]).split(separator: " ") {
            for (k, v) in traits[String(t)] ?? [] { q.add(k, v) }
        }
        for k in features { q.add(k, m(0.70)) }
        q.noseW += 0.45 * broad + 0.15 * eastern
        q.bridge -= 0.55 * max(broad, eastern)
        q.noseOut -= 0.35 * max(broad, eastern)
        q.lipUp += 0.55 * broad
        q.lipLow += 0.60 * broad
        q.muzzle += 0.45 * broad
        q.bones += 0.35 * eastern
        q.lidTop -= 0.40 * eastern
        q.eyeTilt += 0.35 * eastern
        q.brow -= 0.5 * eastern
        q.noseL += old * 0.35
        q.earSize += old * 0.8
        q.eyeOpen -= old * 0.45
        q.lidTop -= old * 0.4
        q.sag = smooth(42, 78, age)
        q.neck = n(0.7)
        for _ in 0..<6 { _ = r.f() }
        q.askew = z.r(0.35, 1) * (z.chance(0.5) ? 1 : -1)
        q.jawTilt = z.r(-1, 1)
        q.browTilt = z.r(-1, 1)
        q.smileTilt = z.r(-1, 1)
        q.earTilt = z.r(-1, 1)
        limit(&q, female)
        p.form = q
        // body
        p.girth = clampf(n(1.1) + 0.10 + p.age * 0.22 - (age < 28 ? 0.2 : 0), -0.6, 1.1)
        p.bust = female ? n(0.9) + p.girth * 0.4 : 0
        p.shoulders = n(1.0) + (female ? -0.1 : 0.15) - p.age * 0.4
        p.tall = (female ? 0.985 : 1.005) * (1 + n(0.075)) - p.age * 0.02
        p.headSize = 1 + n(0.035)
        p.stoop = max(0, smooth(58, 82, age) * r.r(0.5, 1.1) + n(0.15))
        p.walk = r.i(3)
        // hair
        p.hair =
            inks[dark || tone == 7 ? 0 : (tone >= 3 ? r.i(2) : (tone == 2 ? 1 + r.i(2) : [1, 2, 3, 4, 2, 5][r.i(6)]))] * r.r(0.85, 1.2)
        p.grey = clampf(smooth(40, 70, age) * r.r(0.4, 1.3), 0, 0.97)
        if age < 38 { p.grey = 0 }
        p.iris = eyes[tone >= 3 ? r.i(2) * (dark || golden ? 0 : 1) : (tone == 2 ? 1 + r.i(2) : r.i(6))]
        let s0: [Hair.Style] =
            female
            ? (golden
                ? [.long, .bob, .tail, .long, .bun]
                : dark
                    ? [.afro, .curly, .locs, .bun, .curly, .afroShort]
                    : (age > 60
                        ? [.bob, .bun, .pixie, .bob]
                        : (tone == 3 ? [.curly, .wavy, .tail, .long] : [.wavy, .long, .bob, .tail, .pixie, .bun, .wavy, .long])))
            : (golden
                ? [.crop, .part, .quiff, .swept]
                : dark
                    ? [.afroShort, .buzz, .locs, .afroShort]
                    : (age > 52
                        ? [.sides, .part, .bald, .crop, .swept, .part]
                        : (tone == 3 ? [.curlyShort, .crop, .quiff] : [.crop, .part, .quiff, .swept, .curlyShort, .crop])))
        p.style = s0[(i * 5 + i / 3) % s0.count]
        if female {
            p.lip =
                r.chance(0.35)
                ? V4([V3(0.98, 0.52, 0.56), V3(0.86, 0.46, 0.55), V3(1.02, 0.66, 0.66)][i % 3], 0.75) : V4(V3(1.0, 0.93, 0.95), 0.5)
            p.flush = r.r(0.2, 0.6)
        } else {
            p.flush = r.r(0.15, 0.55)
            let b = r.f()
            if b < 0.30 { p.stubble = r.r(0.4, 0.9) } else if b < 0.62 { p.beard = r.r(0.35, 1.0) } else { p.stubble = r.r(0.05, 0.3) }
        }
        if p.head == "m05" || p.face == "m05" {
            p.beard = max(p.beard, 0.6)
            p.stubble = 0
            p.grey = max(p.grey, 0.4)
        }
        // clothes
        p.dye = [
            f.top, f.sleeve ?? f.top, f.bare ? p.skin * 0.92 : f.legs, f.shoes, f.under, f.top, f.body == "f11" ? f.top * 0.62 : f.belt,
            f.second
        ]
        p.outfit = f.on.map(Wear.calm)
        p.pattern = f.pattern
        p.plain = true
        if f.shoes == trainer {
            let c: [V3] = [white * 0.82, grey, cream, coal, navy, pale]
            p.outfit.append(
                w(
                    .trainers, c[(i * 5 + (female ? 0 : 2)) % 6], [5, 10, 5, 10, 10, 5][i % 6],
                    i % 7 == 3 ? V3(0.30, 0.25, 0.185) : V3(0.46, 0.45, 0.42)))
        }
        return p
    }

    // Form.all is measured before headSize and tall. Keep the same weights across scans.
    static func faceDistance(_ a: Persona, _ b: Persona) -> Float {
        distance(a.form.all, b.form.all)
    }

    private static func distance(_ x: [Float], _ y: [Float]) -> Float {
        var d: Float = 0
        for k in x.indices { d += (x[k] - y[k]) * (x[k] - y[k]) }
        return d.squareRoot()
    }

    static let facialTraits =
        features + [\.bridgeWidth, \.arch, \.density, \.neck, \.sag, \.askew, \.jawTilt, \.browTilt, \.smileTilt, \.earTilt]

    // In each row the frame, profile, nose, mouth and eyes belong together.
    private struct FaceType {
        let frame, relief, nose, lips, eyes: V4
        init(_ frame: V4, _ relief: V4, _ nose: V4, _ lips: V4, _ eyes: V4) {
            self.frame = frame
            self.relief = relief
            self.nose = nose
            self.lips = lips
            self.eyes = eyes
        }
        var form: Persona.Form {
            var f = Persona.Form()
            f.wide = frame.x
            f.mid = frame.y
            f.jaw = frame.z
            f.long = frame.w
            f.skullW = frame.x * 0.72 - relief.y * 0.38
            f.skullH = frame.y * 0.70
            f.fore = frame.y * 0.72 - frame.z * 0.36
            f.chinW = frame.z * 0.78
            f.neck = frame.z * 0.55
            f.brow = relief.x
            f.bones = relief.y
            f.cheek = relief.z
            f.chinOut = relief.w
            f.noseW = nose.x
            f.noseL = nose.y
            f.bridge = nose.z
            f.tip = nose.w
            f.hump = 0.48 * (nose.z - nose.w)
            f.noseOut = 0.55 * nose.y + 0.40 * nose.z
            f.bridgeWidth = nose.x * 0.72
            f.lipUp = lips.x
            f.lipLow = lips.y
            f.mouthW = lips.z
            f.browH = lips.w
            f.arch = lips.w * 0.65
            f.muzzle = lips.x * 0.40
            f.eyeSize = eyes.x
            f.eyeTilt = eyes.y
            f.eyeGap = eyes.z
            f.lidTop = eyes.w
            f.eyeDeep = relief.x * 0.6 - eyes.x * 0.35
            f.eyeOpen = 0.65 * eyes.x + 0.35 * eyes.w
            return f
        }
    }

    // Oval, heart, long, round, square, diamond, pear, oblong, broad, short oval.
    // Width, midface, jaw, chin height | brow, bone, cheek, chin | nose width, length, bridge, turn
    // | upper and lower lip, mouth width, arch height | eye size, tilt, spacing, upper lid.
    private static let femaleTypes = [
        FaceType(V4(-4, 3, -6, -4), V4(-6, 2, 5, 3), V4(-8, 4, 7, -3), V4(3, 5, 4, 7), V4(6, 3, -5, 7)),
        FaceType(V4(6, -4, -14, -9), V4(-11, 8, 6, -5), V4(-5, -10, -7, 12), V4(10, 12, -5, 13), V4(13, 8, 10, 8)),
        FaceType(V4(-13, 14, -9, -1), V4(-3, 2, 1, 8), V4(-7, 13, 13, -10), V4(-7, -5, -6, 5), V4(-5, -7, -9, -8)),
        FaceType(V4(12, -12, -4, -14), V4(-12, -7, 14, -7), V4(10, -8, -10, 6), V4(8, 12, 5, 4), V4(8, -6, 12, -9)),
        FaceType(V4(8, 3, -1, -3), V4(-2, 5, 5, 9), V4(12, 8, 4, -6), V4(-6, -1, 14, 2), V4(-10, 6, -11, -12)),
        FaceType(V4(9, 8, -12, -6), V4(-8, 14, 1, 4), V4(-10, 10, 10, 1), V4(10, 8, 10, 12), V4(3, 14, 6, -6)),
        FaceType(V4(-6, -4, -2, -7), V4(-9, -10, 13, 2), V4(9, -5, 2, -9), V4(-10, -6, 8, 7), V4(10, -12, -7, 12)),
        FaceType(V4(-10, 12, -3, -2), V4(-4, 7, 4, -8), V4(8, 5, -9, -3), V4(14, 10, 7, 3), V4(-7, 10, 12, -10)),
        FaceType(V4(14, 1, -3, -5), V4(-6, 11, 9, 1), V4(14, -5, -14, 2), V4(12, 11, 14, 10), V4(-4, 12, 5, 4)),
        FaceType(V4(-7, -11, -8, -12), V4(-12, -6, 9, -6), V4(-13, -13, -4, 10), V4(-5, 3, -12, 8), V4(-8, -8, 7, 3))
    ]
    private static let maleTypes = [
        FaceType(V4(-5, 3, 1, 4), V4(3, -2, 2, 6), V4(-7, 5, 7, -3), V4(1, 4, 3, 4), V4(6, 3, -5, 7)),
        FaceType(V4(6, -4, -8, -5), V4(2, 7, 4, -4), V4(-4, -8, -7, 10), V4(10, 9, -6, 8), V4(12, 8, 10, 8)),
        FaceType(V4(-12, 13, -4, 13), V4(10, 3, -7, 9), V4(-7, 12, 12, -9), V4(-7, -5, -6, -4), V4(-6, -7, -9, -8)),
        FaceType(V4(11, -11, 5, -8), V4(-4, -8, 13, -7), V4(10, -8, -9, 6), V4(8, 11, 4, -3), V4(7, -6, 11, -9)),
        FaceType(V4(8, 3, 14, 6), V4(13, 5, 1, 12), V4(12, 8, 4, -6), V4(-6, -2, 13, -9), V4(-10, 6, -10, -11)),
        FaceType(V4(9, 8, -6, 3), V4(4, 13, -5, 4), V4(-9, 9, 10, 1), V4(10, 8, 10, 7), V4(3, 13, 6, -6)),
        FaceType(V4(-6, -4, 11, 1), V4(6, -9, 10, 2), V4(9, -5, 2, -9), V4(-10, -6, 8, 1), V4(10, -11, -7, 11)),
        FaceType(V4(-9, 11, 7, 11), V4(11, 7, -4, -6), V4(8, 5, -9, -3), V4(13, 10, 7, -5), V4(-7, 10, 11, -9)),
        FaceType(V4(13, 1, 10, 3), V4(7, 10, 7, 5), V4(13, -5, -12, 2), V4(11, 10, 13, 2), V4(-4, 11, 5, 4)),
        FaceType(V4(-7, -10, -3, -6), V4(-3, -6, 8, -6), V4(-11, -12, -4, 9), V4(-5, 3, -11, 5), V4(-7, -8, 7, 3))
    ]

    private static func individualize(_ people: inout [Persona]) {
        for female in [true, false] {
            let types = (female ? femaleTypes : maleTypes).map(\.form)
            let primary = [0, 8, 3, 2, 6, 5, 4, 1, 9, 2, 8, 6, 7, 1, 5, 4, 9, 3, 7, 6, 8, 0, 1, 4]
            // Each number selects a repeatable blend from a private sequence.
            let variants =
                female
                ? [0, 0, 0, 1, 6, 0, 8, 0, 2, 7, 0, 6, 0, 5, 20, 11, 0, 95, 0, 4, 258, 239, 24, 91]
                : [0, 0, 0, 0, 0, 12, 0, 2, 1, 0, 0, 0, 0, 7, 13, 32, 0, 23, 8, 0, 20, 8, 58, 45]
            for i in people.indices where people[i].female == female {
                let stride = UInt64(2 + 2 * facialTraits.count)
                let seed = UInt64(i) &* 17389 &+ (female ? 0xFAE3 : 0xFAFE)
                var rng = RNG(seed &+ stride * UInt64(variants[i / 2]))
                let first = primary[i / 2]
                let second = (first + 1 + rng.i(types.count - 1)) % types.count
                let mixIn = rng.r(0.25, 0.50)
                var f = Persona.Form()
                for k in facialTraits {
                    let a = types[first][keyPath: k], b = types[second][keyPath: k]
                    let detail: Float = (rng.chance(0.5) ? -1 : 1) * rng.r(0.26, 0.495)
                    f[keyPath: k] = clampf(mix(a, b, mixIn) * (female ? 0.15 : 0.14) + detail, -1.7, 1.7)
                }
                if female {
                    f.jaw = min(-0.04, f.jaw)
                    f.chinW = min(-0.04, f.chinW)
                    f.long = min(-0.04, f.long)
                    f.brow = min(-0.04, f.brow)
                    f.neck = min(-0.04, f.neck)
                    f.cheek = max(0.10, f.cheek)
                    f.browH = max(0.22, f.browH)
                    f.density -= 0.5
                }
                f.sag = people[i].form.sag
                people[i].form = f
            }
            let group = people.indices.filter { people[$0].female == female }
            // Limit outliers within each cast as well as in the shared trait units.
            for trait in facialTraits where trait != \Persona.Form.sag {
                // Clipping moves the mean and shrinks the deviation. Recheck only remaining outliers after ten passes.
                for pass in 0..<48 {
                    let xs = group.map { people[$0].form[keyPath: trait] }
                    let mean = xs.reduce(0, +) / Float(group.count)
                    let sigma = sqrt(xs.reduce(Float.zero) { $0 + ($1 - mean) * ($1 - mean) } / Float(group.count))
                    let radius = 1.695 * sigma
                    let limit = pass < 10 ? radius : 1.7 * sigma
                    if xs.allSatisfy({ abs($0 - mean) <= limit }) { break }
                    for i in group {
                        let x = people[i].form[keyPath: trait]
                        people[i].form[keyPath: trait] = clampf(x, mean - radius, mean + radius)
                    }
                }
            }
            // At v .34/.40/.46 the scans give nose, lip and chin depth from the eye plane.
            // Keep them together. The other three women's meshes include their hairstyles.
            let profiles: [V4] =
                female
                ? [V4(45, 33, 28, 98), V4(45, 31, 26, 103), V4(38, 29, 23, 100), V4(50, 36, 31, 106)]
                : [V4(53, 38, 36, 124), V4(59, 43, 38, 117), V4(56, 37, 32, 115), V4(53, 37, 31, 122)]
            let average = profiles.reduce(V4.zero, +) * 0.25
            for i in group {
                let form = people[i].form
                let targetProfile = average + V4(form.noseOut, form.muzzle, form.chinOut, form.mid + form.long) * V4(4, 3, 3, 3)
                let rank = profiles.indices.sorted {
                    simd_distance_squared(targetProfile, profiles[$0]) < simd_distance_squared(targetProfile, profiles[$1])
                }
                let own = female ? 2 : ["m05", "m08", "m14", "b03"].firstIndex(of: people[i].head)!
                people[i].mixed = [0, 0, 0, 0]
                for (index, weight) in [(rank[0], Float(0.62)), (rank[1], Float(0.23))] where index != own {
                    people[i].mixed[index] = weight
                }
                people[i].streetFace = true
                var colour = RNG(UInt64(i) &* 731 &+ 0xB105)
                people[i].flush = colour.r(0.08, 0.72) * (1 - 0.24 * people[i].age)
                let shades = [V3(0.88, 0.61, 0.67), V3(0.82, 0.64, 0.58), V3(0.72, 0.52, 0.67), V3(0.98, 0.72, 0.74)]
                let painted = female && colour.chance(0.35)
                people[i].lip = V4(painted ? colour.pick(shades) : V3(repeating: 1), painted ? 0.76 : 0)
            }
        }
    }

    /// everybody who may walk past, men and women in turn
    static let everyone: [Persona] = {
        var out: [Persona] = []
        for k in 0..<48 {
            let i = k / 2, lady = k % 2 == 0
            out.append(person(i, lady ? women[i] : men[i], lady ? toneF[i] : toneM[i], lady))
        }
        individualize(&out)
        return out
    }()

    // MARK: named characters
    /// the player: warm brown skin, long dark curls, mustard jacket, green scarf, white trainers. Nobody else gets this face or these clothes
    static let zelie: Persona = {
        var p = Persona()
        p.name = "zelie"
        p.body = "f08"
        p.head = "f11"
        p.face = "f08"
        p.share = 0.80
        p.mixed = [0.10, 0.62, 0, -0.10]
        p.form = Persona.Form(
            skullW: 0.1, wide: 0.15, jaw: -0.45, fore: -0.35, long: -0.10, brow: -0.3, bones: 0.85, chinOut: 0.05, cheek: 0.15,
            noseW: -0.20, noseL: -0.70, noseOut: -0.45, bridge: -0.05, hump: -0.9, tip: 1.3, lipUp: 0.65, lipLow: 0.40, mouthW: 0.25,
            corner: 0.35, browH: 0.2,
            eyeSize: 0.60, eyeOpen: 0.15, eyeTilt: 0.55, ears: -0.3, neck: -0.25, askew: 0.4)
        p.skin = V3(0.360, 0.206, 0.134)
        p.contrast = 1.0
        p.hair = V3(0.0170, 0.0116, 0.0088)
        p.iris = V3(0.120, 0.062, 0.022)
        p.lip = V4(1.02, 0.84, 0.86, 0.6)
        p.flush = 0.40
        p.girth = -0.12
        p.bust = 0.10
        p.shoulders = -0.05
        p.tall = 0.985
        p.style = .curly
        p.mood = 0.12
        p.walk = 1
        p.plain = true
        p.dye = [
            V3(0.52, 0.50, 0.46), V3(0.52, 0.50, 0.46), V3(0.030, 0.040, 0.066), V3(0.66, 0.65, 0.63), nil, nil, V3(0.055, 0.030, 0.018),
            V3(0.46, 0.27, 0.05)
        ]
        p.outfit = [
            w(.jacket, V3(0.345, 0.210, 0.068), 1, len: 0.32, open: 0.42), w(.scarf, V3(0.038, 0.082, 0.070), 3, open: 0.25),
            w(.cross, V3(0.10, 0.045, 0.022), 5), w(.trainers, V3(0.43, 0.42, 0.39), 5, V3(0.36, 0.335, 0.285))
        ]
        return p
    }()
    static let cop: Persona = {
        var p = Persona()
        p.name = "cop"
        p.body = "m05"
        p.head = "m08"
        p.face = "b03"
        p.share = 0.5
        p.mixed = [0, 0, 0.25, 0.4]
        p.form.jaw = 0.5
        p.form.brow = 0.3
        limit(&p.form, p.female)
        p.skin = V3(0.54, 0.345, 0.262)
        p.hair = V3(0.030, 0.019, 0.012)
        p.style = .crop
        p.stubble = 0.45
        p.shoulders = 0.5
        p.tall = 1.02
        p.mood = -0.2
        p.plain = true
        let n = V3(0.012, 0.017, 0.040)
        p.dye = [n, V3(0.018, 0.026, 0.060), n * 0.9, black, V3(0.10, 0.14, 0.24), nil, black, nil]
        p.outfit = [w(.police, n, 10)]
        return p
    }()
    static let goon: Persona = {
        var p = Persona()
        p.name = "goon"
        p.body = "m08"
        p.head = "m05"
        p.face = "m05"
        p.mixed = [0, 0.3, 0, 0.3]
        p.form.jaw = 0.8
        p.form.noseW = 0.4
        limit(&p.form, p.female)
        p.skin = V3(0.51, 0.32, 0.236)
        p.hair = V3(0.016, 0.011, 0.009)
        p.style = .buzz
        p.beard = 0.45
        p.girth = 0.35
        p.shoulders = 0.9
        p.tall = 1.04
        p.mood = -0.3
        p.dye = [coal, coal, black, black, wine, nil, black, nil]
        p.outfit = [w(.jacket, V3(0.015, 0.014, 0.014), 5, len: 0.4), w(.beanie, V3(0.10, 0.012, 0.020), 2)]
        return p
    }()
    static let baron: Persona = {
        var p = Persona()
        p.name = "baron"
        p.body = "b03"
        p.head = "m14"
        p.face = "m05"
        p.share = 0.5
        p.mixed = [0.4, 0, 0, 0.2]
        p.form.cheek = 0.8
        p.form.noseL = 0.7
        p.form.sag = 0.6
        limit(&p.form, p.female)
        p.skin = V3(0.57, 0.365, 0.290)
        p.hair = V3(0.10, 0.08, 0.07)
        p.grey = 0.75
        p.style = .swept
        p.beard = 0.55
        p.age = 0.7
        p.girth = 0.95
        p.tall = 1.03
        p.mood = -0.1
        p.dye = [wine, wine, V3(0.040, 0.012, 0.020), black, white, nil, black, nil]
        p.outfit = [w(.coat, V3(0.022, 0.018, 0.022), 0, len: 0.7, open: 0.5), w(.scarf, cream, 0, open: 0.4)]
        return p
    }()
    static let gustave: Persona = {
        var p = Persona()
        p.name = "gustave"
        p.body = "m14"
        p.head = "m05"
        p.face = "m14"
        p.share = 0.5
        p.mixed = [0, 0, 0.5, 0]
        p.form.noseL = 0.9
        p.form.noseW = 0.5
        p.form.cheek = 0.5
        p.form.sag = 0.9
        limit(&p.form, p.female)
        p.skin = V3(0.60, 0.39, 0.305)
        p.hair = V3(0.12, 0.09, 0.07)
        p.grey = 0.95
        p.style = .sides
        p.beard = 0.9
        p.age = 1
        p.girth = 0.8
        p.tall = 0.97
        p.stoop = 0.5
        p.flush = 0.8
        p.mood = 0.3
        p.iris = eyes[4]
        p.dye = [sky * 0.8, nil, V3(0.050, 0.075, 0.13), brown, white, nil, brown, nil]
        p.outfit = [w(.jacket, V3(0.046, 0.064, 0.108), 1, len: 0.8, open: 0.45), w(.beret, navy, 0)]
        return p
    }()
    static let vesper: Persona = {
        var p = Persona()
        p.name = "vesper"
        p.body = "f14"
        p.head = "f11"
        p.face = "f14"
        p.share = 0.8
        p.mixed = [0.3, 0, 0, 0.5]
        p.form.bones = 0.8
        p.form.noseL = 0.4
        p.form.sag = 0.6
        p.form.lipUp = -0.4
        p.form.lipLow = -0.2
        p.form.eyeDeep = 0.4
        limit(&p.form, p.female)
        p.skin = V3(0.62, 0.43, 0.345)
        p.hair = V3(0.10, 0.09, 0.08)
        p.grey = 0.96
        p.style = .bun
        p.age = 0.85
        p.girth = -0.2
        p.tall = 0.96
        p.stoop = 0.15
        p.lip = V4(1.05, 0.45, 0.50, 0.9)
        p.iris = eyes[5]
        p.dye = [V3(0.09, 0.022, 0.11), nil, black, black, cream, nil, black, nil]
        p.outfit = [
            w(.coat, V3(0.105, 0.026, 0.125), 0, len: 0.65), w(.scarf, V3(0.62, 0.55, 0.42), 0, open: 0.2),
            w(.glasses, V3(0.35, 0.22, 0.08), 1, len: 0.6)
        ]
        return p
    }()

    static let bus: [Persona] = (0..<2).map { k in
        let f = Fit(
            body: k == 0 ? "m08" : "f08", top: CarDriver.uniform, legs: navy, shoes: black, under: white, belt: black, on: [], ages: 30...52
        )
        var p = person(84 + k, f, k == 0 ? 3 : 1, k == 1)
        p.name = "bus\(k)"
        return p
    }

    /// who waits at the café tables: white shirt, black waistcoat or jacket, a long white apron. They never walk past as strangers
    static let waiters: [Persona] = (0..<3).map { k in
        var f = [
            Fit(
                body: "b03", top: black, legs: black, shoes: black, under: white, belt: black,
                on: [w(.apron, V3(0.60, 0.59, 0.56), 10, len: 0.62, open: 1, soil: 5)], ages: 34...52),
            Fit(
                body: "f08", top: V3(0.68, 0.67, 0.64), legs: black, shoes: black,
                on: [w(.apron, V3(0.020, 0.020, 0.022), 10, len: 0.40, open: 1)], ages: 22...34),
            Fit(
                body: "m08", top: V3(0.68, 0.67, 0.64), legs: black, shoes: black,
                on: [w(.apron, V3(0.022, 0.023, 0.027), 1, len: 0.45, open: 0)], ages: 22...38)
        ][k]
        f.pattern = 0
        var p = person(60 + k * 7, f, [1, 3, 5][k], k == 1)
        p.name = "waiter\(k)"
        return p
    }
    /// who works in the shops, two for each trade: baker, greengrocer, and the rest in the blue jacket of their work or a canvas apron. `Front.Kind` decides, see Customers.staff
    static let keepers: [Persona] = {
        let flour = V3(0.62, 0.615, 0.59), canvas = V3(0.060, 0.070, 0.058), blue = V3(0.052, 0.068, 0.108)
        return [
            Fit(
                body: "f08", top: flour, legs: grey, shoes: trainer, on: [w(.apron, V3(0.52, 0.505, 0.47), 10, len: 0.38, soil: 2)],
                ages: 24...48),
            Fit(
                body: "m08", top: flour, legs: coal, shoes: black, on: [w(.apron, V3(0.040, 0.045, 0.055), 1, len: 0.45, soil: 1)],
                ages: 28...55),
            Fit(
                body: "m08", top: pale, legs: jean, shoes: brown,
                on: [w(.apron, V3(0.040, 0.060, 0.045), 1, len: 0.42, soil: 4), w(.cap, coal, 0)], ages: 30...60),
            Fit(
                body: "f05", top: beige, legs: jean, shoes: brown, under: white,
                on: [w(.apron, V3(0.040, 0.060, 0.045), 1, len: 0.32, soil: 4)], ages: 30...55),
            Fit(
                body: "m14", top: pale, legs: coal, shoes: brown,
                on: [w(.jacket, blue, 1, len: 0.60, open: 0.35), w(.glasses, black, len: 0.5)], ages: 48...70),
            Fit(body: "f14", top: coal, legs: black, shoes: black, on: [w(.apron, canvas, 1, len: 0.30, soil: 4)], ages: 35...62)
        ].enumerated().map { k, f in
            var p = person(90 + k * 3, f, [1, 4, 2, 0, 1, 3][k], [0, 3, 5].contains(k))
            p.name = "keeper\(k)"
            return p
        }
    }()
}

import Foundation
import simd

// The pack has weighted bones, with no morph deltas. Keep each pose in the same units.
enum Expression: String, CaseIterable {
    case ease, friendly, laugh, polite, thinking, phone, annoyed, angry, afraid, surprised, pain, sun, rain, effort, tired

    struct Pose {
        var mouth: V4  // corner lift, stretch, opening, tension
        var eyes: V4  // upper lift, lower lift, cheek, nose wrinkle
        var brow: V4  // inner lift, outer lift, knit, head pitch in radians

        init(_ mouth: V4, _ eyes: V4, _ brow: V4) {
            self.mouth = mouth
            self.eyes = eyes
            self.brow = brow
        }
        func toward(_ b: Pose, _ t: Float) -> Pose {
            Pose(mouth + (b.mouth - mouth) * t, eyes + (b.eyes - eyes) * t, brow + (b.brow - brow) * t)
        }
    }

    var pose: Pose {
        switch self {
        case .ease: return Pose(V4(0, 0, 0, 0), .zero, V4(0.08, 0.08, 0, 0))
        case .friendly: return Pose(V4(0.68, 0.68, 0.14, 0), V4(-0.10, 0.86, 0.83, 0.12), V4(0.26, 0.42, 0, 0.035))
        case .laugh: return Pose(V4(1, 1, 1, 0), V4(-0.48, 0.85, 1.1, 0.36), V4(0.53, 0.62, 0.12, 0.16))
        case .polite: return Pose(V4(0.39, 0.265, 0, 0), V4(0.06, 0.30, 0.44, 0), V4(0.36, 0.27, 0, -0.045))
        case .thinking: return Pose(V4(-0.12, -0.36, 0, 0.37), V4(0.04, 0.28, 0, 0), V4(0.15, 0.48, 0.44, 0.055))
        case .phone: return Pose(V4(-0.05, 0, 0, 0.12), V4(-0.15, 0.04, 0, 0), V4(-0.45, -0.12, 0.54, -0.18))
        case .annoyed: return Pose(V4(-0.48, -0.19, 0, 0.72), V4(-0.22, 0.46, 0.11, 0.38), V4(-0.64, 0.28, 0.72, 0.07))
        case .angry: return Pose(V4(-0.65, 0.43, 0.23, 1), V4(0.14, 0.53, 0.22, 0.95), V4(-1, 0.27, 1, -0.12))
        case .afraid: return Pose(V4(-0.59, 0.92, 0.71, 0.16), V4(1, -0.34, 0, 0.17), V4(1.18, 0.54, 0.95, 0.10))
        case .surprised: return Pose(V4(0, -0.52, 0.84, 0), V4(1, -0.43, 0, 0), V4(1.2, 1.17, 0, 0.14))
        case .pain: return Pose(V4(-0.72, 0.78, 0.49, 0.77), V4(-1.62, 1, 0.86, 1), V4(0.58, -0.58, 1, -0.16))
        case .sun: return Pose(V4(-0.08, 0.09, 0, 0.23), V4(-0.86, 0.93, 0.52, 0.32), V4(-0.58, -0.33, 0.48, -0.065))
        case .rain: return Pose(V4(-0.44, -0.30, 0, 0.83), V4(-1.16, 0.86, 0.72, 0.98), V4(-0.76, -0.58, 0.80, -0.21))
        case .effort: return Pose(V4(-0.18, 0.34, 0.58, 0.56), V4(-0.14, 0.35, 0.21, 0.52), V4(-0.67, -0.28, 0.65, -0.09))
        case .tired: return Pose(V4(-0.27, -0.13, 0.11, 0), V4(-0.37, 0.07, 0, 0), V4(0.28, -0.45, 0.19, -0.12))
        }
    }
}

struct Blink {
    private var rng: RNG, wait: Float, elapsed: Float = 1
    init(_ seed: UInt64) {
        rng = RNG(seed ^ 0xB11C)
        wait = rng.r(0.3, 4.5)
    }
    mutating func step(_ dt: Float, afraid: Bool) -> Float {
        wait -= dt * (afraid ? 1.78 : 1)
        elapsed += dt
        if wait <= 0 {
            elapsed = 0
            wait = rng.r(3.05, 5.55)
        }
        return min(1, min(elapsed / 0.07, max(0, (0.23 - elapsed) / 0.13)))
    }
}

struct Reaction {
    private var rng: RNG
    private let lead: Float, pace: Float
    private var fromLeft = Expression.ease.pose, fromRight = Expression.ease.pose, to = Expression.ease.pose
    private var prompted = false
    private var age: Float = 0, span: Float = 1, next: Float = 0
    private var idle = Expression.ease, social = false
    private(set) var current = Expression.ease
    private(set) var left = Expression.ease.pose, right = Expression.ease.pose
    private(set) var phase: Float

    init(_ seed: UInt64) {
        rng = RNG(seed ^ 0xCE17)
        lead = rng.chance(0.5) ? 1 : -1
        pace = rng.r(0.87, 1.14)
        phase = rng.r(0, 30)
    }

    mutating func step(_ dt: Float, _ cue: Expression?, _ w: Persona, talking: Bool, listening: Bool, late: Bool) {
        phase += dt * pace
        next -= dt
        if next <= 0 || social != (talking || listening) {
            social = talking || listening
            let chance = rng.f()
            if social {
                idle = chance < 0.13 ? .laugh : (chance < 0.64 + w.mood * 0.45 ? .friendly : .thinking)
                next = rng.r(0.85, 2.35)
            } else {
                if late && chance < 0.38 + 0.30 * w.age {
                    idle = .tired
                } else if chance < 0.16 + w.mood {
                    idle = .friendly
                } else {
                    idle = chance > 0.84 + w.mood * 0.25 ? .thinking : .ease
                }
                next = rng.r(1.45, 4.4)
            }
        }
        let target = cue ?? idle
        let release = prompted && cue == nil
        prompted = cue != nil
        if target != current {
            fromLeft = left
            fromRight = right
            current = target
            to = target.pose
            // The smaller eye needs a larger rotation for a millimetre of lower lid lift.
            if w.female && (target == .friendly || target == .laugh) { to.eyes.y = 1.02 }
            age = 0
            span = release || target == .ease ? rng.r(0.62, 1.45) : rng.r(0.16, 0.36)
        }
        age += dt
        func side(_ s: Float, _ start: Expression.Pose) -> Expression.Pose {
            let t = smooth(0, span, age - (s == lead ? 0 : 0.033))
            var p = to
            let bias = lead * s
            let uneven: Float = 0.055 * bias
            if current == .ease { p.mouth.x = w.mood * 0.08 }
            p.mouth.x *= 1 + uneven
            p.mouth.y *= 1 + uneven
            p.eyes *= 1 + uneven
            p.brow.x *= 1 + uneven
            p.brow.y *= 1 + uneven
            return start.toward(p, t)
        }
        left = side(1, fromLeft)
        right = side(-1, fromRight)
    }
}

import Foundation

/// How finely the picture is computed before it is enlarged to the window. It gives way only when pictures are really missed because of the graphics chip, and it always comes back.
/// The time the chip reports is no good guide alone: it clocks itself down until a picture just fits, so a comfortable street can look "nearly full".
struct Sharpness {
    static let scales: [Float] = [0.5, 0.58, 0.625, 0.667, 0.75], home = 3
    var step = Sharpness.home, warm: Float = 0, miss: Float = 0, gpu: Float = 0, calm: Float = 0, wait: Float = 4, since: Float = 100,
        rose = false, changes = 0
    var scale: Float { Sharpness.scales[step] }
    /// estimated time of a picture at another step: about a third of the work does not depend on the size
    func cost(_ to: Int) -> Float {
        let r = Sharpness.scales[to] / scale
        return gpu * (0.35 + 0.65 * r * r)
    }
    /// one picture: seconds since the last one, milliseconds of the graphics chip. true when the step changed
    mutating func next(_ raw: Float, _ ms: Float) -> Bool {
        // the window was hidden or the Mac slept
        if raw > 0.25 {
            warm = min(warm, 2)
            miss = 0
            calm = 0
            return false
        }
        warm += raw
        if warm < 3 {
            gpu = ms
            return false
        }
        since += raw
        let k = min(1, raw / 0.8)
        miss += ((raw > 0.0215 ? 1 : 0) - miss) * k
        gpu += (ms - gpu) * k
        calm = miss < 0.03 ? calm + raw : 0
        func go(_ to: Int) -> Bool {
            rose = to > step
            step = to
            since = 0
            calm = 0
            miss = 0
            changes += 1
            return true
        }
        if since > 1.5 && miss > 0.2 && gpu > 14.5 && step > 0 && (step > 1 || gpu > 16.6) {
            wait = rose && since < 10 ? min(wait * 3, 240) : 4  // a step up that did not hold is tried again later and later
            var to = step - 1
            while to > 1 && cost(to) > 16.4 { to -= 1 }  // down to what fits at once, not step by step
            return go(to)
        }
        if rose && since > 60 {
            wait = 4
            rose = false
        }
        // a chip that has clocked itself down reports up to 14.8 ms for less work: the limits leave room for that, more for the wide first step
        let most: Float = step == 0 ? 18.5 : step < Sharpness.home ? 17.3 : 13.8
        if step < Sharpness.scales.count - 1 && calm > wait && cost(step + 1) < most {
            return go(step + 1)
        }
        return false
    }
}

/// Which quality level suits this Mac, as long as the player leaves the choice to the game. The sharpness answers within seconds; the level only moves when that is not enough for a while, or when there has been room to spare for long.
struct AutoQuality {
    var held: Float = 0, calm: Float = 0, wait: Float = 90, rose = false
    mutating func next(_ raw: Float, _ sharp: Sharpness, _ now: Settings.Quality) -> Settings.Quality? {
        if raw > 0.25 { return nil }
        let all = Settings.Quality.allCases, i = all.firstIndex(of: now)!
        held = sharp.step == 0 && sharp.miss > 0.15 ? held + raw : max(0, held - raw)
        calm = sharp.step >= Sharpness.home && sharp.miss < 0.03 ? calm + raw : 0
        if held > 5 && i + 1 < all.count {
            if rose { wait = min(wait * 3, 1800) }  // the better level did not hold: try it again much later
            (held, calm, rose) = (0, 0, false)
            return all[i + 1]
        }
        if i > 0 && calm > wait {
            let r = all[i - 1].scale(Sharpness.scales[Sharpness.home]) / now.scale(sharp.scale)
            calm = 0
            if sharp.gpu * (0.35 + 0.65 * r * r) < 15.5 {
                rose = true
                return all[i - 1]
            }
        }
        return nil
    }
}

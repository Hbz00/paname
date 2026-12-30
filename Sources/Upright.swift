import simd

/// Keeps somebody who walks, sets off or turns from bowing.
/// Many things lean the trunk forward: the recording, age, a person's own posture, the push of a start, rain. Each is right by itself, all together bent people double. This looks at what comes out and takes back what is too much.
struct Upright {
    /// how far the trunk leans when nothing happens, as an angle in radians; and how much is taken back at the moment
    private var calm: Float = 0.05, fresh = true, share: Float = 0
    private(set) var back: Float = 0
    /// Nobody counts as upright who leans further than this, 12 degrees: old people included.
    private static let most: Float = 0.21

    /// `lean`: how far forward the trunk was in this picture. `busy`: walks or turns, only then is anything taken back; whoever stands may bend over as they like
    mutating func see(_ lean: Float, busy: Bool, turning: Bool, speed: Float, player: Bool, _ dt: Float) {
        let raw = lean + back, own = clampf(raw, -0.07, Upright.most)
        if fresh {
            fresh = false
            calm = own
        }
        if !turning { calm += (own - calm) * (1 - exp(-1.3 * dt)) }  // a start is over before this follows
        share += ((busy ? 1 : 0) - share) * (1 - exp(-(busy ? 14 : 4) * dt))
        // 7 degrees beyond that are free for a start, more for whoever runs, and more for the player, who starts three times as hard
        let free: Float = (turning ? 0.10 : 0.12) + (player ? 0.09 : 0) + 0.25 * smooth(2.2, 5, speed), over = max(raw - calm, 0)
        back = (over - free * tanh(over / free)) * share
    }
    /// takes it back in the lower and the upper half of the back; the head keeps half of its direction
    func apply(_ g: Rig, _ spine: [Int], _ on: Float) {
        if back * on < 1e-4 { return }
        let x = V3(1, 0, 0)
        for (bone, part) in zip(spine, [Float(-0.5), -0.5, 0.5]) {
            g.extra[bone] = simd_quatf(angle: back * on * part, axis: x) * (g.extra[bone] ?? simd_quatf(angle: 0, axis: x))
        }
    }
}

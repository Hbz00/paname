import CoreGraphics
import Foundation
import simd

/// The card that opens a chapter. The street stops, the camera goes close to whoever gives the job, and the portrait appears in ink on rose.
/// Nothing in the town moves meanwhile and no script notices it. Any key goes on.
final class Card {
    static let lasts: Float = 2.5
    /// tests and films say themselves whether they want it
    static var wanted: Bool?
    // Window events must know whether to keep a press out of the held controls.
    private let lock = NSLock()
    private var visible = false
    var on: Bool { lock.withLock { visible } }
    private var left: Float = 0, eye = V3(0, 0, 0), look = V3(0, 0, 0), hidden: [Node] = []
    private static let high: Float = 0.285
    /// how the portrait is taken: metres from the face, and how many of them fit into the height of the picture
    private static let away: Float = 2.05, tall: Float = 0.68

    /// `giver`: the one who gives the job, if anybody is near. False: she has other worries now, and the title comes as a strip.
    func show(_ g: Game, _ title: [String], small: String?, chapter: String, note: String, giver q: Ped?) -> Bool {
        guard Card.wanted ?? !g.testing, g.level == 0, g.heat <= 0, !g.player.aiming, g.player.cool <= 0, g.player.vehicle == nil,
            !g.player.gone
        else { return false }
        var plate = Plate(lines: title, small: small, chapter: chapter, note: note)
        if let q, !q.removed, dist(q.pos, g.player.pos) < 8 {
            let head = Card.face(q)
            // nearly from where the player stands: that is where they look
            let f = simd_normalize(g.player.pos - q.pos + V2(0.001, 0)), d = simd_normalize(f + perp(f) * 0.16),
                asp = Float(g.renderer.OW) / Float(max(1, g.renderer.OH))
            // the face sits right of the title: at 71 % of the width, high up, and the hat may reach out of the page
            let right = V2(d.y, -d.x), wide = Card.tall * asp
            eye = head + v3(d * Card.away, 0.02)
            let aim = V2(head.x, head.z) - right * wide * (0.71 - 0.5)
            look = V3(aim.x, head.y - Card.tall * Card.high, aim.y)
            eye += look - head
            plate.far = Card.away + 0.42
            plate.head = V4(0.71, 0.5 - Card.high, 0.098 / wide, 0.135 / Card.tall)
            // whoever stands in the way steps out of the picture
            hidden = [g.player.fig.node] + g.peds.filter { $0 !== q && dist($0.pos, q.pos) < Card.away + 1 }.map(\.fig.node)
            hidden = hidden.filter { !$0.isHidden }
            hidden.forEach { $0.isHidden = true }
        }
        g.renderer.paper.plate = plate
        g.audio.hush()
        left = Card.lasts
        lock.withLock { visible = true }
        return true
    }
    /// the middle of the face: the head of a scanned body, or where a head usually is
    private static func face(_ q: Ped) -> V3 {
        let usual = v3(q.pos, q.y + 1.62)
        guard let top = q.fig.scan?.top else { return usual }
        // the head bone lies where the neck ends
        var p = top.simdPosition, n = top.parent
        while let a = n {
            p = a.simdPosition + a.simdOrientation.act(a.simdScale * p)
            n = a.parent
        }
        p.y += 0.07
        return simd_distance(p, usual) < 0.5 ? p : usual
    }
    /// True while the street stands still.
    func step(_ g: Game, _ dt: Float, _ hits: Set<String>) -> Bool {
        guard on else { return false }
        left -= dt
        if g.renderer.paper.plate?.far != nil {
            g.scene.cam.pos = eye
            g.scene.cam.look = look
            g.scene.cam.fieldOfView = 2 * atan(Card.tall / 2 / Card.away) * 180 / .pi
            g.scene.cam.roll = 0
        }
        if left > Card.lasts - 0.05 { g.scene.cut = true }
        // a press in the first third of a second still belongs to the street, for example to a shot
        if left <= 0 || left < Card.lasts - 0.35 && !hits.isEmpty { end(g) }
        return true
    }
    func end(_ g: Game) {
        lock.withLock { visible = false }
        g.renderer.paper.plate = nil
        hidden.forEach { $0.isHidden = false }
        hidden = []
        g.scene.cut = true
    }
}

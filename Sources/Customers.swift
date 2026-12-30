import Foundation
import simd

/// Somebody in a shop, in the room's own measures. turn: 0 looks out at the street, .pi at the back wall, .pi / 2 towards +x
struct Guest { var x: Float, z: Float, turn: Float, scene = "", pair = false }

/// Who stands behind the counter, who is being served and who looks round.
extension Fit {
    private func stand(_ x: Float, _ z: Float, _ turn: Float, _ scene: String = "") {
        guests.append(Guest(x: x, z: z, turn: turn, scene: scene))
    }
    /// somebody behind the counter, talking to somebody in front of it
    private func serve(_ x: Float, _ back: Float, _ front: Float) {
        guests.append(Guest(x: x, z: back, turn: 0, scene: "talk", pair: true))
        guests.append(Guest(x: x + 0.12, z: front, turn: .pi, scene: "listen"))
    }
    /// guests at the tables: most tables have one or two
    private func seated(_ share: Float) {
        for (i, c) in chairs.enumerated() where Float((i * 37 + 11) % 100) < share * 100 {
            guests.append(Guest(x: c.x, z: c.z, turn: c.turn, scene: "sit"))
        }
    }
    func crowd(_ name: String) {
        let L = -Float.pi / 2, R = Float.pi / 2, B = Float.pi, b = w / 2
        switch name {
        case "boulangerie":
            serve(0.2, -3.55, -1.95)
            stand(1.75, -3.62, 2.7)
            stand(0.80, -1.41, B)
            stand(-0.65, -1.62, 2.6, "phone")
        case "fromagerie":
            serve(0.26, -3.65, -2.10)
            stand(-1.30, -1.95, L)
        case "tabac":
            serve(0.12, -2.05, -0.95)
            stand(-1.15, -2.0, B + 0.2)
        case "cave":
            serve(-2.02, -3.75, -2.45)
            guests[1].x = -2.09
            stand(0.45, -3.20, B)
            stand(1.92, -2.07, R)
        case "bistrot":
            serve(-1.10, -4.15, -2.72)
            seated(0.55)
        case "cafe":
            serve(1.12, -4.78, -3.32)
            stand(3.0, -4.80, 2.6)
            stand(-2.1, -3.45, 2.9, "phone")
            seated(0.50)
        case "opticien":
            stand(0.40, -2.88, 0, "sit")
            stand(-0.40, -1.62, B, "sit")
        case "fleuriste":
            serve(-1.52, -3.62, -2.20)
            stand(0.92, -2.80, R)
        case "cordonnier": serve(-0.56, -2.85, -1.48)
        case "librairie":
            stand(-1.20, -2.75, 0)
            stand(1.46, -1.54, B)
            stand(-0.15, -4.08, B)
            stand(-2.05, -3.30, L)
        case "mode":
            serve(1.02, -3.30, -1.45)
            stand(-1.85, -2.7, L)
        case "tailleur":
            serve(-0.2, -3.30, -1.60)
            stand(2.10, -3.08, R)
        case "pharmacie":
            stand(-1.0, -1.86, 0)
            stand(1.3, -1.86, 0.15)
            stand(b - 0.65, -1.15, B + 0.5)
        case "chocolatier": serve(0.04, -3.42, -1.85)
        case "vaisselle":
            stand(0.4, -3.45, 0.1)
            stand(-1.92, -3.24, L)
            stand(1.75, -3.2, R)
        case "primeur":
            guests.append(Guest(x: 1.05, z: -3.35, turn: 0.34, scene: "talk", pair: true))
            guests.append(Guest(x: 1.57, z: -2.46, turn: B + 0.34, scene: "listen"))
            stand(-1.10, -2.0, L)
        case "antiquaire":
            stand(-0.10, -3.35, 0)
            stand(-1.75, -2.85, L)
        case "disquaire":
            stand(0.0, -3.92, 0)
            stand(0.56, -1.15, R)
        default: break
        }
    }
    /// the nearest free floor for everybody who stands; whoever finds none stays away, and so does the other one of a pair
    func room(_ X: Vox) {
        func free(_ x: Float, _ z: Float) -> Bool {
            if abs(x) > w / 2 - 0.24 || z > -0.24 || z < -d + 0.20 { return false }
            for i in 0..<9 {
                let a = Float(i) / 8 * 2 * .pi, r: Float = i == 8 ? 0 : 0.17
                if X.taken(x + cos(a) * r, z + sin(a) * r, y0 + 0.12, y0 + 1.55) { return false }
            }
            return true
        }
        var ring: [V2] = []
        for i in -7...7 { for k in -7...7 { ring.append(V2(Float(i), Float(k)) * 0.07) } }
        ring.sort { simd_length_squared($0) < simd_length_squared($1) }
        var out: [Guest] = [], lost = false
        for g in guests {
            var q = g
            let second = g.scene == "listen"
            if second && lost { continue }
            if g.scene != "sit" {
                if let o = ring.first(where: { o in
                    free(g.x + o.x, g.z + o.y) && !out.contains { hypot($0.x - g.x - o.x, $0.z - g.z - o.y) < 0.42 }
                }) {
                    q.x += o.x
                    q.z += o.y
                } else {
                    lost = g.pair
                    if second { out.removeLast() }
                    if Fit.count { print("no floor for somebody at \(g.x) \(g.z)") }
                    continue
                }
            }
            lost = false
            out.append(q)
        }
        guests = out
    }
}

/// People inside a shop cost little: they stand where they are before anybody can look, move in larger steps the further away they are, and are not drawn when no shop window shows them.
extension Game {
    static let shopReach: Float = 74
    /// is place `i` inside a shop?
    func indoors(_ i: Int) -> Bool { i >= 0 && i < city.staffed }
    /// is the shop of place `i` open? Those who work there come a quarter of an hour early and leave as much later
    func inShop(_ i: Int) -> Bool {
        let q = city.rooms[city.whose[i]].times,
            e: Float = ["talk", ""].contains(city.spots[i].scene) && (i == 0 || city.whose[i - 1] != city.whose[i]) ? 0.25 : 0
        return [sky.hour, sky.hour + 24].contains { $0 > q.from - e && $0 < q.to + e }
    }
    /// fills the shops round the player (the first in every shop works there and is dressed for it), far off or out of sight, a couple at a time; at the start and after a jump to another place (hospital, police), where the picture is cut anyway, the nearest first and a handful in every call until all are there
    func staff(_ c: V2) {
        if fresh || dist(c, staffAt) > 40 { staffing = true }
        staffAt = c
        var left = staffing ? 6 : 2, todo: [(i: Int, d: Float)] = []
        for i in 0..<city.staffed where !usedSpots.contains(i) && inShop(i) {
            let s = city.spots[i]
            if s.scene == "listen" { continue }
            let d = dist(s.p, c)
            if d > Game.shopReach || (!staffing && d < 44 && (d < 20 || inView(s.p))) { continue }
            todo.append((i, d))
            if !staffing && todo.count >= left { break }
        }
        if staffing {
            if todo.count <= left { staffing = false }
            todo.sort { $0.d < $1.d }
        }
        for (i, _) in todo {
            for j in city.spots[i].scene == "talk" ? [i, i + 1] : [i] where !usedSpots.contains(j) && inShop(j) {
                let t = city.spots[j]
                usedSpots.insert(j)
                let r = city.whose[j], own = life.on && (j == 0 || city.whose[j - 1] != r),
                    q = spawnPed(
                        .civ, t.p, t.h, who: own ? (city.rooms[r].trade == 3 ? 201 + r % 2 : 203 + city.rooms[r].trade * 2 + r % 2) : nil)
                q.settle(j, t, phone: Node(geometry: pickGeo[5]))
                q.wait = 0
            }
            left -= 1
            if left <= 0 { return }
        }
    }
    /// moves somebody who stands in a shop. Seen are those whom a line from the eye reaches through the window of their own shop
    func tend(_ p: Ped, _ dt: Float) {
        let r = city.rooms[city.whose[p.spot]], eye = V2(camPos.x, camPos.z), e = eye - r.p, l = len(e), side = V2(-r.out.y, r.out.x),
            q = p.pos - r.p, out = simd_dot(e, r.out), deep = max(-simd_dot(q, r.out), 0.05)
        var show = false
        if out > 0.10 && l < Game.shopReach + 6 {
            let a = simd_dot(q, side), b = simd_dot(e, side)
            show = abs(a + (b - a) * deep / (out + deep)) < r.half + 0.40
        } else if out > -8 && l < 8 {
            show = true
        }
        let n = p.fig.node
        p.wait += dt
        n.castsShadow = l < 12
        n.reflects = l < 12
        let step = p.state != .stand || l < 13 ? 1 : (l < 34 ? 3 : 8)
        if n.isHidden != !show { n.isHidden = !show }
        for c in n.children where c.rig != nil || c.bones != nil {
            c.glow = Game.glow(l)
            c.shop = r.seed
            c.shelter = 1
        }
        if dt == 0 { return }
        if p.state != .stand || p.scare != nil
            || (show ? !p.shown || (tickNo &+ p.spot) % step == 0 : !p.shown && (tickNo &+ p.spot) % 16 == 0)
        {  // whoever is not seen yet finds their pose in the first quarter of a second, a few in every step
            p.update(self, min(p.wait, 0.2))
            p.wait = 0
            p.shown = true
        }
    }
    /// so far a shop has a real lamp for its people; further off they glow a little, which costs nothing. A third of that glow stays close by: the light that walls and ceiling throw back
    static let lampReach: Float = 14
    static func glow(_ l: Float) -> Float { mix(0.36, 1, smooth(lampReach - 6, lampReach, l)) }
}

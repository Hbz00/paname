import Foundation

struct TownProgress: Codable {
    var welcome = Welcome()
    var found = Set<Int>()
    var recent = [[String]]()
    var completed = 0
    var health: Float?
    var story: StoryState?
}

struct Welcome: Codable {
    var seconds: Float = 0, since: Float = 0
    var stage = 0
    var looked = false, walked = false, ran = false, rode = false, mapped = false
    var finished: Bool { stage >= 5 }

    mutating func step(_ g: Game, _ dt: Float, _ skip: Bool, _ nearest: TownDoor?, _ pad: Bool, story: Bool = false) -> String {
        if finished { return "" }
        let p = g.player
        seconds += dt
        if skip {
            stage = 5
            return ""
        }
        if g.sinceMouse < 0.15 { looked = true }
        if p.vehicle != nil {
            rode = true
        } else if len(p.velocity) > 0.65 {
            walked = true
            if g.input.shift && len(p.velocity) > 2 { ran = true }
        }
        let done = [looked && walked, ran, rode, mapped]
        while stage < 4 && (done[stage] || seconds >= [22, 36, 65, 83][stage]) {
            stage += 1
            since = seconds
        }
        guard seconds - since > 1 else { return "" }
        let tip: String
        switch stage {
        case 0:
            tip =
                pad
                ? L("Stick droit pour regarder, gauche pour marcher", "Look with the right stick, walk with the left")
                : L("Souris pour regarder, ZQSD pour marcher", "Mouse to look, WASD to walk")
        case 1:
            guard walked && p.vehicle == nil else { return "" }
            tip = (pad ? "B" : L("Maj", "Shift")) + L(" pour courir", " to run")
        case 2:
            guard p.vehicle == nil,
                g.vehicles.contains(where: { !$0.locked && !$0.dead && dist($0.pos, p.pos) < $0.hl + 2.4 && len($0.vel) < 4 })
            else { return "" }
            tip = (pad ? "Y" : "E") + L(" pour monter en voiture ou sur un scooter", " to get in a car or on a scooter")
        case 3:
            tip = (pad ? "Options" : "M") + L(" pour ouvrir la carte", " to open the map")
        default:
            // The last step ends with the first job (TownJobs), not after a time: whoever looks around first is told again now and then.
            let told = seconds - since
            guard let d = nearest, told < 45 || told.truncatingRemainder(dividingBy: 90) < 14 else { return "" }
            let use = pad ? "Y" : "E"
            tip =
                story
                ? L("Gustave vous attend au Zinc Doré · \(d.street)", "Gustave is waiting at the Zinc Doré · \(d.street)")
                : L(
                    "Première livraison · \(d.street) · \(use) au panneau COURSES",
                    "First delivery · \(d.street) · \(use) at the COURSES sign")
        }
        return tip + "    " + (pad ? "↑" : "J") + L(" Passer", " Skip")
    }
}

extension TownProgress {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        welcome = try c.decodeIfPresent(Welcome.self, forKey: .welcome) ?? Welcome()
        found = try c.decodeIfPresent(Set<Int>.self, forKey: .found) ?? []
        recent = try c.decodeIfPresent([[String]].self, forKey: .recent) ?? []
        completed = try c.decodeIfPresent(Int.self, forKey: .completed) ?? 0
        health = try c.decodeIfPresent(Float.self, forKey: .health)
        // whatever is wrong with the story must not cost the player the rest
        story = try? c.decodeIfPresent(StoryState.self, forKey: .story)
    }
}

extension Welcome {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seconds = try c.decodeIfPresent(Float.self, forKey: .seconds) ?? 0
        since = try c.decodeIfPresent(Float.self, forKey: .since) ?? 0
        stage = try c.decodeIfPresent(Int.self, forKey: .stage) ?? 0
        looked = try c.decodeIfPresent(Bool.self, forKey: .looked) ?? false
        walked = try c.decodeIfPresent(Bool.self, forKey: .walked) ?? false
        ran = try c.decodeIfPresent(Bool.self, forKey: .ran) ?? false
        rode = try c.decodeIfPresent(Bool.self, forKey: .rode) ?? false
        mapped = try c.decodeIfPresent(Bool.self, forKey: .mapped) ?? false
    }
}

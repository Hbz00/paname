import Foundation
import simd

extension TownJobs {
    static func price(_ v: Vehicle) -> Int {
        let depth = v.shell.damage?.dents.reduce(Float(0)) { $0 + $1.depth } ?? 0
        let damage = max(0, 100 - v.health) + depth * 120
        return damage == 0 ? 0 : min(150, 20 + Int(damage * 1.3))
    }

    enum Food: Int, CaseIterable {
        case coffee, pastry, sandwich
        var price: Int { [2, 4, 8][rawValue] }
        var healing: Float { [12, 28, 55][rawValue] }
        var name: String {
            switch self {
            case .coffee: return L("Café", "Coffee")
            case .pastry: return L("Pâtisserie", "Pastry")
            case .sandwich: return L("Sandwich", "Sandwich")
            }
        }
    }

    func close(_ door: TownDoor, _ metres: Float = 2.2) -> Bool {
        let p = g.player
        return dist(p.pos, door.stand) < metres && abs(p.y - door.y) < 1.5 && simd_dot(p.pos - door.p, door.out) > 0
            && town.ray(p.pos, door.stand, p.y + 1.15, door.y + 1.15) == 1
    }

    func cafe() -> TownDoor? {
        let p = g.player.pos
        var best: TownDoor?
        for x in -1...1 {
            for z in -1...1 {
                for d in district.food[City.key(p + V2(Float(x), Float(z)) * 8, 8)] ?? [] where close(d, 1.85) {
                    if best == nil || dist(d.stand, p) < dist(best!.stand, p) { best = d }
                }
            }
        }
        return best
    }

    func garage(_ v: Vehicle) -> Bool {
        guard let d = district.garage, !v.dead, v.kind != .scooter, v.kind != .bus, v.bike < 0 else { return false }
        let q = v.pos - d.p
        return simd_dot(q, d.out) > 0 && simd_dot(q, d.out) < 8.5 && abs(simd_dot(q, perp(d.out))) < 4.5 && abs(v.y - d.y) < 2
            && len(v.vel) < 1
    }

    func service(_ dt: Float) {
        guard let (v, price, time) = repair else { return }
        repair = nil
        guard g.player.vehicle === v, garage(v), g.player.money >= price else {
            g.hud.toast(L("Réparation annulée · Rien à payer", "Repair cancelled · No charge"))
            return
        }
        if time > dt {
            repair = (v, price, time - dt)
            return
        }
        repaired = v
        v.fitDamage(nil)
        v.health = 100
        v.burning = 0
        g.player.money -= price
        g.audio.oneShot(.cash, vol: 0.5)
        g.hud.toast(L("Véhicule réparé · −\(price) €", "Vehicle repaired · −€\(price)"))
        checkpoint()
    }

    func buy(_ food: Food) {
        let p = g.player
        guard p.hp < 100 else {
            g.hud.toast(L("Vous êtes en pleine forme.", "You’re at full health."))
            return
        }
        guard p.money >= food.price else { return short() }
        p.hp = min(100, p.hp + food.healing)
        p.money -= food.price
        g.audio.oneShot(.cash, vol: 0.35)
        g.hud.toast(L("Bon appétit ! · −\(food.price) €", "Enjoy! · −€\(food.price)"))
        checkpoint()
    }

    func short() {
        g.hud.toast(L("Pas assez d’argent. Faites une livraison pour en gagner.", "Not enough money. Earn some with a delivery."))
    }

    /// Cooks send out hot meals day and night, so that there is always something to earn. The other shops sleep.
    func open(_ kind: Parcel) -> Bool { kind == .meal || g.sky.hour >= 7 && g.sky.hour < 23 }

    /// Says why nothing can be done here, wherever the map promises a job or a repair.
    func notice() -> String {
        let p = g.player
        guard repair == nil else { return "" }
        if let v = p.vehicle {
            guard len(v.vel) < 3 else { return "" }
            if let d = district.garage, dist(v.pos, d.p) < 14, simd_dot(v.pos - d.p, d.out) > 0, abs(v.y - d.y) < 3 {
                if v.kind == .scooter || v.kind == .bus || v.bike >= 0 { return L("Garage · Voitures seulement", "Garage · Cars only") }
                if Self.price(v) == 0 { return L("Garage · Rien à réparer", "Garage · Nothing to repair") }
                return garage(v) ? "" : L("Garage · Arrêtez-vous devant la porte", "Garage · Stop in front of the door")
            }
            let waiting =
                current == nil && district.counters.contains { open($0.1) && dist($0.0.stand, v.pos) < 9 && abs(v.y - $0.0.y) < 3 }
            return waiting ? L("Courses · Descendez pour livrer", "Deliveries · Get out to take a job") : ""
        }
        if let (d, kind) = district.counters.first(where: { close($0.0, 3) }) {
            if g.story?.now != nil { return "" }
            if current != nil { return L("Finissez d’abord votre livraison", "Finish your delivery first") }
            if !open(kind) {
                let meals = district.counters.filter { $0.1 == .meal }.min { dist($0.0.p, d.p) < dist($1.0.p, d.p) }?.0.street ?? ""
                return L("Fermé jusqu’à 7 h · Repas à livrer : \(meals)", "Closed until 7 am · Meals to deliver: \(meals)")
            }
        }
        if let d = district.garage, close(d, 5), g.hud.near(g).isEmpty {
            return L("Garage · Venez avec une voiture abîmée", "Garage · Bring a damaged car")
        }
        return ""
    }

    // A purchase needs a quote from a previous picture at this very door.
    func prompt(pressed: Bool = false) -> String {
        let p = g.player
        if let s = g.story?.prompt(pressed: pressed) { return s }
        if let v = p.vehicle {
            if repair != nil { return L("Réparation en cours · Restez ici", "Repair in progress · Stay here") }
            let price = Self.price(v)
            if price > 0, garage(v), p.money >= price || !pressed {
                if pressed && quote?.0 == district.garage?.p && quote?.1 == price { repair = (v, price, 3) }
                quote = (district.garage!.p, price)
                return p.money >= price
                    ? L("\(use) Réparer · \(price) €", "\(use) Repair · €\(price)")
                    : L("Garage · \(price) € · Pas assez d’argent", "Garage · €\(price) · Not enough money")
            }
        } else {
            if let job = current, close(job.door) {
                if pressed { handOver(job) }
                return L("\(use) Livrer · ", "\(use) Deliver · ") + job.door.address
            }
            let counter = current == nil && g.story?.now == nil ? district.counters.first { open($0.1) && close($0.0) } : nil
            let more = g.input.controller ? "↑" : "J"
            let shop = cafe()
            if let (d, kind) = counter, shop == nil || selection == 0 {
                if pressed { start(d, kind) }
                quote = nil
                return "\(use) " + kind.title + (shop == nil ? "" : L("   \(more) Menu", "   \(more) Food"))
            }
            if let d = shop {
                let food = Food.allCases[max(0, selection - 1)]
                if pressed && quote?.0 == d.p && quote?.1 == food.price { buy(food) }
                quote = (d.p, food.price)
                return L(
                    "\(use) \(food.name) · \(food.price) €    \(more) Autre choix",
                    "\(use) \(food.name) · €\(food.price)    \(more) Next item")
            }
        }
        if pressed { return "" }
        selection = 0
        quote = nil
        return ""
    }

    var destination: String {
        guard let j = current else { return "" }
        let title = [L("Courrier", "Letters"), L("Gâteau", "Cake"), L("Repas", "Meal"), L("Caisse", "Crate")][j.kind.rawValue]
        let n = j.stops.count > 1 ? " \(j.index+1)/3" : ""
        if j.limit == 0 { return title + " · " + j.door.address }
        let t = Int(ceil(j.left))
        return title + n + " · " + j.door.address + String(format: " · %d:%02d", t / 60, t % 60)
    }

    func interact() -> Bool {
        let p = g.player
        guard p.mount == nil, p.going == nil, p.downT <= 0, p.tumble == nil else { return false }
        return !prompt(pressed: true).isEmpty
    }
}

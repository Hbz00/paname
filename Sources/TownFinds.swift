import Foundation
import simd

struct TownFind {
    let id: Int, view: V2, target: V2, street: String, fr: String, en: String
    let rise: Float
    private struct Wall {
        let a: V2, b: V2, top: Float
    }
    private var walls = [Wall]()
    var name: String { L(fr, en) }

    func aim(_ t: Town) -> V3 { v3(target, t.stand(view, .infinity) + rise) }

    // Use the surveyed house outlines even when the far end of a view is unloaded.
    func clear(_ eye: V3, _ aim: V3) -> Bool {
        let a = V2(eye.x, eye.z), d = target - a
        for wall in walls {
            let e = wall.b - wall.a, den = cross2(d, e)
            if abs(den) < 1e-6 { continue }
            let t = cross2(wall.a - a, e) / den, u = cross2(wall.a - a, d) / den
            if t > 0 && t < 1 && u >= 0 && u <= 1 && mix(eye.y, aim.y, t) < wall.top { return false }
        }
        return true
    }

    static func survey(_ paths: Pavements, _ tiles: [PlanTile], _ whole: Bool) -> [TownFind] {
        var list = [TownFind]()
        // Keep the same numbers when a save moves from the first survey to the whole sixth.
        func add(_ id: Int, _ x: Float, _ z: Float, _ aim: V2, _ street: String, _ fr: String, _ en: String? = nil, up: Float = 2.2) {
            guard whole || id <= 13, let i = paths.nearest(V2(x, z), 1, publicOnly: true) else { return }
            list.append(TownFind(id: id, view: paths.walk.p[i], target: aim, street: street, fr: fr, en: en ?? fr, rise: up))
        }
        add(1, 1197.204, -211.115, V2(1190.0, -217.0), "Quai Malaquais", "Vue du quai Malaquais", "Quai Malaquais view")
        add(2, 1376.629, -136.781, V2(1369.0, -121.0), "Quai de Conti", "Institut de France", up: 9)
        add(3, 1667.943, -107.579, V2(1652.0, -101.0), "Pont Neuf", "Le cavalier du Pont Neuf", "Pont Neuf horseman", up: 5)
        add(4, 1771.319, -25.428, V2(1754.0, -33.0), "Rue de Harlay", "Place Dauphine")
        add(5, 1698.856, 103.256, V2(1728.0, 109.0), "Quai des Grands Augustins", "Vue sur la Seine", "Seine view")
        add(6, 1858.038, 308.434, V2(1842.0, 340.0), "Boulevard Saint-Michel", "Fontaine Saint-Michel", up: 6)
        add(7, 1548.537, 371.741, V2(1551.0, 362.0), "Rue du Jardinet", "Cour rue du Jardinet", "Rue du Jardinet courtyard", up: 9)
        add(8, 1251.31, 284.689, V2(1259.0, 269.0), "Rue de Buci", "Passage de la Petite Boucherie")
        add(9, 1106.611, 221.322, V2(1119.0, 233.0), "Rue Bonaparte", "Clocher de Saint-Germain", "Saint-Germain bell tower", up: 23)
        add(10, 828.783, 432.362, V2(835.0, 440.0), "Rue de Sèvres", "Place Michel Debré")
        add(11, 1090.945, 588.279, V2(1080.0, 591.0), "Rue Bonaparte", "Fontaine Saint-Sulpice", up: 5)
        add(12, 1364.44, 586.537, V2(1346.0, 588.0), "Rue de Tournon", "Cour rue de Tournon", "Rue de Tournon courtyard")
        add(13, 1472.541, 705.862, V2(1475.0, 715.0), "Rue Racine", "Théâtre de l’Odéon", up: 6)
        add(14, 644.511, 649.127, V2(643.0, 637.0), "Boulevard Raspail", "Place Alphonse Deville")
        add(15, 119.723, 881.911, V2(113.0, 906.0), "Rue Saint-Romain", "Cour rue Saint-Romain", "Rue Saint-Romain courtyard", up: 10)
        add(16, -16.788, 1159.243, V2(-21.48, 1167.78), "Boulevard du Montparnasse", "Cour du boulevard", "Boulevard courtyard")
        add(17, 369.598, 1343.593, V2(389.0, 1347.0), "Rue de Rennes", "Parvis de Montparnasse", "Montparnasse square")
        add(18, 747.95, 1385.799, V2(770.0, 1397.0), "Rue Vavin", "Placette de Vavin", "Vavin square", up: 3.2)
        add(19, 1454.954, 909.329, V2(1512.0, 907.0), "Rue de Médicis", "Fontaine Médicis", up: 3.4)
        add(20, 1358.544, 1065.238, V2(1360.0, 1032.0), "Rue de Vaugirard", "Grand bassin du Luxembourg", "Luxembourg basin", up: 2)
        add(21, 1344.379, 1295.207, V2(1365.0, 917.0), "Rue Auguste Comte", "Vue sur le palais", "Palace view", up: 12)
        add(22, 1389.805, 1597.824, V2(1384.0, 1601.0), "Avenue de l’Observatoire", "Place Ernest Denis")
        add(23, 1289.131, 1741.771, V2(1296.0, 1759.0), "Avenue de l’Observatoire", "Place Camille Jullian")
        add(24, 710.886, 1035.47, V2(690.0, 1009.0), "Boulevard Raspail", "Placette du boulevard Raspail", "Boulevard Raspail square")
        // Only walls in the approach corridor can get between the lens and the subject.
        for i in list.indices {
            let lo = simd_min(list[i].view, list[i].target) - 24, hi = simd_max(list[i].view, list[i].target) + 24
            for tile in tiles {
                for house in tile.houses where house.home {
                    for ring in house.rings {
                        guard let first = ring.first else { continue }
                        let p = TownMend.m(first)
                        if p.x < lo.x - 256 || p.y < lo.y - 256 || p.x > hi.x + 256 || p.y > hi.y + 256 { continue }
                        var a = TownMend.m(ring.last!)
                        for point in ring {
                            let b = TownMend.m(point)
                            if max(a.x, b.x) >= lo.x && min(a.x, b.x) <= hi.x && max(a.y, b.y) >= lo.y && min(a.y, b.y) <= hi.y {
                                list[i].walls.append(Wall(a: a, b: b, top: Float(house.base + house.tall) / 100))
                            }
                            a = b
                        }
                    }
                }
            }
        }
        return list
    }
}

extension TownJobs {
    func discover(_ dt: Float) {
        let p = g.player, eye = g.camPos
        guard p.vehicle == nil, p.downT <= 0,
            let f = district.finds.first(where: {
                dist($0.view, p.pos) <= 14 && !progress.found.contains($0.id)
            })
        else {
            watched = 0
            return
        }
        if focus != f.id {
            focus = f.id
            watched = 0
        }
        let aim = f.aim(town)
        let facing = simd_dot(simd_normalize(g.lookAt - eye), simd_normalize(aim - eye))
        guard facing > 0.93, f.clear(eye, aim), f.clear(v3(p.pos, p.y + 1.54), aim) else {
            watched = 0
            return
        }
        watched += dt
        guard watched >= 2 else { return }
        watched = 0
        progress.found.insert(f.id)
        let n = progress.found.count, total = district.finds.count
        let bonus = n % 6 == 0 ? 25 : 0
        p.money += bonus
        g.hud.toast(f.name + L(" · \(n) sur \(total)", " · \(n) of \(total)") + (bonus > 0 ? L("   +25 €", "   +€25") : ""))
        g.audio.oneShot(.ding, vol: 0.28)
        checkpoint()
    }
}

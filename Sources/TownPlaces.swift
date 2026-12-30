import simd
import Foundation

/// Where the tests of the large town go: one list for the invented town, one for the real first district. The tests themselves are the same in both.
struct TownPlaces {
    // name, place, heading, metres over the ground (0: behind the player), hour, rain
    typealias View = (String, V2, Float, Float, Float, Float)
    // name, from, to, metres along the way (where a view is taken) or metres a second (where one drives)
    typealias Leg = (String, V2, V2, Float)
    var stills: [View], views: [View], speed: [View]
    /// places to walk and drive off from, places to look at traffic
    var walks: [V2], crash: [V2], traffic: [V2]
    /// ways to drive at a sensible speed, the points of one long fast drive, single fast drives
    var legs: [Leg], tour: [V2], fast: [(String, V2, V2)], seat: [Leg], parts: [Leg]
    /// saved games, and places far from each; marks on the map; streets that lead out of the town
    var homes: [(V2, V2)], marks: [V2], rim: [(String, V2, Float)]
    var ahead: [(V2, Float)], squares: [(String, Int, Int)], jumps: [V2], longest: Float

    static func of(_ t: Town) -> TownPlaces { t.invented ? invented(t) : real(t) }

    static func invented(_ t: Town) -> TownPlaces {
        let five = [V2(3300, 3300), V2(2300, 2900), V2(1500, 1250), V2(5600, 900), V2(6100, 6100)]
        return TownPlaces(
            stills: [
                ("start", t.start, 0.6, 0, 14, 0), ("old", V2(2300, 2900), 2.2, 0, 11, 0), ("corner", V2(6000, 6000), -2.3, 0, 16, 0),
                ("roofs", V2(3300, 3000), 2.4, 60, 15, 0), ("hill", V2(1500, 1250), 0.8, 45, 17, 0),
                ("night", V2(3000, 3500), 1.4, 0, 22.5, 1)
            ],
            views: [
                ("hill, over the roofs", V2(1500, 1250), 0.8, 45, 17, 0), ("hill, looking down the avenue", V2(1500, 1250), -2.3, 6, 12, 0),
                ("roofs of the old quarter", V2(3300, 3000), 2.4, 60, 15, 0), ("river from the quay", V2(3000, 3500), 1.4, 2.2, 14, 0),
                ("river, night and rain", V2(3000, 3500), 1.4, 2.2, 22.5, 1), ("long street", V2(3300, 3300), 1.57, 1.7, 11, 0),
                ("300 m up", V2(3300, 3300), 0.8, 300, 14, 0)
            ],
            speed: [
                ("start", t.start, 0.6, 0, 11, 0), ("old quarter", V2(2300, 2900), 2.2, 0, 11, 0), ("river", V2(3000, 3500), 1.4, 0, 14, 0),
                ("river, night and rain", V2(3000, 3500), 1.4, 0, 22.5, 1), ("hill", V2(1500, 1250), -2.3, 0, 12, 0),
                ("corner", V2(6000, 6000), -2.3, 0, 16, 0)
            ],
            walks: five, crash: five, traffic: [V2(3300, 3300), V2(1500, 1250), V2(3000, 3500), V2(5600, 900), V2(6100, 6100)],
            legs: [
                ("boulevard", V2(3300, 2700), V2(3300, 3700), 13), ("quay", V2(2600, 3400), V2(3600, 3400), 13),
                ("lanes", V2(2300, 2900), V2(2700, 2500), 7)
            ], tour: [V2(250, 3400), V2(6200, 3400)],
            fast: [
                ("west to east", V2(250, 3400), V2(6200, 3400)), ("north to south", V2(3300, 200), V2(3300, 6200)),
                ("across", V2(400, 400), V2(6000, 6000))
            ],
            seat: [
                ("boulevard", V2(3300, 200), V2(3300, 6200), 1500), ("quay", V2(250, 3400), V2(6200, 3400), 2500),
                ("rim street", V2(3000, 40), V2(6300, 40), 1200), ("avenue south", V2(3300, 200), V2(3300, 6200), 4700),
                ("old quarter", V2(2300, 2900), V2(3100, 2300), 300)
            ],
            parts: [("boulevard", V2(3300, 200), V2(3300, 6200), 1500), ("avenue south", V2(3300, 200), V2(3300, 6200), 4700)],
            homes: [(V2(5896, 5797), V2(500, 5600)), (V2(420, 760), V2(5900, 5800)), (V2(6310, 320), V2(500, 5600))],
            marks: [t.start + V2(2600, -2400), t.start + V2(300, 250), V2(-900, 7000)], rim: [],
            ahead: [(V2(1500, 1250), 0.8), (V2(3300, 3000), 2.4)],
            squares: [
                ("hill", 5, 4), ("old", 9, 9), ("old lanes", 11, 10), ("north", 17, 3), ("river", 13, 14), ("south", 6, 20),
                ("south east", 21, 21), ("west", 2, 11)
            ], jumps: (0..<12).map { V2($0 % 2 == 0 ? 900 : 5500, 900 + Float($0) * 400) }, longest: 5000)
    }

    /// Saint-Germain-des-Prés to Place Saint-Michel. x east, z south, as in the plan file
    static func real(_ t: Town) -> TownPlaces {
        let church = V2(1160, 263), michel = V2(1871, 288), neuf = V2(1703, -168), conti = V2(1370, -160), seine = V2(1332, 106),
            sulpice = V2(1073, 588), odeon = V2(1471, 414), arts = V2(1612, 315), theatre = V2(1465, 720), dauphine = V2(1757, -26),
            visconti = V2(1233, 43), vaugirard = V2(1311, 768), rennes = V2(868, 640)
        var w = TownPlaces(
            stills: [
                ("start", t.start, 0.6, 0, 14, 0), ("lane", visconti, 1.4, 0, 11, 0), ("square", sulpice, 1.6, 0, 16, 0),
                ("roofs", odeon, 2.4, 60, 15, 0), ("bridge", neuf, 0.5, 0, 17, 0), ("night", michel, 2.6, 0, 22.5, 1)
            ],
            views: [
                ("over the roofs", odeon, 0.8, 45, 17, 0), ("down the boulevard", V2(1040, 215), 1.2, 6, 12, 0),
                ("bridge", neuf, -1.4, 2.2, 14, 0), ("river, night and rain", neuf, -1.4, 2.2, 22.5, 1),
                ("lane", visconti, 1.4, 1.7, 11, 0), ("300 m up", church, 0.8, 300, 14, 0)
            ],
            speed: [
                ("boulevard", V2(1250, 312), 1.95, 0, 11, 0), ("boulevard, night and rain", V2(1250, 312), 1.95, 0, 22.5, 1),
                ("Pont Neuf", neuf, -1.4, 0, 14, 0), ("Place Saint-Michel", michel, 2.6, 0, 12, 0), ("lane", arts, 1.5, 0, 11, 0),
                ("Saint-Sulpice", sulpice, 1.6, 0, 16, 0),
                // Views where the frame rate dropped.
                ("Boulevard Saint-Germain east, dusk", V2(1700, 505), -1.2, 0, 20.5, 0),
                ("Odeon crossing, night and rain", V2(1471, 430), 1.2, 0, 22.5, 1),
                ("Place Saint-Michel, night and rain", michel, 2.6, 0, 22.5, 1)
            ],
            walks: [church, michel, neuf, conti, seine, sulpice, odeon, arts, theatre, dauphine, visconti, vaugirard],
            crash: [church, michel, neuf, odeon, arts, rennes],
            traffic: [church, michel, neuf, conti, seine, sulpice, odeon, arts, theatre, rennes, V2(1650, -45), V2(1350, -92)],
            legs: [
                ("Boulevard Saint-Germain, west to east", V2(766, 152), V2(1905, 580), 13),
                ("quays, west to east", V2(880, -334), V2(1855, 245), 13), ("quays, east to west", V2(1855, 245), V2(880, -334), 13),
                ("Boulevard Saint-Michel, south", V2(1880, 330), V2(1690, 805), 13), ("Rue de Rennes", V2(760, 800), V2(1050, 300), 13),
                ("lanes: Rue Visconti to Saint-Andre-des-Arts", V2(1233, 43), V2(1640, 318), 7),
                ("lanes: Odeon to Rue Madame", V2(1530, 620), V2(976, 500), 7),
                ("Pont Neuf to Vaugirard", V2(1735, -235), V2(1360, 765), 10)
            ],
            tour: [V2(766, 152), V2(1905, 580), V2(1690, 805), V2(1050, 300), V2(880, -334), V2(1855, 245)],
            fast: [
                ("boulevard", V2(766, 152), V2(1905, 580)), ("quays", V2(880, -334), V2(1855, 245)),
                ("north to south", V2(1735, -235), V2(1690, 805))
            ],
            seat: [
                ("boulevard", V2(766, 152), V2(1905, 580), 500), ("quay", V2(880, -334), V2(1855, 245), 700),
                ("Rue de Rennes", V2(760, 800), V2(1050, 300), 200), ("Boulevard Saint-Michel", V2(1880, 330), V2(1690, 805), 200),
                ("lane", V2(1345, -80), V2(1340, 230), 120)
            ],
            parts: [("boulevard", V2(766, 152), V2(1905, 580), 500), ("quay", V2(880, -334), V2(1855, 245), 700)],
            homes: [(V2(1871, 288), V2(800, 700)), (V2(1465, 720), V2(900, -250)), (V2(880, -310), V2(1850, 760))],
            marks: [V2(1690, 790), V2(1500, 450), V2(100, 2000)],
            rim: [
                ("Boulevard Saint-Germain, west end", V2(766, 152), -.pi / 2), ("Rue du Pont Neuf, north end", V2(1806, -300), .pi),
                ("Boulevard Saint-Germain, east end", V2(1912, 582), .pi / 2), ("Rue de Rennes, south end", V2(755, 805), 0),
                ("Rue Saint-Jacques, south end", V2(1897, 812), 0)
            ],
            ahead: [(odeon, 0.8), (church, 2.4)],
            squares: [
                ("boulevard", 4, 1), ("lanes", 5, 0), ("east", 6, 1), ("river", 5, -1), ("theatre", 5, 2), ("Rue de Rennes", 3, 2),
                ("Pont Neuf", 6, -1)
            ], jumps: (0..<12).map { $0 % 2 == 0 ? V2(800, -250 + Float($0) * 90) : V2(1880, -250 + Float($0) * 90) }, longest: 4000)
        // The whole arrondissement reaches to Montparnasse. The first district alone ends at z 820.
        if t.known(V2(1354, 1100)) {
            let sevres = V2(602, 497), fargue = V2(-118, 1047), maine = V2(97, 1275), station = V2(406, 1354)
            let placide = V2(552, 937), rennesSouth = V2(695, 869), midi = V2(446, 836), raspail = V2(726, 1170)
            let vavin = V2(795, 1434), champs = V2(868, 1347), guynemer = V2(1002, 1214), comte = V2(1257, 1322)
            let portRoyal = V2(1339, 1846), observation = V2(1344, 1748), rostand = V2(1598, 1015), garden = V2(1354, 1105)
            w.speed += [
                ("Stanislas, measured fronts", V2(684.6, 1236.5), -0.70, 0, 13, 0), ("Montparnasse square", station, -0.58, 0, 15, 0),
                ("Montparnasse square, night and rain", station, -0.58, 0, 22.5, 1)
            ]
            w.walks += [sevres, midi, station, placide, vavin, champs, guynemer, garden, V2(1300, 1075), V2(1250, 985), comte, observation]
            w.crash += [fargue, raspail, station, guynemer, rostand, portRoyal]
            w.traffic += [sevres, fargue, maine, station, placide, rennesSouth, raspail, vavin, champs, comte, rostand, portRoyal]
            w.legs += [
                ("Rue de Sèvres", sevres, fargue, 10), ("Cherche-Midi", midi, maine, 7),
                ("Boulevard du Montparnasse", fargue, V2(813, 1643), 13), ("Raspail", sevres, V2(813, 1643), 13),
                ("Rennes south", rennesSouth, station, 10), ("Notre-Dame-des-Champs", V2(600, 1023), V2(1262, 1765), 10),
                ("Luxembourg west", V2(1021, 839), comte, 9), ("Saint-Michel to Port-Royal", rostand, portRoyal, 13)
            ]
            w.tour += [rostand, portRoyal, vavin, station, fargue, sevres, rennesSouth]
            w.fast += [("Montparnasse", fargue, portRoyal), ("Raspail", sevres, V2(813, 1643)), ("Observatoire", michel, observation)]
            w.seat += [
                ("Sèvres", sevres, fargue, 300), ("Raspail", sevres, V2(813, 1643), 700), ("Montparnasse", fargue, portRoyal, 560),
                ("Guynemer", V2(1021, 839), comte, 220), ("Saint-Michel south", rostand, portRoyal, 350)
            ]
            w.homes += [(garden, fargue), (station, neuf), (observation, sevres)]
            // Rue de Rennes now continues through the old southern cut.
            w.rim.removeAll { $0.1 == V2(755, 805) }
            w.rim[0] = ("Boulevard Saint-Germain, west end", V2(759, 149), -2.57)
            w.rim += [
                ("Rue de Sèvres", V2(-202, 1048), -0.89), ("Raspail north", V2(590, 472), 2.98),
                ("Cherche-Midi", V2(1, 1208), -0.82), ("Rue du Montparnasse", V2(541, 1492), -0.51),
                ("Raspail south", V2(806, 1636), 0.51), ("Observatoire", V2(1312, 1888), 0.03),
                ("Rue Soufflot", V2(1669, 1001), 1.24)
            ]
            w.squares += [
                ("Fargue", -1, 4), ("Cherche-Midi", 1, 3), ("Babylone", 2, 1), ("Rennes south", 1, 5),
                ("Vavin", 3, 5), ("Luxembourg", 5, 4), ("Guynemer", 3, 4), ("Observatoire", 5, 7)
            ]
            w.stills += [
                ("palace", V2(1354, 1105), .pi, 0, 15, 0), ("basin", V2(1300, 1075), 2.3, 0, 11, 0),
                ("terrace", V2(1250, 985), 1.4, 0, 17, 0),
                ("garden_above", V2(1354, 1230), .pi, 75, 14, 0), ("observatory", V2(1340, 1400), 0, 0, 12, 0),
                ("montparnasse", V2(790, 1560), 1.2, 0, 16, 0), ("vavin", V2(900, 1230), 0.6, 0, 11, 0),
                ("sevres", V2(600, 500), 2.0, 0, 14, 0),
                ("rennes_south", V2(420, 1330), 2.6, 0, 18, 0), ("garden_night", V2(1354, 1105), .pi, 0, 22.5, 1)
            ]
        }
        return w
    }
}

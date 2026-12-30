import Foundation

/// The city's map files -> the game's plan file. See paris-import.sh for how to call it.
@main struct ParisImport {
    static func main() {
        let a = CommandLine.arguments
        func value(_ k: String, _ d: String) -> String { a.firstIndex(of: k).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } ?? d }
        guard let area = Area(rawValue: value("--area", "sixth")) else {
            print("Use --area first or --area sixth")
            exit(2)
        }
        let sixth = area == .sixth
        let proof = a.contains("proof"), data = value("--data", area.data), out = value("--out", ".out/paris"), quick = a.contains("quick")
        let t0 = DispatchTime.now().uptimeNanoseconds
        var last = t0, times: [String] = []
        func lap(_ s: String) {
            let t = DispatchTime.now().uptimeNanoseconds
            times.append(String(format: "%@ %.2f s", s, Double(t - last) / 1e9))
            last = t
            print(times.last!)
            fflush(stdout)
        }
        let old = sixth ? Source(value("--first-data", "data1")) : nil
        let t = Town(Source(data), area: area, outline: value("--outline", "area6.geojson"), original: old)
        let dir = value("--ign", "ign")
        var traffic: Traffic?
        if sixth {
            guard let roads = Source.read(dir + "/bdtopo-troncon_de_route-1.geojson")?.0 else { fatalError("Missing IGN roads") }
            traffic = Traffic(roads)
            do {
                t.gardens = try Gardens(dir, roads, t)
            } catch {
                print("Cannot load terrain: \(error)")
                exit(1)
            }
        }
        lap("reading")
        var original: Town?
        func make(_ t: Town, _ lap: (String) -> Void) -> [PlanTile] {
            t.gather()
            if let original, t.area == .sixth {
                // The released survey reconstructed missing pavement along a few
                // cut streets. Preserve its width where no new surface replaces it.
                t.streets += original.streets.filter {
                    $0.hand && $0.n <= -90000 && $0.kind == .walk && $0.rings[0].contains(where: Area.core)
                }
            }
            lap("survey")
            t.pull()
            if let original, t.area == .sixth {
                let plots = Dictionary(uniqueKeysWithValues: original.homes.map { ($0.id, $0) })
                for i in t.homes.indices {
                    let h = t.homes[i]
                    guard let old = plots[h.id], old.raw == h.raw, Area.core(R(middle(old.raw[0]))) else { continue }
                    t.homes[i].rings = old.rings
                }
            }
            lap("align")
            t.lay()
            lap("lay")
            t.fill()
            lap("fill")
            t.bank()
            lap("flat map")
            t.levels()
            lap("heights")
            t.build()
            lap("houses")
            t.network()
            lap("streets")
            t.furnish()
            t.restoreItems()
            t.gardens?.trees(t)
            lap("things")
            t.steer()
            t.exportNet()
            if t.area == .sixth, let traffic {
                t.traffic(traffic)
                t.rimStreets(traffic)
            }
            lap("driving lines")
            t.walkers()
            lap("walkers")
            return t.tiles()
        }
        let cache = URL(fileURLWithPath: value("--reference", ".out/paris/released.plan"))
        if let old {
            let first = Town(old, area: .first)
            if let released = District.released(cache) {
                t.district = released
                first.gather()
                first.pull()
            } else {
                let prior = make(first) { _ in }
                t.district = District(first.file, prior)
                first.drive = nil
                if !a.contains("--reference") {
                    try? Data(first.file.bytes(prior)).write(to: cache, options: .atomic)
                }
            }
            original = first
            lap("first district")
        }
        var tiles = make(t, lap)
        if proof {
            let lo = MM(t.proof.map(\.x).min()!, t.proof.map(\.y).min()!), hi = MM(t.proof.map(\.x).max()!, t.proof.map(\.y).max()!)
            tiles = tiles.filter { $0.lo.x < hi.x && $0.hi.x > lo.x && $0.lo.y < hi.y && $0.hi.y > lo.y }
        }
        let bytes = t.file.bytes(tiles), name = proof ? "paris-layout-proof" : "paris-layout"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let path = out + "/" + name + ".plan"
        do {
            try Data(bytes).write(to: URL(fileURLWithPath: path))
            try t.manual(data, bytes.count, tiles.count, dir, value("--first-data", "data1")).write(
                toFile: out + "/" + name + ".txt", atomically: true, encoding: .utf8)
        } catch {
            print("cannot write to \(out): \(error)")
            exit(1)
        }
        if !sixth && !proof && !a.contains("--reference") {
            try? Data(bytes).write(to: cache, options: .atomic)
        }
        lap("writing")
        let made = Double(last - t0) / 1e9
        print(
            String(
                format: "%@: %d bytes, %d tiles, made in %.1f s (%@)", path, bytes.count, tiles.count, made, times.joined(separator: ", ")))
        if quick { return }
        guard let back = PlanFile.open(URL(fileURLWithPath: path)) else {
            print("FAIL  the file cannot be read back")
            exit(1)
        }
        let c = Check(back, t)
        c.test(made < (sixth ? 120 : 60), String(format: "time: %.1f s", made))
        c.test(back.bytes(c.tiles) == bytes, "read back and written again: the same bytes")
        c.ground()
        c.slopes()
        if !proof {
            c.agree()
            c.yards()
            c.houses()
            c.streets()
            c.doors()
            c.things()
        } else {
            c.agree(true)
            c.things()
        }
        if !proof, let old = t.district {
            c.lines += t.trafficReport
            c.lines += old.compare(District(back, c.tiles))
        }
        print(c.lines.joined(separator: "\n"))
        fflush(stdout)
        let lo = MM(t.proof.map(\.x).min()!, t.proof.map(\.y).min()!), hi = MM(t.proof.map(\.x).max()!, t.proof.map(\.y).max()!)
        c.pictures(out, "proof", lo, hi, 2000)
        if !proof {
            c.pictures(
                out, "district", MM(t.box.map(\.x).min()!, t.box.map(\.y).min()!), MM(t.box.map(\.x).max()!, t.box.map(\.y).max()!), 2400)
        }
        if sixth && !proof {
            c.pictures(out, "garden", MM(970000, 745000), MM(1620000, 1365000), 2000)
            c.garden()
        }
        var r = ["Report of paris-import, " + (proof ? "proof piece" : "whole district"), "", "CHECKS, on the file as read back"]
        r += c.lines
        r += ["", "LISTS: STEPS INSIDE DOORS, BUILDINGS LEFT OUT, ROADWAY BESIDE THE NETWORK, HOUSES WITHOUT A WAY IN OF THEIR OWN"]
        r += c.more
        r += ["", "WHAT WAS DONE AND REPAIRED"]
        for q in t.log.counts {
            let n = String(q.1)
            r.append(String(repeating: " ", count: max(0, 9 - n.count)) + n + "  " + q.0)
        }
        r += ["", "PLACES"]
        for q in t.log.notes { r.append("  " + q.0 + ": " + q.1) }
        r += ["", "HOUSES WITH A REMARK"]
        for h in t.built where h.why != "" { r.append("  \(h.id) at \(Log.place(middle(h.rings[0]))): \(h.why)") }
        try? (r.joined(separator: "\n") + "\n").write(
            toFile: out + "/" + (proof ? "proof-report.txt" : "report.txt"), atomically: true, encoding: .utf8)
        print(c.bad == 0 ? "all checks passed" : "\(c.bad) CHECKS FAILED")
        exit(c.bad == 0 ? 0 : 1)
    }
}

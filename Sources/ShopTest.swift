import Foundation
import Metal
import simd

extension SelfTest {
    static func walkShops(_ town: Bool) {
        if town {
            guard let t = City.town else { return check(false, "town shops needs PANAME_TOWN=1") }
            begin()
            t.arrive(g.player.pos, whole: true)
            var bays = 0, kinds = Set<Int>(), walls = 0
            for tile in t.tiles.values {
                let base = V2(tile.origin.x, tile.origin.z)
                for front in tile.plans {
                    for item in front.plan.items where item.kind == .shop {
                        bays += 1
                        kinds.insert(item.trade)
                        let a = base + front.run.at(item.s, 1.8), b = base + front.run.at(item.s, -1.8)
                        if t.ray(a, b, item.foot + 1, item.foot + 1) < 1 { walls += 1 }
                    }
                }
            }
            check(bays > 0 && walls == bays, "town window walls \(walls)/\(bays) across \(kinds.count) trades in loaded tiles")
            log("Town has \(g.city.interiors.count) physical rooms. Window pictures have no walking or photo pass.")
        } else if City.town != nil {
            return check(false, "walk shops needs the street edition")
        }
        let list = g.city.interiors
        if !town { check(list.count == 18, "physical rooms \(list.count)/18") }
        guard !list.isEmpty else { return }
        let world = g.city.world
        let openings = list.filter { s in
            guard world.blds.indices.contains(s.host) else { return false }
            let b = world.blds[s.host], mesh = world.chunks[b.chunk]
            guard let p = b.painted else { return false }
            return p.lowerBound >= mesh.extra.upperBound - mesh.rasterOnly && !p.isEmpty
                && world.models[s.frontModel].trace?.blas != nil && world.models[s.roomModel].trace?.blas != nil
        }
        check(openings.count == list.count, "fronts open to the skyline and rays \(openings.count)/\(list.count)")
        let leaves = list.flatMap { g.city.doors[$0.door].leaves }
        let traced = leaves.filter { $0.geo.first?.trace?.blas != nil && $0.geo.last?.blend.count == 6 }
        check(traced.count == leaves.count, "moving leaves with one pane and a traced frame \(traced.count)/\(leaves.count)")
        let opal = list.reduce(0) { result, s in
            let geo = world.models[s.roomModel].lods[0]
            let vertices = (geo.vb.contents() + geo.vo).assumingMemoryBound(to: PV.self)
            return result + (0..<geo.vn).filter { vertices[$0].aux & 255 == UInt32(M.signal.rawValue) && vertices[$0].u < 0 }.count
        }
        check(Fit.lampSides >= 20 && opal > 0, "near lamps \(Fit.lampSides) sides, \(opal) glass vertices with rim shading")
        let frameBytes = leaves.reduce(0) { $0 + ($1.geo.last?.blas?.size ?? 0) }
        let splitBytes = list.reduce(0) { total, s in
            total + world.models[s.frontModel].lods[0].groups.count * MemoryLayout<Geo.Group>.stride
        }
        let bytes = list.reduce(0) { $0 + $1.grid.columns.count * MemoryLayout<SIMD2<UInt8>>.stride }
        check(bytes <= 10_000_000, "floor columns \(bytes) bytes")
        check(frameBytes + splitBytes < 10_000_000, "leaf tracing \(frameBytes) bytes, front groups \(splitBytes) bytes")
        let slowest = list.map { $0.grid.seconds * 1000 }.max() ?? 0
        check(slowest < 50, "longest individual floor projection \(slowest) ms")
        g.dayRate = 0
        g.sky.hour = 13
        let rig = GameRig(.hatch, g)
        rig.weather(false)
        // SHOP=cave,tabac looks at these alone
        let only = ProcessInfo.processInfo.environment["SHOP"].map { Set($0.split(separator: ",").map(String.init)) }
        if let only { requireNames(Array(only), list.map(\.name)) }
        if only == nil { for s in list { carAtShop(s, rig) } }
        for v in g.vehicles { v.node.removeFromParentNode() }
        g.vehicles = []
        g.input.clear()
        g.input.rt = 0
        g.player.vehicle = nil
        g.player.fig.node.isHidden = false
        g.player.hp = 100
        noHud = true
        for (i, s) in list.enumerated() where only?.contains(s.name) != false {
            let route = shopRoute(s)
            guard let target = route.last else {
                check(false, "\(s.name) has no service point")
                continue
            }
            shopHours(s)
            shopWalks(s, target, UInt64(i + 1))
            visitShop(s, route, 13)
            if s.room.times.to > 20 { visitShop(s, route, min(23, s.room.times.to - 0.25)) }
        }
        noHud = false
    }

    // Identify the first shape touched by the actual bumper, even if the solver backs off before the next tick.
    private static func carAtShop(_ s: ShopFloor, _ rig: GameRig) {
        let S = g.city.solids, out = s.room.out
        func drive(_ open: Bool) -> (Int, Float) {
            rig.fresh(s.world(V2(s.x, 4.6)), headingOf(-out), 5)
            let doors = g.life.doors
            doors.step(3)
            if open {
                doors.hold(s.door, 3)
                doors.step(0.4)
            }
            rig.press(0.55, 0, false, keys: false)
            var index = -1, z: Float = 10
            for _ in 0..<144 {
                rig.tick(1 / 120)
                let c = rig.car.c
                z = min(z, s.local(c.pos).y)
                if index >= 0 { continue }
                let o = Chassis.Outline.now(c)
                S.near(c.pos, o.R + 0.10) { i, _ in
                    var hits: [Chassis.Hit] = []
                    S.touch(o, c.pos - out * 0.04, c.fwd, i, -out * 0.04, &hits)
                    if hits.contains(where: { simd_dot($0.n, out) > 0.35 }) { index = i }
                }
            }
            return (index, z)
        }
        let shut = drive(false), open = drive(true)
        check(
            shut.0 >= 0 && shut.0 == open.0 && min(shut.1, open.1) > 1 && abs(shut.1 - open.1) < 0.03,
            "\(s.name) hatch shut/open collider \(shut.0)/\(open.0), nearest centre \(shut.1)/\(open.1) m")
        g.life.doors.step(4)
    }

    private static func shopHours(_ s: ShopFloor) {
        let d = g.life.doors
        g.player.pos = s.world(V2(s.x, 0.92))
        d.step(4)
        var errors = 0, open = 0
        for i in 0..<48 {
            g.sky.hour = Float(i) / 2
            let trades = g.life.trades(s.door)
            if trades { open += 1 }
            d.approach(s, -s.room.out)
            d.step(0.32)
            if abs(d.signFacing(s.door)) < 0.99 || d.closedSign(s.door) == trades || (s.opening > 0.99) != trades { errors += 1 }
            d.step(2)
        }
        check(errors == 0 && open > 0 && open < 48, "\(s.name) opening hours, lock and sign \(48-errors)/48, open \(Float(open)/2) h")
    }

    private static func shopWalks(_ s: ShopFloor, _ start: V2, _ seed: UInt64) {
        var r = RNG(7089 + seed), escaped = 0, exits = 0, hits = 0, steps = 0, overlaps = 0
        let saved = s.opening
        s.opening = 0
        let shut = s.sound(Room(), 1)
        s.opening = 1
        let open = s.sound(Room(), 1)
        check(
            shut.lowPass > open.lowPass && abs(shut.room.rt - 0.42) < 0.01,
            "\(s.name) room \(shut.room.rt) s, filter shut/open \(shut.lowPass)/\(open.lowPass), chime \(s.bell ? 1 : 0)")
        defer { s.opening = saved }
        for trial in 0..<200 {
            s.opening = trial % 2 == 0 ? 0 : 1
            var p = start, bearing = r.r(-.pi, .pi)
            for j in 0..<90 {
                bearing += j % 15 == 0 ? r.r(-.pi, .pi) : r.r(-0.3, 0.3)
                let q = p + headingVec(bearing) * 0.105, next = s.move(p, q)
                steps += 1
                if dist(q, next) > 0.001 {
                    hits += 1
                    bearing += r.r(1.5, 4.7)
                }
                if !s.clear(next, 0.299, s.opening) { overlaps += 1 }
                if next.y >= 0 {
                    let x = mix(p.x, next.x, -p.y / (next.y - p.y))
                    if abs(x - s.x) > s.half - 0.29 || s.opening == 0 { escaped += 1 }
                    exits += 1
                    break
                }
                if abs(next.x) > s.room.half - 0.29 || next.y < -s.room.d + 0.26
                    || (s.name == "disquaire" && next.x > 0.72 && next.y < -1.63)
                {
                    escaped += 1
                    break
                }
                p = next
            }
        }
        check(
            escaped == 0 && hits > 0 && overlaps == 0,
            "\(s.name) 200 walks, \(steps) steps, \(hits) contacts, \(overlaps) overlaps, \(exits) exits, \(escaped) escapes")
    }

    // Service points are measured from the front. The route back uses the same turns.
    static func shopRoute(_ s: ShopFloor) -> [V2] {
        let x = s.x
        switch s.name {
        case "boulangerie": return [V2(x + 0.032, -0.08), V2(x + 0.032, -0.68), V2(x, -1.94)]
        case "fromagerie": return [V2(x, -2.06)]
        case "cordonnier": return [V2(x, -1.52)]
        case "cafe": return [V2(x, -3.40)]
        case "bistrot": return [V2(x, -2.78)]
        case "tabac": return [V2(x, -0.89)]
        case "pharmacie": return [V2(x, -0.59)]
        case "mode": return [V2(x + 0.035, -0.18), V2(x + 0.035, -0.8), V2(x, -1.55)]
        case "tailleur": return [V2(x, -1.65), V2(1.27, -2.30)]
        case "fleuriste": return [V2(x + 0.025, -1.09), V2(1.26, -1.46), V2(1.00, -1.74), V2(0.68, -1.89), V2(-0.32, -2.20)]
        case "cave": return [V2(x, -1.43), V2(0.30, -1.93), V2(-1.00, -2.38)]
        case "disquaire": return [V2(x, -1.22), V2(-0.46, -1.36), V2(-0.46, -2.82)]
        case "opticien": return [V2(x, -1.25), V2(0.54, -1.45)]
        case "librairie": return [V2(x, -1.02), V2(0.04, -1.37), V2(0.04, -1.90)]
        case "vaisselle": return [V2(x, -1.54), V2(-1.38, -2.20)]
        case "primeur": return [V2(x, -1.60), V2(0.31, -2.58)]
        case "antiquaire": return [V2(x, -2), V2(1.10, -3.45)]
        case "chocolatier": return [V2(x, -1.83)]
        default: return []
        }
    }

    // Joint matrices are current after Life.flush. Node.world still describes the last rendered picture.
    private static func shopPeople(_ s: ShopFloor, _ route: [V2], _ expected: Int) {
        let people = g.peds.filter { !$0.removed && g.indoors($0.spot) && g.city.rooms[g.city.whose[$0.spot]].p == s.room.p }
        let till = route.last!, player = s.local(g.player.pos)
        let way = [V2(s.x, 0)] + route
        var strip: Float = 99, circle: Float = 99, gap: Float = 99, samples = 0
        func sample(_ m: simd_float4x4, _ at: V3 = .zero) {
            let v = m * V4(at, 1), p = s.local(V2(v.x, v.z))
            for i in 1..<way.count { strip = min(strip, dist(p, closestOnSeg(way[i - 1], way[i], p).0)) }
            circle = min(circle, dist(p, till))
            gap = min(gap, dist(p, player))
            samples += 1
        }
        let dt: Float = 1 / 60
        for _ in 0..<1200 {
            g.time += dt
            for p in people { g.tend(p, dt) }
            g.life.flush()
            for p in people {
                let f = p.fig, root = f.node.local
                if let b = f.scan {
                    let m = root * b.node.local
                    for i in b.spine + b.upper + [0] { sample(m, b.rig.spot(i)) }
                    for k in 0..<2 {
                        sample(m, b.wrist(k))
                        sample(m, b.elbow(k))
                        if let q = b.stand { sample(m, q.palm(b.rig, k)) }
                        if let a = b.limbs?.arms[k] {
                            for finger in a.fingers {
                                if let i = finger.last { sample(m, b.rig.spot(i)) }
                            }
                        }
                    }
                } else {
                    let hip = root * f.bones[0].local, trunk = hip * f.bones[1].local
                    sample(hip)
                    sample(trunk)
                    for i in [3, 5] {
                        let shoulder = trunk * f.bones[i].local, elbow = shoulder * f.bones[i + 1].local
                        sample(shoulder)
                        sample(elbow)
                        sample(elbow, V3(0, -0.36, 0))
                    }
                }
            }
        }
        check(
            people.count == expected && samples > 0 && strip >= 0.35 && circle >= 0.60 && gap >= 0.25,
            "\(s.name) 20 s, \(people.count)/\(expected) occupants, \(samples) joints, aisle/till/player min \(strip)/\(circle)/\(gap) m"
        )
    }

    private struct ShopView {
        var eye = g.scene.cam.pos, look = g.scene.cam.look, fov = g.scene.cam.fieldOfView
        let place = g.player.fig.node.simdPosition, turn = g.player.fig.node.simdOrientation
        let lights = g.scene.lights
        func apply() {
            let camera = g.scene.cam
            camera.pos = eye
            camera.look = look
            camera.fieldOfView = fov
            g.camPos = eye
            g.scene.lights = lights
            g.player.fig.node.simdPosition = place
            g.player.fig.node.simdOrientation = turn
            for p in g.peds where g.indoors(p.spot) { g.tend(p, 0) }
            g.unveil(eye)
        }
    }

    private static func shopPictures(_ s: ShopFloor, _ name: String, _ views: [ShopView], _ day: Bool) {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: big, height: tall, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        let target = GPU.need(GPU.dev.makeTexture(descriptor: desc))
        let street = views[2], hour = g.sky.hour
        defer {
            g.sky.hour = hour
            g.sky.weather(wet: g.wet, rain: g.rain)
            street.apply()
            r.survey = nil
        }
        func draw(_ wait: Bool) {
            autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: target, wait: wait) }
        }
        // Interleave both room views with the original pavement shot. Discard the first pictures after each camera jump.
        var samples = [[Double]](repeating: [], count: 3)
        for cycle in 0..<22 {
            for i in [0, 1, 0, 2] {
                views[i].apply()
                for _ in 0..<3 { draw(false) }
                draw(true)
                if cycle >= 2 { samples[i].append(r.gpuMS) }
            }
        }
        let ms = samples.map { a in a.sorted().prefix(a.count / 4).reduce(0, +) / Double(a.count / 4) }
        let delta = max(ms[1], ms[2]) - ms[0]
        check(
            samples.allSatisfy { $0.count >= 20 && $0.allSatisfy { $0 > 0 && $0.isFinite } } && delta <= 1.5,
            "\(name) \(big)x\(tall) GPU best quarter of \(samples.map(\.count)), pavement/counter/street \(ms) ms, delta \(delta) ms")
        guard day else { return }
        // Nothing may be missing outside: the same view again without leaving out what lies behind other houses or beside the window.
        // Compared in squares of 16 points, because every picture has its own grain.
        func squares() -> [V3] {
            // Keep the lights for this hour. The saved view carries the daytime list.
            for _ in 0..<40 { draw(false) }
            draw(true)
            var raw = [UInt8](repeating: 0, count: big * tall * 4)
            target.getBytes(&raw, bytesPerRow: big * 4, from: MTLRegionMake2D(0, 0, big, tall), mipmapLevel: 0)
            let across = big / 16, down = tall / 16
            var sum = [V3](repeating: .zero, count: across * down)
            for y in 0..<(down * 16) {
                for x in 0..<(across * 16) {
                    let k = (y * big + x) * 4
                    sum[y / 16 * across + x / 16] += V3(Float(raw[k]), Float(raw[k + 1]), Float(raw[k + 2])) / 256
                }
            }
            return sum
        }
        for h in [Float(13), 23] {
            g.sky.hour = h
            g.sky.weather(wet: g.wet, rain: g.rain)
            street.apply()
            g.atmosphere(0)
            let now = squares()
            Renderer.everything = true
            let all = squares()
            Renderer.everything = false
            let again = squares()
            let lost = now.indices.filter { simd_length(now[$0] - all[$0]) > 14 && simd_length(now[$0] - again[$0]) < 7 }
            check(
                lost.count <= 2,
                "\(s.name) \(h) h nothing missing outside the window, \(lost.count) of \(now.count) squares differ \(lost.prefix(6))")
            if lost.count > 2 {
                shot("lost_\(s.name)_\(Int(h))_game", 40)
                Renderer.everything = true
                shot("lost_\(s.name)_\(Int(h))_whole", 40)
                Renderer.everything = false
            }
        }
    }

    private static func visitShop(_ s: ShopFloor, _ route: [V2], _ hour: Float) {
        let P = g.player, start = V2(s.x, 1.66), dt: Float = 1 / 60, doors = g.life.doors
        let name = "shop_\(s.name)_" + (hour > 18 ? "night" : "day")
        let pictures = !blind && !out.isEmpty && out != "-"
        var photos = 0, views: [ShopView] = []
        func picture(_ label: String) {
            if pictures {
                shot(name + "_" + label, 12)
                if label != "02_half_open" { views.append(ShopView()) }
                if FileManager.default.fileExists(atPath: out + "/" + name + "_" + label + ".jpg") { photos += 1 }
            }
        }
        g.sky.hour = hour
        g.yaw = headingOf(-s.room.out)
        g.pitch = 0.12
        g.camDist = 3
        g.sinceMouse = 0
        P.pos = s.world(start)
        P.y = City.ground(P.pos) + g.curbHeight(P.pos)
        P.heading = g.yaw
        P.velocity = .zero
        P.vy = 0
        P.onGround = true
        P.side = nil
        P.drive.place(g.yaw)
        g.shop = g.findShop()
        g.placePlayer()
        g.shake = 0
        g.fresh = true
        for _ in 0..<12 { g.staff(P.pos) }
        g.fresh = false
        doors.step(4)
        var bad = 0, falls = 0, clips = 0, frames = 0, half = false, stuck: Float = 0, longest: Float = 0
        var close: Float = 99, far: Float = 0, rise: Float = 0, wide: Float = 1, guest: Float = 99
        let guests = g.city.whose.indices.compactMap { i -> V2? in
            g.city.rooms[g.city.whose[i]].p == s.room.p ? g.city.spots[i].p : nil
        }
        func frame(_ stick: V2) {
            let before = P.pos, f = headingVec(g.yaw)
            g.input.ly = simd_dot(stick, f)
            g.input.lx = simd_dot(stick, perp(f))
            g.time += dt
            g.control([], dt)
            doors.step(dt)
            g.camera(dt)
            for ped in g.peds where g.indoors(ped.spot) { g.tend(ped, dt) }
            g.life.flush()
            frames += 1
            let p = s.local(P.pos)
            if len(stick) > 0.05 && dist(before, P.pos) < 0.0005 { stuck += dt } else { stuck = 0 }
            longest = max(longest, stuck)
            if !P.onGround || P.y < s.room.y - 0.25 { falls += 1 }
            if let y = s.floor(P.pos) { rise = max(rise, abs(P.y - y)) }
            if !s.clear(p, 0.298, s.opening) { bad += 1 }
            for q in guests { guest = min(guest, dist(q, P.pos)) }
            let head = v3(P.pos, P.y + 1.62), lens = g.camPos
            if s.sight(head, lens, 0.055) < 1 { clips += 1 }
            if p.y < 0 {
                let length = simd_distance(head, lens)
                close = min(close, length)
                far = max(far, length)
            }
            if !half && s.opening >= 0.45 && s.opening < 0.60 {
                half = true
                picture("02_half_open")
            }
        }
        func go(_ to: V2) -> Bool {
            let target = s.world(to)
            for _ in 0..<430 {
                let d = target - P.pos
                if len(d) < 0.034 {
                    for _ in 0..<10 { frame(.zero) }
                    return true
                }
                frame(norm(d) * min(0.46, max(0.08, len(d) * 2)))
                if stuck > 1.5 { break }
            }
            log("\(name) stopped at \(s.local(P.pos)) walking to \(to)")
            return false
        }
        var prev = start
        for stop in route {
            let count = Int(ceil(dist(prev, stop) * 100))
            for i in 0...count {
                let q = mix2(prev, stop, Float(i) / Float(count))
                while wide > 0 && !s.clear(q, wide / 2, 1) { wide -= 0.001 }
            }
            prev = stop
        }
        for _ in 0..<24 { frame(.zero) }
        picture("01_pavement")
        let arrived = route.allSatisfy(go) && g.insideShop === s
        let miss = dist(s.local(P.pos), route.last!)
        for _ in 0..<84 { frame(.zero) }
        if hour == 13 { shopPeople(s, route, guests.count) }
        picture("03_counter")
        let turn = wrapPi(headingOf(s.world(V2(s.x, 0)) - P.pos) - g.yaw)
        for _ in 0..<90 {
            g.yaw = wrapPi(g.yaw + turn / 90)
            frame(.zero)
        }
        picture("04_street")
        if pictures { shopPictures(s, name, views, hour == 13) }
        let back = route.dropLast().reversed().allSatisfy(go) && go(start)
        for _ in 0..<96 { frame(.zero) }
        check(
            !s.hinges.isEmpty && s.lintel > 2 && s.sill > 0, "\(name) \(s.hinges.count) leaves, lintel \(s.lintel) m, sill \(s.sill) m deep"
        )
        check(
            arrived && back && miss < 0.06 && dist(s.local(P.pos), start) < 0.08 && longest < 1.5,
            "\(name) counter error \(miss) m, back \(dist(s.local(P.pos), start)) m, longest stop \(longest) s")
        check(falls == 0 && bad == 0 && rise < 0.025, "\(name) \(frames) frames, \(falls) falls, \(bad) overlaps, floor error \(rise) m")
        check(wide >= 0.749 && guest >= 0.52, "\(name) service aisle \(wide) m, nearest guest \(guest) m")
        check(clips == 0 && close > 0.18 && far < 2.5, "\(name) camera \(close)...\(far) m, \(clips) obstructed rays")
        check(
            half && s.opening == 0 && (!pictures || photos == 4), "\(name) half open \(half), final opening \(s.opening), \(photos) photos")
    }
}

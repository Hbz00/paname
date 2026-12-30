import Foundation
import simd

let walks = "Neutral HandsInPockets ArmsBehindBack ArmsFolded OnPhoneLeft OnPhoneRight Old WalkingStickLeft WalkingStickRight Heavyset Proud Rushed Elated Depressed CrowdAvoidance Followed LimpLeft LimpRight Strutting WiggleHips SwingShoulders PigeonToed DuckFoot LookUp BentForward Drunk Angry ArmsBySide LeanBack Monk Skip BigSteps".components(separatedBy:" ")
let runs = "Neutral Rushed Elated Proud Heavyset Old Followed Angry Strutting".components(separatedBy:" ")
let credits = """
100STYLE (2022)
Ian Mason, Sebastian Starke and Taku Komura
https://zenodo.org/record/8127870
Creative Commons Attribution 4.0 International (CC BY 4.0)
https://creativecommons.org/licenses/by/4.0/

Selected and cut recordings, straightened travel, closed loops, resampled at
30 Hz and retargeted to Paname's two Bip01 rigs. Adjusted foot and hand
contacts, annotated steps and gestures, and quantized local rotations.

"""

/// ScanPack and movement metadata share the top-level JSON object.
struct Pack: Encodable {
    var scan = ScanPack(), extra = StrideHeader(strides:[],axes:[:]), data = Data()
    func encode(to encoder: Encoder) throws { try scan.encode(to:encoder); try extra.encode(to:encoder) }
    mutating func add(_ fit: Fit, _ key: String, _ offset: Int, _ symmetric: Bool, log: Bool = true) {
        let b = fit.body, c = fit.recording.cut, n = c.count, style = fit.style
        let name = (b.sex == "m" ? "m_" : "")+style+"_"+c.kind
        let r = data.count
        func short(_ v: Float) -> Int16 { Int16((min(max(v,-1),1)*32767).rounded()) }
        let q = fit.rot.map { a in let v = a.vector; return SIMD4<Int16>(short(v.x),short(v.y),short(v.z),short(v.w)) }
        q.withUnsafeBytes { data.append(contentsOf:$0) }
        let p = data.count
        fit.root.flatMap { [$0.x,$0.y,$0.z] }.withUnsafeBytes { data.append(contentsOf:$0) }
        while data.count%16 != 0 { data.append(0) }
        scan.clips.append(ScanPack.Clip(name:name,fps:30,frames:n+1,bones:b.names,rot:r,root:p,loop:c.loop))
        let duration = Float(n)/30, v = simd_length(flat(fit.root[n]-fit.root[0]))/duration*0.90/b.leg
        func times(_ k: Int) -> [Footfall] { c.feet[k].map { Footfall(heel:Float($0.a)/30,toe:Float($0.b)/30) } }
        let meta = StrideInfo(name:name,style:style,kind:c.kind,speed:v,duration:duration,
                              left:times(0),right:times(1),hands:hands(style),mirror:symmetric,
                              source:key,first:offset+c.a*2,last:offset+c.b*2,turnDegrees:c.turn,foot:c.foot)
        extra.axes[b.sex] = b.axes; extra.strides.append(meta)
        if log { print(String(format:"%@  %d..%d  %.2fs  %.3fm/s  %d/%d contacts",name,meta.first,meta.last,duration,v,meta.left.count,meta.right.count)) }
    }
    func bytes() throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
        let h = try e.encode(self)
        var d = ScanPack.magic, n = UInt64(h.count).littleEndian
        withUnsafeBytes(of:&n) { d.append(contentsOf:$0) }; d.append(h)
        while d.count%ScanPack.page != 0 { d.append(0) }
        d.append(data); guard d.count <= 12000000 else { throw Bad("pack over 12 MB") }
        return d
    }
}

func bodies() throws -> [Body] {
    let f = try FileHandle(forReadingFrom:URL(fileURLWithPath:"scans/scans.pack")); defer { try? f.close() }
    guard let h = try f.read(upToCount:16), h.count == 16, h.prefix(8) == ScanPack.magic else { throw Bad("scans.pack") }
    let n = h.withUnsafeBytes { $0.loadUnaligned(fromByteOffset:8,as:UInt64.self) }
    guard n <= 32000000, let d = try f.read(upToCount:Int(n)) else { throw Bad("scans header") }
    let scan = try JSONDecoder().decode(ScanPack.self,from:d)
    return try ["f08","m08"].map { name in
        guard let m = scan.models.first(where: { $0.name == name }) else { throw Bad(name) }
        return try Body(m)
    }
}

/// A join must survive shoe fitting and quantization on both bodies.
func review(_ fit: Fit, _ name: String, _ library: Strides, check: Bool = true, pictures: Bool = false, log: Bool = true) throws -> Bool {
    guard let (q,p) = library.samples(name), let info = library.info[name] else { throw Bad(name) }
    let n = fit.body.names.count
    let poses = p.indices.map { fit.body.world(p[$0],q[($0*n)..<($0*n+n)]) }
    if pictures { try strip(name,fit,poses) }
    if !check { return true }
    return verify(fit,info,poses,q,library,log:log)
}

/// Recordings for one style. The two possible 30 Hz sample grids share the same source clock.
struct Source {
    var key: String, offset: Int, take: Take
}
struct Choice {
    var source: Source, path: PathFrames, cut: Cut
}

func run() throws {
    let args = CommandLine.arguments, opts = Set(args.dropFirst(2))
    guard args.count >= 2, opts.isSubset(of:["--odd","--check","--pictures"]) else { throw Bad("expected DATASET [--check] [--pictures] [--odd]") }
    let dir = URL(fileURLWithPath:args[1]), tables = try Tables(dir), rigs = try bodies()
    let fm = FileManager.default, pictures = opts.contains("--pictures"), check = opts.contains("--check")
    var pack = Pack(), tests = [Fit]()
    pack.scan.credits = [credits]
    let odd = opts.contains("--odd")
    for style in odd ? ["Kick","Cat"] : walks+["Akimbo","StartStop"] {
        guard let symmetric = tables.mirror[style], fm.fileExists(atPath:dir.appendingPathComponent(style).path) else { print("missing",style); continue }
        var bias: Float = 0, changes = [Choice]()
        func readTake(_ code: String) throws -> Source? {
            let key = style+"_"+code
            guard let range = tables.cuts[key] else { return nil }
            guard fm.fileExists(atPath:dir.appendingPathComponent(style+"/"+key+".bvh").path) else { print("missing",key); return nil }
            do { return Source(key:key,offset:range.lowerBound,take:try Take.load(dir,style,key,range)) }
            catch { throw Bad("\(key): \(error)") }
        }
        let mixed = try ["TR1","TR2","TR3"].compactMap(readTake)
        func add(_ choices: [Choice], _ kind: String) throws -> Bool {
            for (i,choice) in choices.sorted(by:{ $0.cut.cost < $1.cut.cost }).enumerated() {
                let cut = choice.cut, src = choice.source, rec = Recording(choice.path,cut)
                for even in cut.loop ? [true,false] : [false] {
                    let fits = rigs.map { Fit($0,src.take,rec,style,smoothSeam:even) }
                    var trial = Pack()
                    for fit in fits { trial.add(fit,src.key,src.offset,symmetric,log:false) }
                    guard let lib = try Strides(trial.bytes()) else { throw Bad(src.key) }
                    let ok = try zip(fits,trial.scan.clips).allSatisfy { try review($0,$1.name,lib,log:false) }
                    if !ok { continue }
                    print("selected",src.key,kind,i+1,"of",choices.count,"phase",cut.phase,"width",cut.loop ? cut.width : 0)
                    for fit in fits {
                        pack.add(fit,src.key,src.offset,symmetric)
                        if check || pictures { tests.append(fit) }
                    }
                    return true
                }
            }
            return false
        }
        func loops(_ src: Source, _ kind: String) -> [Choice] {
            var choices = [Choice]()
            for offset in 0...1 {
                let path = PathFrames(src.take,kind,offset)
                var s = src; s.offset += offset
                let cuts = path.loops(kind,s.key,&bias,offset)
                choices += cuts.map { Choice(source:s,path:path,cut:$0) }
            }
            return choices
        }
        func transitions(_ src: Source, _ turns: Bool) {
            let path = PathFrames(src.take,"")
            changes += path.transitions(bias,style,turns:turns).map { Choice(source:src,path:path,cut:$0) }
        }
        if style == "StartStop" {
            if let src = try readTake("FW") { _ = loops(src,"walk") }
            print("drop StartStop start stop turn - generic single shuffles")
            continue
        }
        var jobs = [("FW","walk")]
        if odd || runs.contains(style) { jobs.append(("FR","run")) }
        jobs.append(("ID","idle"))
        if odd || ["Neutral","CrowdAvoidance"].contains(style) { jobs += [("BW","back_walk"),("BR","back_run"),("SW","side_walk"),("SR","side_run")] }
        for (code,kind) in jobs {
            guard let src = try readTake(code) else { print("no cut",style,code); continue }
            if kind == "idle" {
                let path = PathFrames(src.take,kind)
                let choices = path.idle().map { [Choice(source:src,path:path,cut:$0)] } ?? []
                if try !add(choices,kind) { print("drop",style,kind,"no standing loop") }
            } else {
                var choices = loops(src,kind)
                if style != "Akimbo" {
                    if kind == "run" { for take in mixed { choices += loops(take,kind) } }
                    var found = try add(choices,kind)
                    if !found && kind == "walk" {
                        choices = mixed.flatMap { loops($0,kind) }
                        found = try add(choices,kind)
                    }
                    if !found { print("drop",style,kind,"no eligible loop across takes") }
                }
                if code == "FW" { transitions(src,false) }
            }
        }
        for src in mixed { transitions(src,true) }
        for kind in ["start","stop","turn"] {
            let candidates = changes.filter { $0.cut.kind == kind }
            if try !add(candidates,kind) { print("drop",style,kind,"no usable styled",kind == "turn" ? "turn" : "forward pause") }
        }
    }
    guard !pack.scan.clips.isEmpty else { throw Bad("no clips") }
    let d = try pack.bytes()
    guard let library = Strides(d) else { throw Bad("cannot read back pack") }
    let out = URL(fileURLWithPath:opts.contains("--odd") ? ".out/odd" : "movement")
    try fm.createDirectory(at:out,withIntermediateDirectories:true)
    try credits.write(to:out.appendingPathComponent("CREDITS.txt"),atomically:true,encoding:.utf8)
    try d.write(to:out.appendingPathComponent("strides.pack"),options:.atomic)
    print("\(pack.scan.clips.count) clips, \(d.count) bytes")
    var failures = 0
    for (fit,clip) in zip(tests,pack.scan.clips) {
        if try !review(fit,clip.name,library,check:check,pictures:pictures) { failures += 1 }
    }
    if check { print("\(tests.count-failures)/\(tests.count) passed") }
    if failures > 0 { throw Bad("\(failures) clips failed checks") }
}
do { try run() } catch { FileHandle.standardError.write(Data("strides: \(error)\n".utf8)); exit(1) }

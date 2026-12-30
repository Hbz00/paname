import Foundation
import simd

typealias V = SIMD3<Float>
typealias Q = simd_quatf
let X = V(1,0,0), Y = V(0,1,0), Z = V(0,0,1), I = Q(angle: 0, axis: Y), rad = Float.pi / 180
func flat(_ v: V) -> V { V(v.x,0,v.z) }
func unit(_ v: V, _ fallback: V = Z) -> V { simd_length_squared(v) > 1e-10 ? simd_normalize(v) : fallback }
func yaw(_ v: V) -> Float { atan2(v.x,v.z) }
func angle(_ a: Q, _ b: Q) -> Float { let q = a.inverse * b; return 2 * atan2(simd_length(q.imag),abs(q.real)) }
func smooth(_ x: Float) -> Float { let a = min(max(x,0),1); return a*a*(3-2*a) }
func mix(_ a: V, _ b: V, _ x: Float) -> V { a + (b-a)*x }
struct Bad: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }

/// Only regular files below the given directory. Bound the read even if the size changes.
func read(_ base: URL, _ path: String, _ limit: Int) throws -> Data {
    var u = base
    for part in path.split(separator: "/") {
        u.appendPathComponent(String(part))
        let attr = try FileManager.default.attributesOfItem(atPath: u.path)
        guard attr[.type] as? FileAttributeType != .typeSymbolicLink else { throw Bad("link in \(path)") }
    }
    let fd = open(u.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw Bad("cannot open \(path)") }
    let f = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? f.close() }
    var s = stat()
    guard fstat(fd,&s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, s.st_size <= limit,
          let d = try f.read(upToCount: limit+1), d.count == s.st_size else { throw Bad("bad size/type in \(path)") }
    return d
}

/// Fixed columns of the two 100STYLE tables. Only names in the converter's list become paths.
struct Tables {
    let codes = ["BR","BW","FR","FW","ID","SR","SW","TR1","TR2","TR3"]
    var cuts = [String: Range<Int>](), mirror = [String: Bool]()
    init(_ dir: URL) throws {
        func rows(_ path: String, _ header: [String]) throws -> [[String]] {
            guard let s = String(data: try read(dir,path,262144),encoding: .utf8) else { throw Bad(path) }
            let a = s.split(whereSeparator: \.isNewline).map { $0.split(separator: ",",omittingEmptySubsequences: false).map(String.init) }
            guard a.first == header, a.count <= 512, a.allSatisfy({ $0.count == header.count && !$0[0].isEmpty && $0[0].count <= 64 }) else { throw Bad(path) }
            return Array(a.dropFirst())
        }
        for a in try rows("Dataset_List.csv",["Style Name","Description","Stochastic","Symmetric","Notes"]) {
            guard mirror[a[0]] == nil, ["Yes","No"].contains(a[3]) else { throw Bad("bad style \(a[0])") }
            mirror[a[0]] = a[3] == "Yes"
        }
        for a in try rows("Frame_Cuts.csv",["STYLE_NAME"] + codes.flatMap { [$0+"_START",$0+"_STOP"] }) {
            for (i,c) in codes.enumerated() {
                let lo = a[1+i*2], hi = a[2+i*2], key = a[0]+"_"+c
                if lo == "N/A" && hi == "N/A" { continue }
                guard let l = Int(lo), let h = Int(hi), l >= 0, h > l, h <= 60000, cuts[key] == nil else { throw Bad("bad cut \(key)") }
                cuts[key] = l..<h
            }
        }
    }
}

/// BVH channels in file order. The five End Sites have offsets only.
let sourceNames = "Hips Chest Chest2 Chest3 Chest4 Neck Head RightCollar RightShoulder RightElbow RightWrist LeftCollar LeftShoulder LeftElbow LeftWrist RightHip RightKnee RightAnkle RightToe LeftHip LeftKnee LeftAnkle LeftToe".components(separatedBy:" ")
let parents = [-1,0,1,2,3,4,5,4,7,8,9,4,11,12,13,0,15,16,17,0,19,20,21]
let legs = [19,15], arms = [11,7]
struct Pose { var p: [V], q: [Q] }

/// Strict decimal reader for the fixed BVH dialect, one motion row per frame.
private struct Reader {
    let b: UnsafeBufferPointer<UInt8>
    var i = 0
    mutating func space(_ lines: Bool = true) {
        while i < b.count && (b[i] == 32 || b[i] == 9 || (lines && (b[i] == 10 || b[i] == 13))) { i += 1 }
    }
    mutating func word(_ s: String) throws {
        space()
        guard b[i...].starts(with: s.utf8) else { throw Bad("expected \(s) at \(i)") }
        i += s.utf8.count
        guard i == b.count || [9,10,13,32].contains(b[i]) else { throw Bad("bad token at \(i)") }
    }
    mutating func number(_ limit: Float, integer: Bool = false) throws -> Float {
        space(false); let start = i
        let neg = i < b.count && b[i] == 45
        if neg { i += 1 }
        var a = 0.0, scale = 1.0, point = false, digits = 0
        while i < b.count && i-start < 18 {
            let v = b[i]
            if v == 46 && !point && !integer { point = true }
            else if v >= 48 && v <= 57 { a = 10*a + Double(v-48); digits += 1; if point { scale *= 10 } }
            else { break }
            i += 1
        }
        guard digits > 0, a <= Double(limit)*scale, i == b.count || [9,10,13,32].contains(b[i]) else { throw Bad("bad number at \(start)") }
        return Float((neg ? -a : a)/scale)
    }
    mutating func line() throws {
        space(false)
        if i < b.count && b[i] == 13 { i += 1 }
        if i < b.count { guard b[i] == 10 else { throw Bad("bad frame width at \(i)") }; i += 1 }
    }
    mutating func offset() throws -> V { try word("OFFSET"); return try V(number(60),number(60),number(60))*0.01 }
    mutating func joint(_ j: Int, _ t: inout [V]) throws {
        try word(j == 0 ? "ROOT" : "JOINT"); try word(sourceNames[j]); try word("{")
        let v = try offset()
        guard j == 0 ? v == .zero : simd_length(v) > 0.01 && simd_length(v) < 0.55 else { throw Bad("bad offset") }
        t.append(v); try word("CHANNELS")
        for s in j == 0 ? ["6","Xposition","Yposition","Zposition"] : ["3"] { try word(s) }
        for s in ["Yrotation","Xrotation","Zrotation"] { try word(s) }
        if [6,10,14,18,22].contains(j) {
            try word("End"); try word("Site"); try word("{"); _ = try offset(); try word("}")
        }
        for k in parents.indices where parents[k] == j { try joint(k,&t) }
        try word("}")
    }
    mutating func parse(_ range: Range<Int>) throws -> Take {
        var t = [V](), poses = [Pose]()
        try word("HIERARCHY"); try joint(0,&t); try word("MOTION"); try word("Frames:")
        let n = Int(try number(60000,integer:true))
        try word("Frame"); try word("Time:")
        guard abs(try number(1) - 1/60) < 0.000001, n >= range.upperBound, range.count >= 60,
              t[19].x > 0, t[15].x < 0, t[12].x > 0, t[8].x < 0,
              legs.allSatisfy({ t[$0+1].y < -0.3 && t[$0+2].y < -0.3 && t[$0+3].z > 0.1 }) else { throw Bad("bad times or skeleton") }
        try line()
        for f in 0..<n {
            let root = try V(number(10000),number(400),number(10000))*0.01
            var p = [V](), q = [Q]()
            for j in parents.indices {
                let a = try number(3600)*rad, x = try number(3600)*rad, z = try number(3600)*rad
                if !range.contains(f) { continue }
                let k = parents[j], u = k < 0 ? I : q[k]
                p.append(k < 0 ? root : p[k]+u.act(t[j]))
                q.append(simd_normalize(u * Q(angle:a,axis:Y) * Q(angle:x,axis:X) * Q(angle:z,axis:Z)))
            }
            try line()
            if !p.isEmpty {
                guard simd_distance(poses.last?.p[0] ?? root,root) < 0.4 else { throw Bad("root discontinuity \(f)") }
                poses.append(Pose(p:p,q:q))
            }
        }
        space(); guard i == b.count else { throw Bad("trailing data") }
        return Take(t:t,frames:poses)
    }
}

struct Take {
    var t: [V], frames: [Pose]
    var leg: Float { simd_length(t[20])+simd_length(t[21]) }
    static func load(_ dir: URL, _ style: String, _ key: String, _ range: Range<Int>) throws -> Take {
        try read(dir,style+"/"+key+".bvh",48000000).withUnsafeBytes {
            var r = Reader(b:$0.bindMemory(to:UInt8.self)); return try r.parse(range)
        }
    }
}

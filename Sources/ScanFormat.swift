import Foundation

/// Layout of `scans.pack`: magic, header length, JSON header, then one block of data. Written by tools/pack, read by Scans.swift.
struct ScanPack: Codable {
    static let magic = Data("PANSCAN1".utf8), page = 16384
    // one offset per mip level, ASTC 4x4
    struct Tex: Codable { var name: String, w: Int, h: Int, srgb: Bool, off: [Int], len: [Int], mean: [Float] }
    struct Mat: Codable {
        var name: String, game: String?, alb = -1, nrm = -1, emi = -1, scale: Float = 1, rough: Float = 0.5, metal: Float = 0,
            bump: Float = 1, relief: Float = 0, coat: Float = 0, sss: Float = 0, emis: Float = 0, flags: [String] = []
    }
    struct Lod: Codable { var dist: Float, v: Int, vn: Int, skin: Int, i: Int, opaque: Int, cut: Int, blend: Int }
    struct Bone: Codable { var name: String, parent: Int, t: [Float], r: [Float], inv: [Float] }
    struct Mdl: Codable { var name: String, lods: [Lod], trace: Int, shadow: Float, bones: [Bone], lo: [Float], hi: [Float] }
    // rot: 4 x int16 per bone per frame; root: 3 floats per frame
    struct Clip: Codable { var name: String, fps: Float, frames: Int, bones: [String], rot: Int, root: Int, loop: Bool }
    var textures: [Tex] = [], materials: [Mat] = [], models: [Mdl] = [], clips: [Clip] = [], uses: [String: String] = [:],
        credits: [String] = [], honest: Bool?  // honest: colour is right where the fourth channel is 0 too, see ScanMend
}

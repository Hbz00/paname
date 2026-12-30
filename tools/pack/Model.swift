import Foundation
import simd

/// What the readers produce: one triangle soup in metres, y up, with its materials, bones and movements.
struct IMat { var name = "", color: Pic?, normal: Pic?, rough: Pic?, metal: Pic?, occ: Pic?, opacity: Pic?, specular: Pic?, emissive: Pic?
    var tint = V4(1, 1, 1, 1), roughness: Float = 0.8, metallic: Float = 0, cut = false, blend = false, coat: Float = 0, twoSided = false }
/// a picture and the channel to read when only one is wanted
struct Pic: Hashable { var url: URL?, data: Data?, ch = 0 }
struct IBone { var name: String, parent: Int, t: V3, r: simd_quatf, s: V3, inv: simd_float4x4 }
struct IClip { var name: String, fps: Float, bones: [String], rot: [[simd_quatf]], root: [V3], loop = true }        // rot[bone][frame]
struct IMesh {
    var p: [V3] = [], n: [V3] = [], t: [V2] = [], c: [V3] = [], j: [SIMD4<UInt16>] = [], w: [V4] = [], idx: [UInt32] = [], mat: [Int] = [], dye: [Bool] = []      // mat: one per triangle
    var tris: Int { idx.count / 3 }
}
struct IModel { var mesh = IMesh(), mats: [IMat] = [], bones: [IBone] = [], clips: [IClip] = [] }

func mat4(_ t: V3, _ r: simd_quatf, _ s: V3) -> simd_float4x4 { var m = simd_float4x4(r); m.columns.0 *= s.x; m.columns.1 *= s.y; m.columns.2 *= s.z; m.columns.3 = V4(t, 1); return m }
func xform(_ m: simd_float4x4, _ p: V3) -> V3 { let q = m * V4(p, 1); return V3(q.x, q.y, q.z) }
func upper(_ m: simd_float4x4) -> simd_float3x3 { simd_float3x3(V3(m.columns.0.x, m.columns.0.y, m.columns.0.z), V3(m.columns.1.x, m.columns.1.y, m.columns.1.z), V3(m.columns.2.x, m.columns.2.y, m.columns.2.z)) }
func unscaled(_ m: simd_float4x4) -> (V3, simd_quatf, V3) {
    var u = upper(m); let s = V3(simd_length(u.columns.0), simd_length(u.columns.1), simd_length(u.columns.2)); u.columns.0 /= max(s.x, 1e-9); u.columns.1 /= max(s.y, 1e-9); u.columns.2 /= max(s.z, 1e-9)
    if simd_determinant(u) < 0 { u.columns.0 *= -1 }
    return (V3(m.columns.3.x, m.columns.3.y, m.columns.3.z), simd_normalize(simd_quatf(u)), s) }
struct Fail: Error, CustomStringConvertible { var description: String; init(_ s: String) { description = s } }

/// stands in for the game's skeleton player, which the packer does not need
final class Rig {}

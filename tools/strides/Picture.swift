import simd
import Foundation
import CoreGraphics
import ImageIO

/// Software bitmap, twelve pairs per view. Grey is the take, blue left, orange right.
func strip(_ name: String, _ fit: Fit, _ frames: [Pose]) throws {
    let folder = URL(fileURLWithPath:".out/strips")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    let url = folder.appendingPathComponent(name+".png")
    let w = 12*320, h = 520
    guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Bad(name) }
    func color(_ hex: Int) -> CGColor { CGColor(red:CGFloat(hex>>16)/255,green:CGFloat(hex>>8 & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1) }
    ctx.setFillColor(color(0xfafaf7)); ctx.fill(CGRect(x:0,y:0,width:w,height:h)); ctx.setLineCap(.round)
    let b = fit.body
    for col in 0..<12 {
        let i = col*(frames.count-1)/(fit.recording.cut.loop ? 12 : 11)
        let x = CGFloat(col*320)
        for side in [true,false] {
            let y: CGFloat = side ? 280 : 20
            ctx.setStrokeColor(color(0xd7dad6)); ctx.setLineWidth(1)
            ctx.strokeLineSegments(between:[CGPoint(x:x+5,y:y),CGPoint(x:x+315,y:y)])
            for raw in [true,false] {
                let f = raw ? fit.recording.original[i] : frames[i], parent = raw ? parents : b.parent
                let scale: CGFloat = raw ? 114*CGFloat(fit.scale) : 114
                func at(_ p: V) -> CGPoint {
                    let d = p-f.p[0]
                    return CGPoint(x:x+(raw ? 80 : 240)+CGFloat(side ? d.z : d.x)*scale,y:y+CGFloat(p.y)*scale)
                }
                func line(_ a: V,_ z: V,_ col: Int) {
                    let c = color(raw ? 0x999fa5 : col)
                    ctx.setStrokeColor(c); ctx.setFillColor(c); ctx.setLineWidth(3.5)
                    ctx.strokeLineSegments(between:[at(a),at(z)])
                    let p = at(z); ctx.fillEllipse(in:CGRect(x:p.x-2.7,y:p.y-2.7,width:5.4,height:5.4))
                }
                for j in 1...22 {
                    let c = j < 7 ? 0x243746 : ((11...14).contains(j) || j >= 19 ? 0x007fab : 0xcc5828)
                    line(f.p[parent[j]],f.p[j],c)
                    if j == 6 {
                        let q = raw ? f.q[j] : f.q[j]*b.rest[j].inverse, p = f.p[j]+q.act(Y*0.09)
                        line(f.p[j],p,c); line(p,p+q.act(Z*0.105),c)
                        let h = at(p); ctx.setLineWidth(2); ctx.strokeEllipse(in:CGRect(x:h.x-9,y:h.y-11,width:18,height:22))
                    }
                    if j == 14 || j == 10 {
                        let q = raw ? f.q[j] : f.q[j]*b.rest[j].inverse
                        line(f.p[j],f.p[j]+q.act(X*Float(j == 14 ? 0.12 : -0.12)),c)
                    }
                    if j == 18 || j == 22 {
                        let q = raw ? f.q[j] : f.q[j]*b.rest[j].inverse
                        line(f.p[j],f.p[j]+q.act(Z*Float(raw ? 0.045 : 0.072)),c)
                    }
                }
            }
        }
    }
    guard let image = ctx.makeImage(), let d = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil) else { throw Bad(name) }
    CGImageDestinationAddImage(d,image,nil)
    guard CGImageDestinationFinalize(d) else { throw Bad(name) }
}

import Foundation
import CoreGraphics
import ImageIO
import CoreText

// Inverse projection keeps a constant number of samples per metre on the wall.
// Black outside the camera is deliberately left empty, including above a forward shot.
struct Camera {
    var x, z, yaw, eye, up: Double
}
struct Plane {
    let ax, az, bx, bz, width, height: Double
    func point(_ u: Double) -> SIMD2<Double> {
        SIMD2(ax + (bx - ax) * u / width, az + (bz - az) * u / width)
    }
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let photo = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
let w = photo.width, h = photo.height
func canvas(_ w: Int, _ h: Int) -> CGContext {
    CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
}
let source = canvas(w, h)
source.draw(photo, in: CGRect(x: 0, y: 0, width: w, height: h))
let pixels = source.data!.assumingMemoryBound(to: UInt32.self)
let rad = Double.pi / 180
struct View {
    var c: Camera
    let fov: Double
    let p: Plane
    func sample(_ u: Double, _ v: Double) -> UInt32 {
        let d = p.point(u) - SIMD2(c.x, c.z)
        let a = c.yaw * rad, b = c.up * rad
        let r = d.x * cos(a) + d.y * sin(a), f = d.x * sin(a) - d.y * cos(a)
        let y = (v - c.eye) * cos(b) - f * sin(b), z = f * cos(b) + (v - c.eye) * sin(b)
        let i, j: Int
        if fov == 360 {
            i = Int((0.5 + atan2(r, z) / (2 * Double.pi)) * Double(w)) % w
            j = Int((0.5 - atan2(y, hypot(r, z)) / Double.pi) * Double(h))
        } else {
            if z < 0.1 { return 0 }
            let k = Double(w) * 0.5 / tan(fov * rad / 2) / z
            i = w / 2 + Int(k * r)
            j = h / 2 - Int(k * y)
        }
        return i >= 0 && i < w && j >= 0 && j < h ? pixels[j * w + i] | 0xff000000 : 0
    }
    func diff(_ a: UInt32, _ b: UInt32) -> Double {
        if a == 0 || b == 0 { return 0 }
        return min(60, abs(Double((a >> 8) & 255) - Double((b >> 8) & 255)))
    }
    // A long straight edge should stay sharp when several rows or columns are averaged.
    // Corners and roof have explicit support. Interior ledges help where a corner is hidden.
    func score(_ start: Camera) -> Double {
        var edges = 0.0, courses = 0.0, eaves = 0.0
        let n = 24
        for i in 0..<n {
            let t = (Double(i) + 0.5) / Double(n)
            let u = t * p.width, v = 1 + t * (p.height - 1)
            for x in [0, p.width] { edges += diff(sample(x - 0.14, v), sample(x + 0.14, v)) }
            edges += diff(sample(u, -0.12), sample(u, 0.12))
            eaves += diff(sample(u, p.height - 0.18), sample(u, p.height + 0.18))
        }
        for j in 0..<50 {
            let v = Double(j) * p.height / 50.0
            var s = 0.0
            for i in 0..<16 {
                let u = (Double(i) + 0.5) * p.width / 16
                s += diff(sample(u, v - 0.09), sample(u, v + 0.09))
            }
            courses += s * s
        }
        let shift = hypot(c.x - start.x, c.z - start.z)
        return edges / 72 + eaves / 24 + courses / 220000 - 0.65 * shift * shift - 0.018 * pow(c.yaw - start.yaw, 2) - 0.12
            * pow(c.up - start.up, 2)
    }
    mutating func fit() {
        let start = c
        // Search heading independently of GPS. The panorama seam can be well off the road axis.
        func alignment(_ angle: Double) -> Double {
            var trial = self
            trial.c.yaw = angle
            var sum = 0.0
            for i in 1...140 {
                let v = p.height * Double(i) / 140
                var row = 0.0
                for j in 0..<36 {
                    let u = (Double(j) + 0.5) * p.width / 36
                    let a = trial.sample(u, v - 0.08), b = trial.sample(u, v + 0.08)
                    if a != 0 && b != 0 { row += Double(Int((a >> 8) & 255) - Int((b >> 8) & 255)) }
                }
                sum += row * row
            }
            return sum / (1 + pow((angle - start.yaw) / 22, 2))
        }
        var high = 0.0
        for i in -24...24 {
            let yaw = start.yaw + Double(i)
            let value = alignment(yaw)
            if value > high {
                high = value
                c.yaw = yaw
            }
        }
        let aligned = c
        var best = score(aligned)
        // Distance normal to the wall controls the ruler. A coarse Cartesian
        // search can step over the entire cornice on a narrow street.
        let len = hypot(p.bx - p.ax, p.bz - p.az)
        let nx = (p.az - p.bz) / len, nz = (p.bx - p.ax) / len
        let distance = (c.x - p.ax) * nx + (c.z - p.az) * nz
        for step in -36...36 {
            let move = Double(step) * 0.06
            if distance + move < 1 { continue }
            var q = aligned
            q.x += move * nx
            q.z += move * nz
            let val = View(c: q, fov: fov, p: p).score(aligned)
            if val > best {
                best = val
                c = q
            }
        }
        for scale in [1.0, 0.35, 0.12] {
            let old = c
            for i in -2...2 {
                for j in -2...2 {
                    for k in -2...2 {
                        let q = Camera(
                            x: old.x + Double(i) * scale * 0.85, z: old.z + Double(j) * scale * 0.85,
                            yaw: old.yaw + Double(k) * scale * 0.7, eye: c.eye, up: c.up)
                        if (q.x - p.ax) * nx + (q.z - p.az) * nz < 1 || hypot(q.x - start.x, q.z - start.z) > 3 { continue }
                        let val = View(c: q, fov: fov, p: p).score(aligned)
                        if val > best {
                            c = q
                            best = val
                        }
                    }
                }
            }
            let pitch = c.up
            for i in -4...4 {
                var q = c
                q.up = pitch + Double(i) * scale * 0.35
                let val = View(c: q, fov: fov, p: p).score(aligned)
                if val > best {
                    c = q
                    best = val
                }
            }
        }
    }
}
func ruler(_ ctx: CGContext, _ width: Int, _ height: Int, _ scale: Int) {
    let font = CTFontCreateWithName("Helvetica" as CFString, 11, nil)
    ctx.setFillColor(gray: 0.1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width + 26, height: 24))
    ctx.fill(CGRect(x: 0, y: 0, width: 26, height: height + 24))
    ctx.setFillColor(gray: 1, alpha: 1)
    for axis in 0...1 {
        for d in 0...(axis == 0 ? width : height) / scale {
            let x = axis == 0 ? d * scale + 26 : 26, y = axis == 1 ? d * scale + 24 : 24
            ctx.fill(CGRect(x: x - (axis == 0 ? 0 : 6), y: y - (axis == 0 ? 6 : 0), width: axis == 0 ? 1 : 6, height: axis == 0 ? 6 : 1))
            if d % 2 == 0 {
                ctx.textPosition = CGPoint(x: axis == 0 ? x - 4 : 3, y: axis == 0 ? 4 : y - 4)
                let label = NSAttributedString(
                    string: String(d),
                    attributes: [
                        .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorFromContextAttributeName as String): true
                    ])
                CTLineDraw(CTLineCreateWithAttributedString(label), ctx)
            }
        }
    }
}
while let line = readLine() {
    let parts = line.split(separator: " ")
    let prefix = parts.dropLast(14).joined(separator: " ")
    let a = parts.suffix(14).map { Double($0)! }
    let wall = Plane(ax: a[6], az: a[7], bx: a[8], bz: a[9], width: a[10], height: a[11])
    var v = View(c: Camera(x: a[0], z: a[1], yaw: a[2], eye: a[3], up: a[4]), fov: a[5], p: wall)
    if a[13] > 0 { v.fit() }
    let s = Int(a[12]), nx = Int(wall.width * Double(s)), ny = Int((wall.height + 4) * Double(s))
    let out = canvas(nx + 26, ny + 24)
    let data = out.data!.assumingMemoryBound(to: UInt32.self)
    for j in 0..<ny {
        for i in 0..<nx {
            data[j * (nx + 26) + i + 26] = v.sample(Double(i) / Double(s), Double(ny - j) / Double(s))
        }
    }
    ruler(out, nx, ny, s)
    let target = CGImageDestinationCreateWithURL(URL(fileURLWithPath: prefix + ".jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(target, out.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(target))
    print(prefix, v.c.x, v.c.z, v.c.yaw, v.c.eye, v.c.up)
}

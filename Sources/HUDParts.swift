import Foundation
import SpriteKit

/// Building blocks for the interface. Everything is a sprite with a texture drawn once:
/// SpriteKit's vector shapes can stall the renderer when many of them change, so none are used.
enum Art {
    static let white = Paper.white
    static func t(_ w: Int, _ h: Int, _ f: (CGContext) -> Void) -> SKTexture {
        let x = SKTexture(cgImage: tex(w, h, alpha: true, f))
        x.filteringMode = .linear
        return x
    }
    /// Leave a mask white if the sprite will supply the ink.
    private static func rimmed(_ w: Int, _ h: Int, _ p: [(CGFloat, CGFloat)], _ rim: CGFloat, _ ink: CGColor = white) -> SKTexture {
        t(w, h) { c in
            c.addPath(Paper.polygon(p))
            c.setLineJoin(.bevel)
            c.setLineWidth(rim * 2)
            c.setStrokeColor(Paper.ink)
            c.strokePath()
            c.addPath(Paper.polygon(p))
            c.setFillColor(ink)
            c.fillPath()
        }
    }
    static let disc = t(128, 128) { $0.ell(3, 3, 122, 122, white) }
    static let arrow = rimmed(92, 128, [(46, 24), (76, 108), (16, 108)], 14, Paper.white)
    static let wedge = rimmed(64, 64, [(32, 10), (54, 52), (10, 52)], 8)
    static let drop = rimmed(64, 64, [(10, 12), (54, 12), (32, 54)], 8)
    static let diamond = rimmed(64, 64, [(32, 9), (55, 32), (32, 55), (9, 32)], 7)
    static let square = rimmed(64, 64, [(13, 13), (51, 13), (51, 51), (13, 51)], 7)
    static let bar = rimmed(64, 64, [(20, 8), (44, 8), (44, 56), (20, 56)], 7)
    /// four triangles that point at the middle
    static let cross = t(128, 128) { c in
        for i in 0..<4 {
            c.saveGState()
            c.translateBy(x: 64, y: 64)
            c.rotate(by: CGFloat(i) * .pi / 2)
            let p = Paper.polygon([(-9, -52), (9, -52), (0, -20)])
            c.addPath(p)
            c.setLineWidth(6)
            c.setStrokeColor(Paper.ink)
            c.strokePath()
            c.addPath(p)
            c.setFillColor(Paper.white)
            c.fillPath()
            c.restoreGState()
        }
    }
    /// a row of cuts along the edge of the picture
    static func teeth(_ wide: CGFloat) -> SKTexture {
        t(Int(wide), 64) { c in
            let n = max(1, (wide / 74).rounded()), p = wide / n
            c.setFillColor(Paper.danger)
            for i in 0..<Int(n) {
                let x = CGFloat(i) * p
                c.addPath(Paper.polygon([(x, 0), (x + p, 0), (x + p * (i % 2 == 0 ? 0.42 : 0.6), i % 3 == 1 ? 24 : 35)]))
                c.fillPath()
            }
        }
    }
    static func tint(_ x: SKTexture, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) -> SKSpriteNode {
        let s = SKSpriteNode(texture: x, size: CGSize(width: w, height: h))
        s.color = c
        s.colorBlendFactor = 1
        return s
    }
}

/// What has been cut once is kept: a strip or a word that comes back is not drawn again.
enum Shelf {
    struct Item {
        let texture: SKTexture, size: CGSize, rooms: [CGFloat]
    }
    /// pixels of the screen in one unit of the 1920 x 1080 design
    static var fine: CGFloat = 2 { didSet { if fine != oldValue { clear() } } }
    private static var items: [String: (Item, Int)] = [:], clock = 0, bytes = 0
    /// how many pictures were drawn, for the tests
    private(set) static var drawn = 0
    private static func weight(_ i: Item) -> Int { Int(i.size.width * i.size.height * fine * fine) * 4 }
    static func clear() {
        items = [:]
        bytes = 0
    }
    /// a picture of this size in units; the drawing gets its own units, y down
    static func take(_ key: String, _ draw: () -> (CGSize, (CGContext) -> [CGFloat])) -> Item {
        clock += 1
        if let (item, _) = items[key] {
            items[key]!.1 = clock
            return item
        }
        let (size, paint) = draw(), w = max(1, (size.width * fine).rounded(.up)), h = max(1, (size.height * fine).rounded(.up))
        var rooms: [CGFloat] = []
        let t = Art.t(Int(w), Int(h)) { c in
            c.scaleBy(x: fine, y: fine)
            rooms = paint(c)
        }
        drawn += 1
        let item = Item(texture: t, size: CGSize(width: w / fine, height: h / fine), rooms: rooms)
        items[key] = (item, clock)
        bytes += weight(item)
        while bytes > 32 << 20, items.count > 8, let old = items.min(by: { $0.value.1 < $1.value.1 }) {
            bytes -= weight(old.value.0)
            items[old.key] = nil
        }
        return item
    }
}

/// A strip of paper on the screen. It slides in from its edge in 0.12 seconds and stops dead.
final class Slip: SKNode {
    enum Edge { case left, right, top, bottom }
    let from: Edge, sheet = SKSpriteNode()
    /// the straight upper corner on the left, in units of the design, y down
    var place = CGPoint.zero
    private(set) var strip = Strip(pieces: []), says = "", rooms: [CGFloat] = [], on = false
    private var t: CGFloat = 0, drawn: CGFloat = 0
    static let time: CGFloat = 0.12

    init(_ from: Edge) {
        self.from = from
        super.init()
        sheet.anchorPoint = CGPoint(x: 0, y: 1)
        addChild(sheet)
        isHidden = true
    }
    required init?(coder: NSCoder) { nil }

    /// measured once: to set a line of text takes longer than everything else here
    private(set) var width: CGFloat = 0
    /// where the strip lies when it has arrived, with its leaning side
    var box: CGRect {
        let l = strip.straight == .left ? 0 : strip.over, r = strip.straight == .right ? 0 : strip.over
        return CGRect(x: place.x - l, y: place.y, width: width + l + r, height: strip.height)
    }
    /// `says` names everything that can be seen on the strip; nothing takes the strip away
    func show(_ says: String?, _ make: () -> Strip) {
        on = says != nil
        guard let says, says != self.says || drawn != Shelf.fine else { return }
        self.says = says
        drawn = Shelf.fine
        let s = make(),
            item = Shelf.take("\(says)|\(s.height)|\(s.straight)") {
                (
                    CGSize(width: s.width + 2 * s.over, height: s.height),
                    { c in
                        c.translateBy(x: s.over, y: 0)
                        return s.draw(c)
                    }
                )
            }
        strip = s
        width = s.width
        rooms = item.rooms
        for (k, s) in stamps.enumerated() { s.isHidden = k >= rooms.count }
        sheet.texture = item.texture
        sheet.size = item.size
    }
    /// a large sheet with a drawing of its own; y points down from its upper corner
    func paint(_ says: String, _ size: CGSize, _ draw: @escaping (CGContext) -> Void) {
        on = true
        guard says != self.says || drawn != Shelf.fine else { return }
        self.says = says
        drawn = Shelf.fine
        let s = Strip(pieces: [Strip.Piece(things: [], paper: Paper.white, left: 0, right: 0, least: size.width)], height: size.height)
        let item = Shelf.take(says) {
            (
                CGSize(width: s.width + 2 * s.over, height: s.height),
                { c in
                    c.translateBy(x: s.over, y: 0)
                    s.draw(c)
                    draw(c)
                    return []
                }
            )
        }
        strip = s
        width = s.width
        rooms = []
        sheet.texture = item.texture
        sheet.size = item.size
    }
    private var stamps: [Stamp] = []
    /// a number in the room that the strip has left for it
    func fill(
        _ i: Int, _ text: String, _ height: CGFloat, _ wide: CGFloat, _ manner: Cut.Manner = Cut.Manner(), ink: CGColor = Paper.white,
        right: Bool = false
    ) {
        while stamps.count <= i {
            let s = Stamp()
            s.zPosition = 1
            sheet.addChild(s)
            stamps.append(s)
        }
        for (k, s) in stamps.enumerated() { s.isHidden = k >= rooms.count }
        guard i < rooms.count else { return }
        let s = stamps[i]
        s.set(text, height, ink, manner)
        s.put(strip.over + rooms[i] + (wide - s.wide) * (right ? 1 : 0.5), (strip.height - height) / 2)
    }
    /// slides in once more
    func again() { t = 0 }
    func move(_ dt: CGFloat, _ view: CGSize) {
        // no time to slide: a still picture
        t = dt < 0.001 ? (on ? 1 : 0) : max(0, min(1, t + (on ? dt : -dt) / Slip.time))
        isHidden = t <= 0
        if isHidden { return }
        let b = box, k = 1 - t, f = Shelf.fine
        var x = place.x - strip.over, y = place.y
        switch from {
        case .left: x -= b.maxX * k
        case .right: x += (view.width - b.minX) * k
        case .top: y -= b.maxY * k
        case .bottom: y += (view.height - b.minY) * k
        }
        sheet.position = CGPoint(x: (x * f).rounded() / f, y: -(y * f).rounded() / f)
    }
}

/// One word on its own, such as a number that changes all the time.
final class Stamp: SKSpriteNode {
    private var says = "", drawn: CGFloat = 0
    private(set) var wide: CGFloat = 0
    init() {
        super.init(texture: nil, color: .clear, size: .zero)
        anchorPoint = CGPoint(x: 0, y: 1)
    }
    required init?(coder: NSCoder) { nil }
    func set(_ text: String, _ height: CGFloat, _ colour: CGColor, _ manner: Cut.Manner) {
        let key = "word \(text) \(height) \(manner.hashValue) \(colour.hashValue)"
        guard key != says || drawn != Shelf.fine else { return }
        says = key
        drawn = Shelf.fine
        let item = Shelf.take(key) {
            let w = Cut.word(text, height, manner), up = max(2, -w.bounds.minY + 1)
            return (
                CGSize(width: w.width + 2, height: up + height * 1.3),
                { c in
                    w.draw(c, 1, up, colour)
                    return [w.width, up]
                }
            )
        }
        texture = item.texture
        size = item.size
        wide = item.rooms[0]
        anchorPoint = CGPoint(x: 1 / size.width, y: 1 - item.rooms[1] / size.height)
    }
    /// the upper left corner of the first letter
    func put(_ x: CGFloat, _ y: CGFloat) {
        let f = Shelf.fine
        position = CGPoint(x: (x * f).rounded() / f, y: -(y * f).rounded() / f)
    }
}

/// a thick line through points
final class Trail: SKNode {
    var segs: [SKSpriteNode] = [], joints: [SKSpriteNode] = []
    let c: NSColor
    init(_ color: NSColor) {
        c = color
        super.init()
    }
    required init?(coder: NSCoder) { nil }
    private func grow(_ n: Int) {
        while segs.count < min(n, 200) {
            let s = SKSpriteNode(color: c, size: CGSize(width: 1, height: 1))
            addChild(s)
            segs.append(s)
            let j = Art.tint(Art.disc, 1, 1, c)
            addChild(j)
            joints.append(j)
        }
    }
    private func lay(_ i: Int, _ a: CGPoint, _ b: CGPoint, _ w: CGFloat) {
        segs[i].position = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        segs[i].size = CGSize(width: hypot(b.x - a.x, b.y - a.y), height: w)
        segs[i].zRotation = atan2(b.y - a.y, b.x - a.x)
    }
    func set(_ p: [CGPoint], _ w: CGFloat) {
        grow(p.count)
        for i in segs.indices {
            segs[i].isHidden = i + 1 >= p.count
            joints[i].isHidden = i >= p.count
            if i < p.count {
                joints[i].position = p[i]
                joints[i].size = CGSize(width: w, height: w)
            }
            if i + 1 < p.count { lay(i, p[i], p[i + 1], w) }
        }
    }
    /// pieces that need not hang together
    func set(pieces p: [(CGPoint, CGPoint, CGFloat)]) {
        grow(p.count)
        for i in segs.indices {
            segs[i].isHidden = i >= p.count
            joints[i].isHidden = i >= p.count
            if i < p.count {
                lay(i, p[i].0, p[i].1, p[i].2)
                joints[i].position = p[i].0
                joints[i].size = CGSize(width: p[i].2, height: p[i].2)
            }
        }
    }
}

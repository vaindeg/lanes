// Рисует значок Lanes (вариант D: три полых кольца разного размера и яркости, соединённые цепочками точек
// с лёгкой дугой; точки крупнее у колец и мельче к середине; мягкое свечение) и собирает App/Resources/AppIcon.icns.
// На маленьких размерах (до 256 px, плавно) узлы стоят ближе, а кольца пропорционально меньше: вокруг знака больше воздуха.
// Запуск: swift Tools/make-icon.swift .
// Та же композиция в приложении: `LanesBrand` в App/Brand.swift (меняйте оба места вместе).
import AppKit

let accent = NSColor(red: 0x3E/255, green: 0xE6/255, blue: 0xB4/255, alpha: 1)

/// A node on the 1024 canvas (y grows downward). `glow` is the shadow blur radius.
struct Node { var c: CGPoint; var r: CGFloat; var bright: CGFloat; var glow: CGFloat }

// Left: largest and brightest. Top right: medium. Bottom: smallest and dimmest.
let base = [Node(c: CGPoint(x: 318, y: 478), r: 100, bright: 1.00, glow: 22),
            Node(c: CGPoint(x: 726, y: 322), r: 76, bright: 0.78, glow: 18),
            Node(c: CGPoint(x: 596, y: 752), r: 60, bright: 0.55, glow: 12)]
let bowK: CGFloat = 0.04, ringGap: CGFloat = 34, dotStep: CGFloat = 46
/// Same numbers as `LanesBrand`: the full box and the compact (small size) layout.
let box = CGRect(x: 198, y: 218, width: 620, height: 620)
/// Small sizes: the nodes move closer and the rings shrink with them (a little less, so they still read),
/// so the mark sits smaller in the tile with more air round it.
let compactPull: CGFloat = 0.80, compactGrow: CGFloat = 0.85

/// How compact a pixel size is drawn, 0 (full layout) … 1 (small layout): the Dock and Finder sizes get the
/// closer layout, the big sizes the airy one.
func compactness(_ px: Int) -> CGFloat {
    switch px { case ...64: return 1; case ...128: return 0.8; case ...256: return 0.4; default: return 0 }
}

/// Nodes and drawing numbers for one size, `c` of the way to the small layout; the mark stays centred in the tile.
func layout(_ c: CGFloat) -> (nodes: [Node], strokeK: CGFloat, dotK: CGFloat, step: CGFloat) {
    func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * c }
    let c0 = CGPoint(x: base.map(\.c.x).reduce(0, +) / 3, y: base.map(\.c.y).reduce(0, +) / 3)
    let pull = mix(1, compactPull), grow = mix(1, compactGrow)
    let shift = CGPoint(x: (box.midX - c0.x) * (1 - pull), y: (box.midY - c0.y) * (1 - pull))
    let nodes = base.map { n -> Node in
        Node(c: CGPoint(x: c0.x + (n.c.x - c0.x) * pull + shift.x, y: c0.y + (n.c.y - c0.y) * pull + shift.y),
             r: n.r * grow, bright: n.bright, glow: n.glow * grow)
    }
    return (nodes, mix(0.30, 0.34), mix(0.19, 0.22), dotStep * mix(1, 1.15) * pull)
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)
    // Flip so y grows downward, like the design.
    ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
    let c = compactness(px), compact = c >= 1
    let (nodes, strokeK, dotK, step) = layout(c)

    // macOS icon grid: 824×824 squircle centred in 1024.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 28 * s, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor(red: 0x0A/255, green: 0x14/255, blue: 0x16/255, alpha: 1).setFill(); shape.fill()
    ctx.restoreGState()

    ctx.saveGState()
    shape.addClip()
    let space = CGColorSpaceCreateDeviceRGB()
    // Soft teal glow over the tile.
    let glow = CGGradient(colorsSpace: space,
                          colors: [accent.withAlphaComponent(0.09).cgColor, accent.withAlphaComponent(0).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 500, y: 520), startRadius: 0,
                           endCenter: CGPoint(x: 500, y: 520), endRadius: 460, options: [])
    // Faint dot grid (only where it can be seen).
    if !compact {
        accent.withAlphaComponent(0.07).setFill()
        var y: CGFloat = 132
        while y < 924 { var x: CGFloat = 132; while x < 924 { NSBezierPath(ovalIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)).fill(); x += 52 }; y += 52 }
    }
    // Faint bloom behind the main (left) node, fading out well before the tile's edge.
    let main = nodes[0]
    let bloom = CGGradient(colorsSpace: space,
                           colors: [accent.withAlphaComponent(0.13).cgColor, accent.withAlphaComponent(0.04).cgColor,
                                    accent.withAlphaComponent(0).cgColor] as CFArray,
                           locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(bloom, startCenter: main.c, startRadius: 0, endCenter: main.c, endRadius: main.r * 1.9, options: [])

    // Chains of dots on a slight outward bow, bigger at the rings and smaller in the middle.
    let centroid = CGPoint(x: nodes.map(\.c.x).reduce(0, +) / 3, y: nodes.map(\.c.y).reduce(0, +) / 3)
    func link(_ a: Node, _ b: Node) {
        let dx = b.c.x - a.c.x, dy = b.c.y - a.c.y, len = hypot(dx, dy)
        let mid = CGPoint(x: (a.c.x + b.c.x) / 2, y: (a.c.y + b.c.y) / 2)
        var nx = -dy / len, ny = dx / len
        if (mid.x - centroid.x) * nx + (mid.y - centroid.y) * ny < 0 { nx = -nx; ny = -ny }
        let ctrl = CGPoint(x: mid.x + nx * len * bowK * 2, y: mid.y + ny * len * bowK * 2)
        func at(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.c.x + 2 * u * t * ctrl.x + t * t * b.c.x, y: u * u * a.c.y + 2 * u * t * ctrl.y + t * t * b.c.y)
        }
        let gap = ringGap * (1 + 0.1 * c)
        let t0 = (a.r * (1 + strokeK / 2) + gap) / len, t1 = 1 - (b.r * (1 + strokeK / 2) + gap) / len
        let n = max(3, Int(((t1 - t0) * len / step).rounded()) + 1)
        for i in 0..<n {
            let f = CGFloat(i) / CGFloat(n - 1)
            let p = at(t0 + (t1 - t0) * f)
            let rad = (a.r + (b.r - a.r) * f) * dotK * (1 - 0.38 * sin(.pi * f))
            let br = a.bright + (b.bright - a.bright) * f
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 10 * s, color: accent.withAlphaComponent(0.45 * br).cgColor)
            accent.withAlphaComponent(br).setFill()
            NSBezierPath(ovalIn: CGRect(x: p.x - rad, y: p.y - rad, width: rad * 2, height: rad * 2)).fill()
            ctx.restoreGState()
        }
    }
    link(nodes[0], nodes[1]); link(nodes[0], nodes[2]); link(nodes[1], nodes[2])

    // Hollow rings with their own glow.
    for node in nodes {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: node.glow * s, color: accent.withAlphaComponent(0.3 + 0.3 * node.bright).cgColor)
        let ring = NSBezierPath(ovalIn: CGRect(x: node.c.x - node.r, y: node.c.y - node.r, width: node.r * 2, height: node.r * 2))
        ring.lineWidth = node.r * strokeK
        accent.withAlphaComponent(node.bright).setStroke()
        ring.stroke()
        ctx.restoreGState()
    }
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let set = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try draw(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try draw(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try draw(1024).write(to: root.appendingPathComponent("App/Resources/AppIcon-1024.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("App/Resources/AppIcon.icns").path]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "icon: ok" : "iconutil failed")

// Рисует значок Lanes (три узла-кольца, соединённые пунктиром) и собирает App/Resources/AppIcon.icns.
// Запуск: swift Tools/make-icon.swift
import AppKit

let accent = NSColor(red: 0x2E/255, green: 0xE6/255, blue: 0xB6/255, alpha: 1)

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

    // macOS icon grid: 824×824 squircle centred in 1024.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor(red: 0x0A/255, green: 0x14/255, blue: 0x16/255, alpha: 1).setFill(); shape.fill()
    ctx.restoreGState()

    ctx.saveGState()
    shape.addClip()
    // Soft teal glow in the middle.
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [accent.withAlphaComponent(0.20).cgColor, accent.withAlphaComponent(0).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 480), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 480), endRadius: 420, options: [])
    // Faint dot grid.
    accent.withAlphaComponent(0.10).setFill()
    var y: CGFloat = 132
    while y < 924 { var x: CGFloat = 132
        while x < 924 { NSBezierPath(ovalIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)).fill(); x += 52 }
        y += 52 }

    let left = CGPoint(x: 330, y: 400), right = CGPoint(x: 694, y: 400), bottom = CGPoint(x: 512, y: 630)
    let ringR: CGFloat = 70

    // Dotted lanes between the nodes.
    ctx.setShadow(offset: .zero, blur: 18, color: accent.withAlphaComponent(0.8).cgColor)
    accent.setFill()
    func dots(_ a: CGPoint, _ b: CGPoint, _ n: Int) {
        let dx = b.x - a.x, dy = b.y - a.y, len = hypot(dx, dy)
        let ux = dx / len, uy = dy / len
        let start = ringR + 34, end = len - ringR - 34
        for i in 0..<n {
            let t = start + (end - start) * CGFloat(i) / CGFloat(n - 1)
            let p = CGPoint(x: a.x + ux * t, y: a.y + uy * t)
            NSBezierPath(ovalIn: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26)).fill()
        }
    }
    dots(left, right, 4); dots(left, bottom, 3); dots(right, bottom, 3)

    // Rings.
    accent.setStroke()
    for c in [left, right, bottom] {
        let ring = NSBezierPath(ovalIn: CGRect(x: c.x - ringR, y: c.y - ringR, width: ringR * 2, height: ringR * 2))
        ring.lineWidth = 38; ring.stroke()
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

// Renders the MacSticky app icon into an .iconset folder.
// Usage: swift make_icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // Squircle background
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.3).cgColor)
    NSGradient(colors: [color(0xFF8BA7), color(0xB388FF)])!.draw(in: bg, angle: -50)
    ctx.restoreGState()

    // Glossy top
    ctx.saveGState()
    bg.addClip()
    NSGradient(colors: [color(0xFFFFFF, 0.25), color(0xFFFFFF, 0)])!.draw(in: NSRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
    ctx.restoreGState()

    func note(_ c1: UInt32, _ c2: UInt32, center: CGPoint, angle: CGFloat, lines: Bool) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle * .pi / 180)
        let r = NSRect(x: -220, y: -220, width: 440, height: 440)
        let p = NSBezierPath(roundedRect: r, xRadius: 48, yRadius: 48)
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x3A1D5C, 0.35).cgColor)
        color(c1).setFill()
        p.fill()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        NSGradient(colors: [color(c1), color(c2)])!.draw(in: p, angle: -60)
        if lines {
            color(0x1F1F24, 0.22).setFill()
            for (i, w) in [260.0, 300.0, 220.0].enumerated() {
                NSBezierPath(roundedRect: NSRect(x: -150, y: 70 - CGFloat(i) * 80, width: w, height: 26),
                             xRadius: 13, yRadius: 13).fill()
            }
            // tape
            color(0xFFFFFF, 0.55).setFill()
            ctx.saveGState()
            ctx.rotate(by: -4 * .pi / 180)
            NSBezierPath(roundedRect: NSRect(x: -80, y: 190, width: 160, height: 56), xRadius: 8, yRadius: 8).fill()
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    note(0xC4E3FF, 0xB9DCFF, center: CGPoint(x: 450, y: 470), angle: 14, lines: false)
    note(0xCDF5D7, 0xB8F0EC, center: CGPoint(x: 500, y: 500), angle: 5, lines: false)
    note(0xFFF6B0, 0xFFD9A8, center: CGPoint(x: 545, y: 520), angle: -6, lines: true)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}

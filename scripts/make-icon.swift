// Draws the Kotha app icon (Bangladesh flag colours: green square, red disc, white ক) and writes icon PNGs.
// Usage: swift scripts/make-icon.swift <output.iconset folder>
import AppKit

let outDir = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.2, yRadius: s * 0.2)
    // Bangladesh flag colours: bottle green field, red disc, with a white ক on the disc.
    NSGradient(colors: [NSColor(red: 0.00, green: 0.46, blue: 0.34, alpha: 1),
                        NSColor(red: 0.00, green: 0.36, blue: 0.27, alpha: 1)])!.draw(in: path, angle: -90)
    let d = s * 0.56
    let disc = NSBezierPath(ovalIn: NSRect(x: (s - d) / 2, y: (s - d) / 2, width: d, height: d))
    NSColor(red: 0.96, green: 0.16, blue: 0.25, alpha: 1).setFill()
    disc.fill()
    let font = NSFont(name: "Kohinoor Bangla Semibold", size: s * 0.34)
        ?? NSFont(name: "Bangla Sangam MN", size: s * 0.34) ?? NSFont.boldSystemFont(ofSize: s * 0.34)
    let text = NSAttributedString(string: "ক", attributes: [.font: font, .foregroundColor: NSColor.white])
    let size = text.size()
    text.draw(at: NSPoint(x: (s - size.width) / 2, y: (s - size.height) / 2 + s * 0.015))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
                   ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256),
                   ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}

// Draws the app icon: a gold open book with a spark. Run: swift tools/make-icon.swift
import AppKit

let gold = [NSColor(red: 0.98, green: 0.86, blue: 0.55, alpha: 1), NSColor(red: 0.80, green: 0.62, blue: 0.28, alpha: 1)]

func draw(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(size) / 1024)
    scale.concat()

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(colors: [NSColor(white: 0.17, alpha: 1), NSColor(red: 0.06, green: 0.058, blue: 0.055, alpha: 1)])!.draw(in: tile, angle: -90)
    NSColor(white: 1, alpha: 0.10).setStroke()
    tile.lineWidth = 4
    tile.stroke()

    // Each page: the spine in the middle, curving up and out to the edge.
    for side in [-1.0, 1.0] {
        func p(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: 512 + side * x, y: y) }
        let page = NSBezierPath()
        page.move(to: p(14, 300))
        page.curve(to: p(282, 346), controlPoint1: p(80, 366), controlPoint2: p(190, 372))
        page.line(to: p(282, 606))
        page.curve(to: p(14, 560), controlPoint1: p(190, 632), controlPoint2: p(80, 626))
        page.close()
        page.lineJoinStyle = .round
        NSGradient(colors: gold)!.draw(in: page, angle: side < 0 ? -60 : -120)
        if size >= 64 {
            NSColor(red: 0.16, green: 0.12, blue: 0.05, alpha: 0.5).setStroke()
            for y in [0.0, 62, 124] {
                let line = NSBezierPath()
                line.move(to: p(62, 412 + y))
                line.curve(to: p(232, 432 + y), controlPoint1: p(110, 438 + y), controlPoint2: p(170, 442 + y))
                line.lineWidth = 13
                line.lineCapStyle = .round
                line.stroke()
            }
        }
    }

    let spark = NSBezierPath(), c = NSPoint(x: 512, y: 742), long = 104.0, short = 17.0
    for i in 0..<4 {
        let a = Double(i) * .pi / 2 + .pi / 2
        let tip = NSPoint(x: c.x + cos(a) * long, y: c.y + sin(a) * long)
        let b = a + .pi / 2
        let next = NSPoint(x: c.x + cos(b) * long, y: c.y + sin(b) * long)
        let inner = NSPoint(x: c.x + cos(a + .pi / 4) * short, y: c.y + sin(a + .pi / 4) * short)
        if i == 0 { spark.move(to: tip) }
        spark.curve(to: next, controlPoint1: inner, controlPoint2: inner)
    }
    spark.close()
    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowColor = gold[0].withAlphaComponent(0.65)
    glow.shadowBlurRadius = 60 * CGFloat(size) / 1024
    glow.set()
    gold[0].setFill()
    spark.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appending(path: "HandbookAI-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try draw(points).write(to: set.appending(path: "icon_\(points)x\(points).png"))
    try draw(points * 2).write(to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                           arguments: ["-c", "icns", set.path, "-o", root.appending(path: "Resources/HandbookAI.icns").path])
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)

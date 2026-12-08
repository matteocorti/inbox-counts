import AppKit

// Draw the vector master at every required macOS icon size.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

func drawIcon() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 184, yRadius: 184)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = 32
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor(calibratedRed: 0.12, green: 0.22, blue: 0.5, alpha: 1).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.17, blue: 0.40, alpha: 1),
                        NSColor(calibratedRed: 0.18, green: 0.40, blue: 0.78, alpha: 1)])!
        .draw(in: tile, angle: 75)

    // Two inbox readings above a shared tray; a small graph connects the counts.
    let chart = NSBezierPath()
    chart.move(to: NSPoint(x: 280, y: 624))
    chart.line(to: NSPoint(x: 422, y: 684))
    chart.line(to: NSPoint(x: 566, y: 650))
    chart.line(to: NSPoint(x: 744, y: 752))
    chart.lineWidth = 24
    chart.lineCapStyle = .round
    chart.lineJoinStyle = .round
    NSColor.white.withAlphaComponent(0.9).setStroke()
    chart.stroke()
    for (x, y, color) in [(280.0, 624.0, NSColor.cyan), (422, 684, .cyan),
                          (566, 650, .systemOrange), (744, 752, .systemOrange)] {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 22, y: y - 22, width: 44, height: 44)).fill()
    }

    let tray = NSBezierPath()
    tray.move(to: NSPoint(x: 300, y: 532))
    tray.line(to: NSPoint(x: 240, y: 390))
    tray.line(to: NSPoint(x: 240, y: 300))
    tray.curve(to: NSPoint(x: 280, y: 260), controlPoint1: NSPoint(x: 240, y: 278), controlPoint2: NSPoint(x: 258, y: 260))
    tray.line(to: NSPoint(x: 744, y: 260))
    tray.curve(to: NSPoint(x: 784, y: 300), controlPoint1: NSPoint(x: 766, y: 260), controlPoint2: NSPoint(x: 784, y: 278))
    tray.line(to: NSPoint(x: 784, y: 390))
    tray.line(to: NSPoint(x: 724, y: 532))
    tray.close()
    NSColor.white.withAlphaComponent(0.13).setFill()
    tray.fill()
    NSColor.white.setStroke()
    tray.lineWidth = 26
    tray.lineJoinStyle = .round
    tray.stroke()
    let lip = NSBezierPath()
    lip.move(to: NSPoint(x: 242, y: 390))
    lip.line(to: NSPoint(x: 416, y: 390))
    lip.line(to: NSPoint(x: 454, y: 342))
    lip.line(to: NSPoint(x: 570, y: 342))
    lip.line(to: NSPoint(x: 608, y: 390))
    lip.line(to: NSPoint(x: 782, y: 390))
    lip.lineWidth = 26
    lip.lineJoinStyle = .round
    lip.lineCapStyle = .round
    lip.stroke()
}

func lengthData(_ value: Int) -> Data {
    var value = UInt32(value).bigEndian
    return withUnsafeBytes(of: &value) { Data($0) }
}

// Modern ICNS entries contain PNG data, including separate Retina entries.
let types = [16: ["icp4", "ic11"], 32: ["icp5", "ic12"], 128: ["ic07", "ic13"],
             256: ["ic08", "ic14"], 512: ["ic09", "ic10"]]
var chunks = Data()
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let transform = AffineTransform(scale: CGFloat(pixels) / 1024)
        (transform as NSAffineTransform).concat()
        drawIcon()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let url = destination.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: url)
        chunks.append(Data(types[points]![scale - 1].utf8))
        chunks.append(lengthData(png.count + 8))
        chunks.append(png)
    }
}

var icon = Data("icns".utf8)
icon.append(lengthData(chunks.count + 8))
icon.append(chunks)
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))

import AppKit
import Foundation

// Native vector drawing keeps every icon size crisp and makes the palette easy to change.
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
}

func rounded(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func drawIcon(width: CGFloat) {
    let base = rounded(NSRect(x: width * 0.10, y: width * 0.10, width: width * 0.80, height: width * 0.80), radius: width * 0.185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    shadow.shadowBlurRadius = width * 0.025
    shadow.shadowOffset = NSSize(width: 0, height: -width * 0.012)
    shadow.set()
    color(0.93, 0.88, 0.99).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0.84, 0.76, 0.95), ending: color(0.98, 0.95, 1))!.draw(in: base, angle: 90)
    color(1, 1, 1, 0.9).setStroke()
    base.lineWidth = max(0.6, width * 0.003)
    base.stroke()

    // A soft violet search field echoes the lavender base and miniature tiles.
    let searchRect = NSRect(x: width * 0.225, y: width * 0.60, width: width * 0.55, height: width * 0.15)
    let search = rounded(searchRect, radius: width * 0.075)
    NSGraphicsContext.saveGraphicsState()
    let fieldShadow = NSShadow()
    fieldShadow.shadowColor = color(0.24, 0.27, 0.47, 0.24)
    fieldShadow.shadowBlurRadius = width * 0.02
    fieldShadow.shadowOffset = NSSize(width: 0, height: -width * 0.008)
    fieldShadow.set()
    color(0.67, 0.55, 0.82).setFill()
    search.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0.62, 0.49, 0.79), ending: color(0.83, 0.74, 0.94))!.draw(in: search, angle: 90)
    color(1, 1, 1, 0.75).setStroke()
    search.lineWidth = width * 0.008
    search.stroke()
    let innerField = rounded(searchRect.insetBy(dx: width * 0.010, dy: width * 0.010), radius: width * 0.065)
    color(1, 1, 1, 0.18).setStroke()
    innerField.lineWidth = width * 0.005
    innerField.stroke()

    let lens = NSBezierPath(ovalIn: NSRect(x: width * 0.268, y: width * 0.652, width: width * 0.058, height: width * 0.058))
    NSColor.white.setStroke()
    lens.lineWidth = width * 0.010
    lens.stroke()
    let handle = NSBezierPath()
    handle.move(to: NSPoint(x: width * 0.317, y: width * 0.659))
    handle.line(to: NSPoint(x: width * 0.343, y: width * 0.633))
    handle.lineWidth = width * 0.011
    handle.lineCapStyle = .round
    handle.stroke()

    // Six pastel glass tiles in coordinating lavender, periwinkle, lilac and mist blue.
    let palette: [(NSColor, NSColor)] = [
        (color(0.81, 0.71, 0.98), color(0.59, 0.43, 0.86)),
        (color(0.73, 0.75, 0.99), color(0.49, 0.50, 0.88)),
        (color(0.88, 0.76, 0.97), color(0.70, 0.50, 0.84)),
        (color(0.88, 0.80, 1), color(0.70, 0.55, 0.91)),
        (color(0.76, 0.84, 0.99), color(0.53, 0.66, 0.88)),
        (color(0.83, 0.78, 0.94), color(0.64, 0.55, 0.81))
    ]
    for index in 0..<6 {
        let rect = NSRect(x: width * (0.25 + CGFloat(index % 3) * 0.19),
                          y: width * (index < 3 ? 0.42 : 0.245), width: width * 0.125, height: width * 0.125)
        let tile = rounded(rect, radius: width * 0.030)
        NSGraphicsContext.saveGraphicsState()
        let tileShadow = NSShadow()
        tileShadow.shadowColor = palette[index].1.withAlphaComponent(0.30)
        tileShadow.shadowBlurRadius = width * 0.021
        tileShadow.shadowOffset = NSSize(width: 0, height: -width * 0.012)
        tileShadow.set()
        palette[index].1.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: palette[index].1, ending: palette[index].0)!.draw(in: tile, angle: 90)
        color(1, 1, 1, 0.60).setStroke()
        tile.lineWidth = width * 0.006
        tile.stroke()
        let inset = rounded(rect.insetBy(dx: width * 0.008, dy: width * 0.008), radius: width * 0.023)
        color(1, 1, 1, 0.18).setStroke()
        inset.lineWidth = width * 0.004
        inset.stroke()
    }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        drawIcon(width: CGFloat(pixels))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(size)x\(size)\(suffix).png"
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            fatalError("Could not render icon")
        }
        try data.write(to: output.appendingPathComponent(name))
    }
}

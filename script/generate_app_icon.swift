import AppKit
import Foundation

struct Point {
    var x: CGFloat
    var y: CGFloat

    static func + (lhs: Point, rhs: Point) -> Point {
        Point(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    static func - (lhs: Point, rhs: Point) -> Point {
        Point(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    static func * (lhs: Point, rhs: CGFloat) -> Point {
        Point(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    var nsPoint: NSPoint {
        NSPoint(x: x, y: y)
    }
}

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        calibratedRed: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: alpha
    )
}

func rect(_ size: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
    NSRect(x: size * x, y: size * y, width: size * width, height: size * height)
}

func roundedRect(_ size: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(
        roundedRect: rect(size, x, y, width, height),
        xRadius: size * radius,
        yRadius: size * radius
    )
}

func drawSparkle(center: Point, radius: CGFloat, fill: NSColor, longRatio: CGFloat = 1.0) {
    let path = NSBezierPath()
    path.move(to: Point(x: center.x, y: center.y + radius * 1.55 * longRatio).nsPoint)
    path.line(to: Point(x: center.x + radius * 0.33, y: center.y + radius * 0.33).nsPoint)
    path.line(to: Point(x: center.x + radius * 1.55, y: center.y).nsPoint)
    path.line(to: Point(x: center.x + radius * 0.33, y: center.y - radius * 0.33).nsPoint)
    path.line(to: Point(x: center.x, y: center.y - radius * 1.55 * longRatio).nsPoint)
    path.line(to: Point(x: center.x - radius * 0.33, y: center.y - radius * 0.33).nsPoint)
    path.line(to: Point(x: center.x - radius * 1.55, y: center.y).nsPoint)
    path.line(to: Point(x: center.x - radius * 0.33, y: center.y + radius * 0.33).nsPoint)
    path.close()

    fill.setFill()
    path.fill()
}

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    NSGraphicsContext.current?.imageInterpolation = .high

    let canvas = NSRect(x: 0, y: 0, width: size, height: size)
    let cornerRadius = size * 0.225
    let iconShape = NSBezierPath(roundedRect: canvas.insetBy(dx: size * 0.015, dy: size * 0.015), xRadius: cornerRadius, yRadius: cornerRadius)

    iconShape.addClip()

    NSGradient(colors: [
        color(0x6177ff),
        color(0x48cfe0),
        color(0xffcf8a)
    ])?.draw(in: canvas, angle: -42)

    color(0xffffff, alpha: 0.20).setFill()
    NSBezierPath(ovalIn: rect(size, -0.10, 0.54, 0.52, 0.52)).fill()
    color(0x1744a3, alpha: 0.13).setFill()
    NSBezierPath(ovalIn: rect(size, 0.48, -0.18, 0.62, 0.62)).fill()

    let pagePath = roundedRect(size, 0.24, 0.20, 0.52, 0.58, 0.065)
    let pageShadow = NSShadow()
    pageShadow.shadowColor = color(0x113056, alpha: 0.24)
    pageShadow.shadowBlurRadius = size * 0.045
    pageShadow.shadowOffset = NSSize(width: 0, height: -size * 0.025)
    pageShadow.set()
    color(0xffffff, alpha: 0.94).setFill()
    pagePath.fill()
    NSShadow().set()

    color(0xe9f3ff, alpha: 1).setFill()
    let fold = NSBezierPath()
    fold.move(to: Point(x: size * 0.66, y: size * 0.78).nsPoint)
    fold.line(to: Point(x: size * 0.76, y: size * 0.68).nsPoint)
    fold.line(to: Point(x: size * 0.66, y: size * 0.68).nsPoint)
    fold.close()
    fold.fill()

    color(0x7085a8, alpha: 0.46).setStroke()
    for y in [0.61, 0.52, 0.43] as [CGFloat] {
        let line = NSBezierPath()
        line.lineCapStyle = .round
        line.move(to: Point(x: size * 0.33, y: size * y).nsPoint)
        line.line(to: Point(x: size * 0.62, y: size * y).nsPoint)
        line.lineWidth = max(1.2, size * 0.018)
        line.stroke()
    }

    let penStart = Point(x: size * 0.30, y: size * 0.28)
    let penTip = Point(x: size * 0.72, y: size * 0.64)
    let vector = penTip - penStart
    let length = max(1, hypot(vector.x, vector.y))
    let unit = Point(x: vector.x / length, y: vector.y / length)
    let normal = Point(x: -unit.y, y: unit.x)
    let nibBase = penTip - unit * (size * 0.15)

    let penShadow = NSShadow()
    penShadow.shadowColor = color(0x0a1f38, alpha: 0.28)
    penShadow.shadowBlurRadius = size * 0.025
    penShadow.shadowOffset = NSSize(width: 0, height: -size * 0.014)
    penShadow.set()

    let body = NSBezierPath()
    body.lineCapStyle = .round
    body.move(to: penStart.nsPoint)
    body.line(to: nibBase.nsPoint)
    body.lineWidth = size * 0.082
    color(0x172b64, alpha: 1).setStroke()
    body.stroke()

    let bodyHighlight = NSBezierPath()
    bodyHighlight.lineCapStyle = .round
    bodyHighlight.move(to: (penStart + normal * (size * 0.012) + unit * (size * 0.03)).nsPoint)
    bodyHighlight.line(to: (nibBase + normal * (size * 0.012) - unit * (size * 0.02)).nsPoint)
    bodyHighlight.lineWidth = size * 0.018
    color(0xffffff, alpha: 0.24).setStroke()
    bodyHighlight.stroke()

    let nib = NSBezierPath()
    nib.move(to: (penTip + unit * (size * 0.025)).nsPoint)
    nib.line(to: (nibBase + normal * (size * 0.062)).nsPoint)
    nib.line(to: (nibBase - unit * (size * 0.03)).nsPoint)
    nib.line(to: (nibBase - normal * (size * 0.062)).nsPoint)
    nib.close()
    color(0xfffbef, alpha: 1).setFill()
    color(0x172b64, alpha: 0.95).setStroke()
    nib.lineWidth = max(1.5, size * 0.012)
    nib.fill()
    nib.stroke()

    let slit = NSBezierPath()
    slit.lineCapStyle = .round
    slit.move(to: (nibBase - unit * (size * 0.012)).nsPoint)
    slit.line(to: (penTip - unit * (size * 0.025)).nsPoint)
    slit.lineWidth = max(1, size * 0.01)
    color(0x172b64, alpha: 0.86).setStroke()
    slit.stroke()
    color(0x172b64, alpha: 0.86).setFill()
    NSBezierPath(ovalIn: NSRect(x: nibBase.x - size * 0.017, y: nibBase.y - size * 0.017, width: size * 0.034, height: size * 0.034)).fill()
    NSShadow().set()

    drawSparkle(center: Point(x: size * 0.26, y: size * 0.80), radius: size * 0.055, fill: color(0xffffff, alpha: 0.96), longRatio: 1.12)
    drawSparkle(center: Point(x: size * 0.77, y: size * 0.76), radius: size * 0.032, fill: color(0xfff0a8, alpha: 0.98), longRatio: 1.0)
    drawSparkle(center: Point(x: size * 0.20, y: size * 0.38), radius: size * 0.026, fill: color(0xdaf9ff, alpha: 0.90), longRatio: 1.0)

    image.unlockFocus()
    return image
}

func writePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
    guard let tiffData = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiffData),
          let pngData = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "WritingPolishIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to encode PNG"])
    }

    try pngData.write(to: url)
}

let rootURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let resourcesURL = rootURL.appendingPathComponent("Resources", isDirectory: true)
let iconsetURL = resourcesURL.appendingPathComponent("AppIcon.iconset", isDirectory: true)

try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let outputs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (pixels, fileName) in outputs {
    let image = drawIcon(size: CGFloat(pixels))
    try writePNG(image, pixels: pixels, to: iconsetURL.appendingPathComponent(fileName))
}

let preview = drawIcon(size: 1024)
try writePNG(preview, pixels: 1024, to: resourcesURL.appendingPathComponent("AppIcon-preview.png"))

print("Generated \(outputs.count) icon images in \(iconsetURL.path)")

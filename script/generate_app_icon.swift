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

func strokeLine(from start: Point, to end: Point, width: CGFloat, color: NSColor) {
    let line = NSBezierPath()
    line.lineCapStyle = .round
    line.move(to: start.nsPoint)
    line.line(to: end.nsPoint)
    line.lineWidth = width
    color.setStroke()
    line.stroke()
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
        color(0xfbfdff),
        color(0xf0fbff),
        color(0xf5fff2)
    ])?.draw(in: canvas, angle: -35)

    color(0x1dc6d3, alpha: 0.14).setFill()
    NSBezierPath(ovalIn: rect(size, -0.02, 0.50, 0.58, 0.52)).fill()
    color(0x65da4f, alpha: 0.13).setFill()
    NSBezierPath(ovalIn: rect(size, 0.45, -0.05, 0.56, 0.50)).fill()
    color(0xffffff, alpha: 0.68).setFill()
    roundedRect(size, 0.075, 0.075, 0.85, 0.85, 0.19).fill()

    color(0x5f758c, alpha: 0.18).setStroke()
    iconShape.lineWidth = max(1, size * 0.006)
    iconShape.stroke()

    let backShadow = NSShadow()
    backShadow.shadowColor = color(0x15344d, alpha: 0.13)
    backShadow.shadowBlurRadius = size * 0.035
    backShadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
    backShadow.set()

    let backPage = roundedRect(size, 0.20, 0.29, 0.42, 0.48, 0.060)
    color(0xd7f7ff, alpha: 0.72).setFill()
    backPage.fill()

    let middlePage = roundedRect(size, 0.27, 0.25, 0.42, 0.52, 0.060)
    color(0xbff2fb, alpha: 0.78).setFill()
    middlePage.fill()
    NSShadow().set()

    let pagePath = roundedRect(size, 0.34, 0.22, 0.43, 0.55, 0.064)
    let pageShadow = NSShadow()
    pageShadow.shadowColor = color(0x16324a, alpha: 0.20)
    pageShadow.shadowBlurRadius = size * 0.050
    pageShadow.shadowOffset = NSSize(width: 0, height: -size * 0.026)
    pageShadow.set()
    color(0xffffff, alpha: 0.96).setFill()
    pagePath.fill()
    NSShadow().set()

    color(0xe9fbff, alpha: 1).setFill()
    let fold = NSBezierPath()
    fold.move(to: Point(x: size * 0.66, y: size * 0.77).nsPoint)
    fold.line(to: Point(x: size * 0.77, y: size * 0.66).nsPoint)
    fold.line(to: Point(x: size * 0.66, y: size * 0.66).nsPoint)
    fold.close()
    fold.fill()

    strokeLine(
        from: Point(x: size * 0.43, y: size * 0.62),
        to: Point(x: size * 0.64, y: size * 0.62),
        width: max(1.2, size * 0.017),
        color: color(0x7d8da2, alpha: 0.34)
    )
    strokeLine(
        from: Point(x: size * 0.43, y: size * 0.53),
        to: Point(x: size * 0.60, y: size * 0.53),
        width: max(1.2, size * 0.017),
        color: color(0x7d8da2, alpha: 0.30)
    )
    strokeLine(
        from: Point(x: size * 0.43, y: size * 0.44),
        to: Point(x: size * 0.58, y: size * 0.44),
        width: max(1.5, size * 0.021),
        color: color(0x48dc86, alpha: 0.92)
    )
    strokeLine(
        from: Point(x: size * 0.43, y: size * 0.35),
        to: Point(x: size * 0.53, y: size * 0.35),
        width: max(1.2, size * 0.017),
        color: color(0x7d8da2, alpha: 0.24)
    )

    let badgeRect = rect(size, 0.62, 0.30, 0.235, 0.235)
    let badgeShadow = NSShadow()
    badgeShadow.shadowColor = color(0x164a24, alpha: 0.20)
    badgeShadow.shadowBlurRadius = size * 0.035
    badgeShadow.shadowOffset = NSSize(width: 0, height: -size * 0.016)
    badgeShadow.set()

    color(0xffffff, alpha: 0.94).setFill()
    NSBezierPath(ovalIn: badgeRect.insetBy(dx: -size * 0.020, dy: -size * 0.020)).fill()

    NSGradient(colors: [
        color(0x2fce72),
        color(0x7dde4d)
    ])?.draw(in: NSBezierPath(ovalIn: badgeRect), angle: 35)

    let check = NSBezierPath()
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    check.move(to: Point(x: size * 0.680, y: size * 0.425).nsPoint)
    check.line(to: Point(x: size * 0.718, y: size * 0.388).nsPoint)
    check.line(to: Point(x: size * 0.795, y: size * 0.492).nsPoint)
    check.lineWidth = size * 0.029
    color(0xffffff, alpha: 0.98).setStroke()
    check.stroke()
    NSShadow().set()

    drawSparkle(center: Point(x: size * 0.80, y: size * 0.73), radius: size * 0.032, fill: color(0x7ada4f, alpha: 0.96), longRatio: 1.0)
    drawSparkle(center: Point(x: size * 0.23, y: size * 0.34), radius: size * 0.030, fill: color(0x19c5d2, alpha: 0.86), longRatio: 1.0)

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

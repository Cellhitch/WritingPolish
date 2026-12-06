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
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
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

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    NSGraphicsContext.current?.imageInterpolation = .high

    let canvas = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.085
    let tile = canvas.insetBy(dx: inset, dy: inset)
    let tileRadius = tile.width * 0.225
    let tileShape = NSBezierPath(roundedRect: tile, xRadius: tileRadius, yRadius: tileRadius)

    let tileShadow = NSShadow()
    tileShadow.shadowColor = color(0x1f5e43, alpha: 0.22)
    tileShadow.shadowBlurRadius = size * 0.03
    tileShadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
    tileShadow.set()
    color(0xcfeedd).setFill()
    tileShape.fill()
    NSShadow().set()

    NSGradient(colors: [color(0xe6f7ee), color(0xc3e8d4)])?.draw(in: tileShape, angle: -90)

    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: tile.minX + tile.width * x, y: tile.minY + tile.height * y)
    }

    func brushPoint(_ t: CGFloat, across k: CGFloat) -> NSPoint {
        let p0 = (x: 0.15, y: 0.46), p1 = (x: 0.34, y: 0.30), p2 = (x: 0.62, y: 0.38), p3 = (x: 0.87, y: 0.62)
        let u = 1 - t
        let x = u * u * u * p0.x + 3 * u * u * t * p1.x + 3 * u * t * t * p2.x + t * t * t * p3.x
        let y = u * u * u * p0.y + 3 * u * u * t * p1.y + 3 * u * t * t * p2.y + t * t * t * p3.y
        let dx = 3 * u * u * (p1.x - p0.x) + 6 * u * t * (p2.x - p1.x) + 3 * t * t * (p3.x - p2.x)
        let dy = 3 * u * u * (p1.y - p0.y) + 6 * u * t * (p2.y - p1.y) + 3 * t * t * (p3.y - p2.y)
        let length = max(0.0001, (dx * dx + dy * dy).squareRoot())
        let half = 0.075 * (1 - 0.8 * pow(t, 1.6))
        return p(x - dy / length * half * k, y + dx / length * half * k)
    }

    let strandCount = 15
    let jitter: [CGFloat] = [0.02, 0.09, 0.04, 0.12, 0.01, 0.07, 0.03, 0.0, 0.05, 0.10, 0.02, 0.08, 0.04, 0.11, 0.06]
    let strokeShadow = NSShadow()
    strokeShadow.shadowColor = color(0x1f5e43, alpha: 0.22)
    strokeShadow.shadowBlurRadius = size * 0.02
    strokeShadow.shadowOffset = NSSize(width: 0, height: -size * 0.010)
    strokeShadow.set()
    for i in 0..<strandCount {
        let k = CGFloat(i) / CGFloat(strandCount - 1) * 2 - 1
        let tEnd = 1.0 - 0.22 * abs(k) - jitter[i]
        let strand = NSBezierPath()
        let tStart = 0.07 * (1 - (1 - k * k).squareRoot())
        strand.move(to: brushPoint(tStart, across: k))
        var t = tStart + 0.02
        while t <= tEnd {
            strand.line(to: brushPoint(t, across: k))
            t += 0.02
        }
        strand.lineWidth = tile.width * 0.016
        strand.lineCapStyle = .round
        strand.lineJoinStyle = .round
        color(i % 4 == 1 ? 0x2a7656 : 0x1f5e43).setStroke()
        strand.stroke()
    }
    NSShadow().set()

    let center = p(0.78, 0.80)
    let r = tile.width * 0.055
    let sparkle = NSBezierPath()
    sparkle.move(to: NSPoint(x: center.x, y: center.y + r * 1.6))
    sparkle.curve(to: NSPoint(x: center.x + r * 1.6, y: center.y), controlPoint1: NSPoint(x: center.x + r * 0.2, y: center.y + r * 0.2), controlPoint2: NSPoint(x: center.x + r * 0.2, y: center.y + r * 0.2))
    sparkle.curve(to: NSPoint(x: center.x, y: center.y - r * 1.6), controlPoint1: NSPoint(x: center.x + r * 0.2, y: center.y - r * 0.2), controlPoint2: NSPoint(x: center.x + r * 0.2, y: center.y - r * 0.2))
    sparkle.curve(to: NSPoint(x: center.x - r * 1.6, y: center.y), controlPoint1: NSPoint(x: center.x - r * 0.2, y: center.y - r * 0.2), controlPoint2: NSPoint(x: center.x - r * 0.2, y: center.y - r * 0.2))
    sparkle.curve(to: NSPoint(x: center.x, y: center.y + r * 1.6), controlPoint1: NSPoint(x: center.x - r * 0.2, y: center.y + r * 0.2), controlPoint2: NSPoint(x: center.x - r * 0.2, y: center.y + r * 0.2))
    sparkle.close()
    let sparkleShadow = NSShadow()
    sparkleShadow.shadowColor = color(0x1f5e43, alpha: 0.25)
    sparkleShadow.shadowBlurRadius = size * 0.02
    sparkleShadow.set()
    color(0xffffff).setFill()
    sparkle.fill()
    NSShadow().set()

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

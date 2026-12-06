import AppKit
import SwiftUI

enum Theme {
    static let accent = Color(red: 0.18, green: 0.49, blue: 0.36)
    static let accentDeep = Color(red: 0.12, green: 0.37, blue: 0.26)
    static let accentText = Color(red: 0.14, green: 0.41, blue: 0.30)
    static let accentTint = Color(red: 0.18, green: 0.49, blue: 0.36).opacity(0.10)
    static let accentBorder = Color(red: 0.18, green: 0.49, blue: 0.36).opacity(0.26)
    static let mint = Color(red: 0.89, green: 0.96, blue: 0.92)

    static let accentGradient = LinearGradient(
        colors: [Color(red: 0.23, green: 0.55, blue: 0.41), accentDeep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // Redline palette: warm paper in light mode, warm charcoal in dark mode.
    static let paper = adaptive(light: 0xFFFDF8, dark: 0x26231F)
    static let paperSunken = adaptive(light: 0xF1EADC, dark: 0x33302A)
    static let paperHover = adaptive(light: 0xF1EADC, dark: 0x3A362F)
    static let line = adaptive(light: 0xDDD3C2, dark: 0x4A453C)
    static let lineSoft = adaptive(light: 0xE2D8C6, dark: 0x3F3B33)
    static let ink = adaptive(light: 0x2A2622, dark: 0xF2EDE3)
    static let inkMuted = adaptive(light: 0x8A8070, dark: 0xA39A8A)
    static let inkFaint = adaptive(light: 0xA09582, dark: 0x857C6D)
    static let amberText = adaptive(light: 0x8A5A14, dark: 0xE8C27A)
    static let amberFill = adaptive(light: 0xF8ECD2, dark: 0x4A3A1C)
    static let removedText = adaptive(light: 0xB3402F, dark: 0xFF9A8A)
    static let removedFill = adaptive(light: 0xF9E1DB, dark: 0x4A2824)
    static let addedText = adaptive(light: 0x256B3E, dark: 0x8FD6A4)
    static let addedFill = adaptive(light: 0xDCEFDD, dark: 0x1F3A28)
    static let shadow = Color.black.opacity(0.16)

    static func serifFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size)
        guard let descriptor = base.fontDescriptor.withDesign(.serif),
              let serif = NSFont(descriptor: descriptor, size: size) else {
            return base
        }
        return serif
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }

    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            func bar(_ rect: NSRect, alpha: CGFloat = 1) {
                NSColor.black.withAlphaComponent(alpha).setFill()
                NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
            }

            bar(NSRect(x: 2, y: 13, width: 14.5, height: 3))
            bar(NSRect(x: 2, y: 7.5, width: 7.5, height: 3), alpha: 0.4)
            bar(NSRect(x: 1, y: 8.4, width: 9.5, height: 1.2))
            bar(NSRect(x: 11.5, y: 7.5, width: 6.5, height: 3))
            bar(NSRect(x: 2, y: 2, width: 11.5, height: 3))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "WritingPolish"
        return image
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

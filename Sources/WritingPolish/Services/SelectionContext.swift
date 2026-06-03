import AppKit
import ApplicationServices

struct SelectionContext {
    let text: String
    let focusedElement: AXUIElement
    let selectedTextRange: CFRange?
    let selectedTextBounds: CGRect?
    let appProcessIdentifier: pid_t
    let appBundleURL: URL?
    let appName: String
    let mouseLocation: NSPoint
}

import AppKit
import ApplicationServices

func copyAttr(_ attr: CFString, from el: AXUIElement) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr, &v) == .success else { return nil }
    return v
}

func dumpTextAreas(in root: AXUIElement, depth: Int = 0) {
    var queue: [AXUIElement] = [root]
    var n = 0
    while !queue.isEmpty {
        let el = queue.removeFirst()
        n += 1
        if n > 500 { break }
        let role = copyAttr(kAXRoleAttribute as CFString, from: el) as? String ?? ""
        if role == "AXTextArea" {
            let focused = copyAttr(kAXFocusedAttribute as CFString, from: el) as? Bool ?? false
            var selSet = DarwinBoolean(false)
            var valSet = DarwinBoolean(false)
            AXUIElementIsAttributeSettable(el, kAXSelectedTextAttribute as CFString, &selSet)
            AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &valSet)
            let value = (copyAttr(kAXValueAttribute as CFString, from: el) as? String) ?? ""
            let selected = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? ""
            var range = CFRange()
            if let rv = copyAttr(kAXSelectedTextRangeAttribute as CFString, from: el),
               CFGetTypeID(rv) == AXValueGetTypeID() {
                AXValueGetValue(rv as! AXValue, .cfRange, &range)
            }
            print("AXTextArea focused=\(focused) selSet=\(selSet.boolValue) valSet=\(valSet.boolValue) range=\(range.location),\(range.length) selLen=\(selected.count) valLen=\(value.count)")
            if !selected.isEmpty { print("  selected: \(selected.prefix(80))") }
        }
        if let kids = copyAttr(kAXChildrenAttribute as CFString, from: el) as? [AXUIElement] {
            queue.append(contentsOf: kids)
        }
    }
}

guard let app = NSWorkspace.shared.runningApplications.first(where: {
    ($0.localizedName ?? "").lowercased().contains("outlook")
}) else {
    fputs("Outlook not running\n", stderr)
    exit(1)
}

let axApp = AXUIElementCreateApplication(app.processIdentifier)
print("Outlook pid=\(app.processIdentifier)")
if let wins = copyAttr(kAXWindowsAttribute as CFString, from: axApp) as? [AXUIElement] {
    print("windows=\(wins.count)")
    for (i, w) in wins.enumerated() {
        let title = copyAttr(kAXTitleAttribute as CFString, from: w) as? String ?? ""
        print("--- window \(i): \(title)")
        dumpTextAreas(in: w)
    }
}

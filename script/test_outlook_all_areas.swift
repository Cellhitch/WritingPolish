import AppKit
import ApplicationServices

func copyAttr(_ attr: CFString, from el: AXUIElement) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr, &v) == .success else { return nil }
    return v
}

func cfRange(_ r: CFRange) -> AXValue? {
    var m = r
    return AXValueCreate(.cfRange, &m)
}

guard let app = NSWorkspace.shared.runningApplications.first(where: {
    ($0.localizedName ?? "").lowercased().contains("outlook")
}) else { exit(1) }

let axApp = AXUIElementCreateApplication(app.processIdentifier)
var areas: [AXUIElement] = []
func walk(_ root: AXUIElement) {
    var q = [root]
    var n = 0
    while !q.isEmpty {
        let el = q.removeFirst()
        n += 1
        if n > 500 { break }
        let role = copyAttr(kAXRoleAttribute as CFString, from: el) as? String ?? ""
        if role == "AXTextArea" {
            areas.append(el)
        }
        if let kids = copyAttr(kAXChildrenAttribute as CFString, from: el) as? [AXUIElement] {
            q.append(contentsOf: kids)
        }
    }
}
if let wins = copyAttr(kAXWindowsAttribute as CFString, from: axApp) as? [AXUIElement] {
    for w in wins { walk(w) }
}

print("areas=\(areas.count)")
for (i, el) in areas.enumerated() {
    let focused = copyAttr(kAXFocusedAttribute as CFString, from: el) as? Bool ?? false
    let valLen = ((copyAttr(kAXValueAttribute as CFString, from: el) as? String) ?? "").count
    let sel = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? ""
    var range = CFRange(location: 2, length: 8)
    if let rv = cfRange(range) {
        _ = AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, rv)
    }
    let replacement = "TEST\(i)_"
    let wr = AXUIElementSetAttributeValue(el, kAXSelectedTextAttribute as CFString, replacement as CFString)
    usleep(50_000)
    let selAfter = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? ""
    let val = (copyAttr(kAXValueAttribute as CFString, from: el) as? String) ?? ""
    print("area \(i) focused=\(focused) valLen=\(valLen) write=\(wr.rawValue) selAfter=\(selAfter.prefix(20)) valHas=\(val.contains(replacement))")
}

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

func findCompose(pid: pid_t) -> AXUIElement? {
    let axApp = AXUIElementCreateApplication(pid)
    var candidates: [AXUIElement] = []
    func walk(_ root: AXUIElement) {
        var q = [root]
        var n = 0
        while !q.isEmpty {
            let el = q.removeFirst()
            n += 1
            if n > 500 { break }
            let role = copyAttr(kAXRoleAttribute as CFString, from: el) as? String ?? ""
            if role == "AXTextArea" {
                var set = DarwinBoolean(false)
                AXUIElementIsAttributeSettable(el, kAXSelectedTextAttribute as CFString, &set)
                if set.boolValue { candidates.append(el) }
            }
            if let kids = copyAttr(kAXChildrenAttribute as CFString, from: el) as? [AXUIElement] {
                q.append(contentsOf: kids)
            }
        }
    }
    if let wins = copyAttr(kAXWindowsAttribute as CFString, from: axApp) as? [AXUIElement] {
        print("windows=\(wins.count)")
        for w in wins { walk(w) }
    } else {
        print("no windows attr")
    }
    print("candidates=\(candidates.count)")
    return candidates.first(where: { (copyAttr(kAXFocusedAttribute as CFString, from: $0) as? Bool) == true })
        ?? candidates.last
}

guard let app = NSWorkspace.shared.runningApplications.first(where: {
    ($0.localizedName ?? "").lowercased().contains("outlook")
}) else { exit(1) }

guard let el = findCompose(pid: app.processIdentifier) else {
    print("no compose element")
    exit(1)
}

let original = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? "Regards,"
var range = CFRange()
if let rv = copyAttr(kAXSelectedTextRangeAttribute as CFString, from: el),
   CFGetTypeID(rv) == AXValueGetTypeID() {
    AXValueGetValue(rv as! AXValue, .cfRange, &range)
}
print("before: range=\(range.location),\(range.length) original=\(original)")

app.activate()
usleep(120_000)

let axApp = AXUIElementCreateApplication(app.processIdentifier)
_ = AXUIElementSetAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, el)
usleep(50_000)

// simulate panel stole focus - check if range still valid
var range2 = CFRange()
if let rv = copyAttr(kAXSelectedTextRangeAttribute as CFString, from: el),
   CFGetTypeID(rv) == AXValueGetTypeID() {
    AXValueGetValue(rv as! AXValue, .cfRange, &range2)
}
print("after activate: range=\(range2.location),\(range2.length)")

if let rv = cfRange(range), range.length > 0 {
    let rr = AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, rv)
    print("restore range result=\(rr.rawValue)")
}

let replacement = "Best regards,"
let wr = AXUIElementSetAttributeValue(el, kAXSelectedTextAttribute as CFString, replacement as CFString)
print("write selected text result=\(wr.rawValue)")
usleep(80_000)
let sel = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? ""
let val = (copyAttr(kAXValueAttribute as CFString, from: el) as? String) ?? ""
print("after write sel=\(sel.prefix(40)) valContains=\(val.contains(replacement))")

import AppKit
import ApplicationServices
import Carbon

func copyAttr(_ attr: CFString, from el: AXUIElement) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr, &v) == .success else { return nil }
    return v
}

func cfRange(_ r: CFRange) -> AXValue? {
    var m = r
    return AXValueCreate(.cfRange, &m)
}

func sendPaste() {
    let src = CGEventSource(stateID: .hidSystemState)
    let down = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: false)
    down?.flags = .maskCommand
    up?.flags = .maskCommand
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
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
        if (copyAttr(kAXRoleAttribute as CFString, from: el) as? String) == "AXTextArea" {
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

guard areas.count >= 3 else { print("need 3 areas"); exit(1) }
let el = areas[2]
let replacement = "PASTE_OK_"

app.activate()
usleep(150_000)
_ = AXUIElementSetAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, el)
usleep(80_000)

let range = CFRange(location: 2, length: 8)
if let rv = cfRange(range) {
    let rr = AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, rv)
    print("restore range=\(rr.rawValue)")
}
usleep(80_000)
let selBefore = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? ""
print("sel before paste: \(selBefore)")

let pb = NSPasteboard.general
let prev = pb.string(forType: .string)
pb.clearContents()
pb.setString(replacement, forType: .string)
sendPaste()
usleep(250_000)

let selAfter = (copyAttr(kAXSelectedTextAttribute as CFString, from: el) as? String) ?? ""
let val = (copyAttr(kAXValueAttribute as CFString, from: el) as? String) ?? ""
print("sel after paste: \(selAfter)")
print("val contains: \(val.contains(replacement))")
if let prev { pb.clearContents(); pb.setString(prev, forType: .string) }

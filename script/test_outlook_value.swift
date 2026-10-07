import AppKit
import ApplicationServices

func copyAttr(_ attr: CFString, from el: AXUIElement) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, attr, &v) == .success else { return nil }
    return v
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

for (i, el) in areas.enumerated() {
    guard let value = copyAttr(kAXValueAttribute as CFString, from: el) as? String, !value.isEmpty else {
        print("area \(i): empty")
        continue
    }
    let ns = value as NSString
    let range = ns.range(of: "Regards,")
    guard range.location != NSNotFound else {
        print("area \(i): Regards, not found")
        continue
    }
    let newValue = ns.replacingCharacters(in: range, with: "VALUE_OK_") as String
    let wr = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, newValue as CFString)
    usleep(100_000)
    let readback = (copyAttr(kAXValueAttribute as CFString, from: el) as? String) ?? ""
    print("area \(i) write=\(wr.rawValue) readbackHas=\(readback.contains("VALUE_OK_"))")
}

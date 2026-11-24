import AppKit

struct ClipboardSnapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]
    let replacementChangeCount: Int

    static func replace(on pasteboard: NSPasteboard, with text: String) -> ClipboardSnapshot {
        let items = (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(
                item.types.compactMap { type in
                    item.data(forType: type).map { (type, $0) }
                },
                uniquingKeysWith: { first, _ in first }
            )
        }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return ClipboardSnapshot(items: items, replacementChangeCount: pasteboard.changeCount)
    }

    func restore(on pasteboard: NSPasteboard) {
        guard pasteboard.changeCount == replacementChangeCount else { return }
        pasteboard.clearContents()
        let restored = items.map { values in
            let item = NSPasteboardItem()
            for (type, data) in values { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pasteboard.writeObjects(restored) }
    }
}

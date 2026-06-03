import AppKit
import SwiftUI

final class FloatingButtonController {
    var onClick: ((SelectionContext) -> Void)?

    private let panel: NSPanel
    private var context: SelectionContext?

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 40, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false

        panel.contentView = NSHostingView(
            rootView: FloatingButtonView { [weak self] in
                self?.trigger()
            }
        )
    }

    func show(for context: SelectionContext) {
        self.context = context

        let size = NSSize(width: 40, height: 40)
        let mouse = context.mouseLocation
        panel.setFrame(
            NSRect(
                x: mouse.x + 12,
                y: max(mouse.y - 48, 0),
                width: size.width,
                height: size.height
            ),
            display: true
        )
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
        context = nil
    }

    private func trigger() {
        guard let context else {
            return
        }

        onClick?(context)
    }
}

import AppKit
import SwiftUI

final class FloatingButtonController {
    var onImproveClick: ((SelectionContext) -> Void)?
    var onQuickReplaceClick: ((SelectionContext) -> Void)?

    private let panel: NSPanel
    private var context: SelectionContext?

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 96, height: 48),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false

        let hostingView = NSHostingView(
            rootView: FloatingButtonView(
                onImprove: { [weak self] in
                    self?.triggerImprove()
                },
                onQuickReplace: { [weak self] in
                    self?.triggerQuickReplace()
                }
            )
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
    }

    func show(for context: SelectionContext) {
        self.context = context

        let size = NSSize(width: 96, height: 48)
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

    private func triggerImprove() {
        guard let context else {
            return
        }

        onImproveClick?(context)
    }

    private func triggerQuickReplace() {
        guard let context else {
            return
        }

        onQuickReplaceClick?(context)
    }
}

import AppKit
import SwiftUI

final class FloatingButtonController {
    var onImproveClick: ((SelectionContext) -> Void)?
    var onQuickReplaceClick: ((SelectionContext) -> Void)?
    var onCustomClick: ((SelectionContext) -> Void)?
    var onQuickActionClick: ((SelectionContext) -> Void)?

    private let panel: NSPanel
    private let model = FloatingButtonModel()
    private var context: SelectionContext?

    init() {
        let initialWidth = FloatingBarLayout.windowWidth(quickActionTitle: model.quickActionTitle)
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: initialWidth, height: FloatingBarLayout.windowHeight),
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
                model: model,
                onImprove: { [weak self] in
                    self?.triggerImprove()
                },
                onQuickReplace: { [weak self] in
                    self?.triggerQuickReplace()
                },
                onCustom: { [weak self] in
                    guard let self, let context = self.context else { return }
                    self.onCustomClick?(context)
                },
                onQuickAction: { [weak self] in
                    guard let self, let context = self.context else { return }
                    self.onQuickActionClick?(context)
                }
            )
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
    }

    func setQuickActionTitle(_ title: String) {
        let resolved = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = resolved.isEmpty ? AppSettings.defaultQuickActionName : resolved
        model.quickActionTitle = displayTitle
    }

    func show(for context: SelectionContext) {
        self.context = context

        let size = NSSize(
            width: FloatingBarLayout.windowWidth(quickActionTitle: model.quickActionTitle),
            height: FloatingBarLayout.windowHeight
        )
        let mouse = context.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(mouse.x + 12, screen.minX), max(screen.minX, screen.maxX - size.width))
        let y = min(max(mouse.y - size.height, screen.minY), max(screen.minY, screen.maxY - size.height))
        panel.setFrame(
            NSRect(
                x: x,
                y: y,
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

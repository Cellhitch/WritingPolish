import AppKit
import SwiftUI

final class SuggestionPanelModel: ObservableObject {
    @Published var originalText: String = ""
    @Published var appName: String = ""
    @Published var isLoading: Bool = false
    @Published var suggestions: [String] = []
    @Published var errorMessage: String?
    @Published var panelSize: CGSize = SuggestionsPanelController.Layout.loadingSize
}

final class SuggestionsPanelController {
    enum Layout {
        static let width: CGFloat = 560
        static let minHeight: CGFloat = 220
        static let loadingSize = CGSize(width: width, height: 220)
        static let screenMargin: CGFloat = 16
    }

    var onUse: ((String) -> Void)?
    var onCopy: ((String) -> Void)?
    private(set) var context: SelectionContext?

    private let panel: NSPanel
    private let model = SuggestionPanelModel()

    init() {
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Layout.loadingSize),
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
            rootView: SuggestionsPanelView(
                model: model,
                onUse: { [weak self] suggestion in
                    self?.onUse?(suggestion)
                },
                onCopy: { [weak self] suggestion in
                    self?.onCopy?(suggestion)
                },
                onClose: { [weak self] in
                    self?.close()
                }
            )
        )
    }

    func showLoading(for context: SelectionContext) {
        self.context = context
        model.originalText = context.text
        model.appName = context.appName
        model.isLoading = true
        model.suggestions = []
        model.errorMessage = nil
        model.panelSize = Layout.loadingSize
        showNearMouse(context.mouseLocation, size: model.panelSize)
    }

    func showSuggestions(_ suggestions: [String]) {
        model.isLoading = false
        model.errorMessage = nil
        model.suggestions = suggestions

        let mouse = context?.mouseLocation ?? NSEvent.mouseLocation
        model.panelSize = preferredPanelSize(for: suggestions, near: mouse)
        showNearMouse(mouse, size: model.panelSize)
    }

    func showError(_ message: String) {
        model.isLoading = false
        model.suggestions = []
        model.errorMessage = message

        let mouse = context?.mouseLocation ?? NSEvent.mouseLocation
        model.panelSize = preferredPanelSize(forError: message, near: mouse)
        showNearMouse(mouse, size: model.panelSize)
    }

    func close() {
        panel.orderOut(nil)
        context = nil
    }

    private func showNearMouse(_ mouse: NSPoint, size: NSSize) {
        let frame = NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let x = min(
            max(mouse.x + 12, frame.minX + Layout.screenMargin),
            frame.maxX - size.width - Layout.screenMargin
        )
        let y = min(
            max(mouse.y - size.height - 12, frame.minY + Layout.screenMargin),
            frame.maxY - size.height - Layout.screenMargin
        )

        panel.setFrame(
            NSRect(x: x, y: y, width: size.width, height: size.height),
            display: true
        )
        panel.orderFrontRegardless()
    }

    private func preferredPanelSize(for suggestions: [String], near mouse: NSPoint) -> CGSize {
        let screenHeight = visibleFrame(containing: mouse).height
        let maxHeight = max(Layout.minHeight, screenHeight - (Layout.screenMargin * 2))
        let textWidth = Layout.width - 72

        let rowsHeight = suggestions.reduce(CGFloat.zero) { total, suggestion in
            total + estimatedTextHeight(suggestion, width: textWidth)
                + 74
        }
        let interRowSpacing = CGFloat(max(0, suggestions.count - 1)) * 10
        let desiredHeight = 32 + 36 + 14 + rowsHeight + interRowSpacing

        return CGSize(
            width: Layout.width,
            height: min(max(ceil(desiredHeight), Layout.minHeight), maxHeight)
        )
    }

    private func preferredPanelSize(forError message: String, near mouse: NSPoint) -> CGSize {
        let screenHeight = visibleFrame(containing: mouse).height
        let maxHeight = max(Layout.minHeight, screenHeight - (Layout.screenMargin * 2))
        let desiredHeight = 32 + 36 + 14 + estimatedTextHeight(message, width: Layout.width - 64) + 24

        return CGSize(
            width: Layout.width,
            height: min(max(ceil(desiredHeight), Layout.minHeight), maxHeight)
        )
    }

    private func visibleFrame(containing point: NSPoint) -> NSRect {
        NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func estimatedTextHeight(_ text: String, width: CGFloat) -> CGFloat {
        let attributed = NSAttributedString(
            string: text.isEmpty ? " " : text,
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]
        )
        let rect = attributed.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )

        return ceil(rect.height)
    }
}

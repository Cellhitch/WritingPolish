import AppKit
import SwiftUI

// Borderless non-activating panels don't become key by default,
// which prevents SwiftUI buttons from receiving clicks.
private final class ClickablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// NSHostingView subclass that accepts first mouse so clicks register
// even when the panel isn't key window.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        // When shown as a non-activating panel over another app (e.g. Outlook),
        // we need to explicitly activate ourselves so the SwiftUI responder chain
        // for buttons works. We will immediately re-activate the target app
        // later during the Replace flow.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        super.mouseDown(with: event)
    }
}

final class SuggestionPanelModel: ObservableObject {
    @Published var originalText: String = ""
    @Published var appName: String = ""
    @Published var apiName: String = ""
    @Published var isLoading: Bool = false
    @Published var loadingMessage: String = "Improving selected text..."
    @Published var suggestions: [String] = []
    @Published var errorMessage: String?
    @Published var panelSize: CGSize = SuggestionsPanelController.Layout.loadingSize
    @Published var selectedSuggestionIndex: Int?
    @Published var customMode = false
    @Published var customInput = ""
    @Published var customPrompt = ""
    @Published var customResults: [String] = []
    @Published var customLoading = false
    @Published var customError: String?
    @Published var quickActionMode = false
    @Published var quickActionTitle = ""
    @Published var quickActionResult: String?
}

final class SuggestionsPanelController {
    enum Layout {
        static let width: CGFloat = 460
        static let minHeight: CGFloat = 230
        static let minResultHeight: CGFloat = 340
        static let resultChromeHeight: CGFloat = 260
        static let contentHorizontalPadding: CGFloat = 32
        static let loadingSize = CGSize(width: width, height: 200)
        static let screenMargin: CGFloat = 16
    }

    var onUse: ((String) -> Void)?
    var onCopy: ((String) -> Void)?
    var onRetry: ((SelectionContext) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onSwitchAPI: ((SelectionContext) -> Void)?
    var onCustom: ((SelectionContext, String, String) -> Void)?
    private(set) var context: SelectionContext?

    private let panel: NSPanel
    private let model = SuggestionPanelModel()
    private var keyboardMonitor: Any?

    init() {
        panel = ClickablePanel(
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

        panel.contentView = FirstMouseHostingView(
            rootView: SuggestionsPanelView(
                model: model,
                onUse: { [weak self] suggestion in
                    self?.onUse?(suggestion)
                },
                onCopy: { [weak self] suggestion in
                    self?.onCopy?(suggestion)
                },
                onRetry: { [weak self] in
                    guard let self, let context = self.context else {
                        return
                    }
                    self.onRetry?(context)
                },
                onOpenSettings: { [weak self] in
                    self?.onOpenSettings?()
                },
                onSwitchAPI: { [weak self] in
                    guard let self, let context = self.context else {
                        return
                    }
                    self.onSwitchAPI?(context)
                },
                onCustom: { [weak self] input, prompt in
                    guard let self, let context = self.context else { return }
                    self.model.customLoading = true
                    self.model.customError = nil
                    self.onCustom?(context, input, prompt)
                },
                onClose: { [weak self] in
                    self?.close()
                }
            )
        )
    }

    func setAPIName(_ name: String) {
        model.apiName = name
    }

    func showLoading(for context: SelectionContext) {
        self.context = context
        model.originalText = context.text
        model.appName = context.appName
        model.isLoading = true
        model.loadingMessage = "Improving selected text..."
        model.suggestions = []
        model.errorMessage = nil
        model.selectedSuggestionIndex = nil
        model.customMode = false
        model.customInput = context.text
        model.customPrompt = ""
        model.customResults = []
        model.customLoading = false
        model.customError = nil
        model.quickActionMode = false
        model.quickActionTitle = ""
        model.quickActionResult = nil
        model.panelSize = Layout.loadingSize
        showNearMouse(context.mouseLocation, size: model.panelSize)
    }

    func showQuickActionLoading(title: String, for context: SelectionContext) {
        showLoading(for: context)
        model.quickActionMode = true
        model.quickActionTitle = title
        model.loadingMessage = "Running \(title)..."
    }

    func showQuickActionResult(_ result: String, title: String) {
        model.isLoading = false
        model.errorMessage = nil
        model.quickActionMode = true
        model.quickActionTitle = title
        model.quickActionResult = result

        let mouse = context?.mouseLocation ?? NSEvent.mouseLocation
        model.panelSize = preferredPanelSize(for: [result], original: model.originalText, near: mouse)
        showNearMouse(mouse, size: model.panelSize)
        installKeyboardMonitor()
    }

    func showSuggestions(_ suggestions: [String]) {
        let visibleSuggestions = Array(suggestions.prefix(2))
        model.isLoading = false
        model.errorMessage = nil
        model.suggestions = visibleSuggestions
        model.selectedSuggestionIndex = visibleSuggestions.isEmpty ? nil : 0

        let mouse = context?.mouseLocation ?? NSEvent.mouseLocation
        model.panelSize = preferredPanelSize(for: visibleSuggestions, original: model.originalText, near: mouse)
        showNearMouse(mouse, size: model.panelSize)
        installKeyboardMonitor()
    }

    func showCustomEntry(for context: SelectionContext) {
        showLoading(for: context)
        model.isLoading = false
        model.customMode = true
        model.panelSize = preferredPanelSize(for: [], original: "", near: context.mouseLocation)
        showNearMouse(context.mouseLocation, size: model.panelSize)
    }

    func showError(_ message: String) {
        model.isLoading = false
        model.suggestions = []
        model.errorMessage = message
        model.selectedSuggestionIndex = nil

        let mouse = context?.mouseLocation ?? NSEvent.mouseLocation
        model.panelSize = preferredPanelSize(forError: message, near: mouse)
        showNearMouse(mouse, size: model.panelSize)
    }

    func showCustomResults(_ results: [String], for context: SelectionContext) {
        guard self.context?.appProcessIdentifier == context.appProcessIdentifier,
              self.context?.text == context.text else { return }
        model.customLoading = false
        model.customResults = results
        model.customError = nil
    }

    func showCustomError(_ message: String, for context: SelectionContext) {
        guard self.context?.appProcessIdentifier == context.appProcessIdentifier,
              self.context?.text == context.text else { return }
        model.customLoading = false
        model.customError = message
    }

    func close() {
        removeKeyboardMonitor()
        panel.orderOut(nil)
        context = nil
    }

    private func installKeyboardMonitor() {
        removeKeyboardMonitor()
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !model.customMode else {
                return event
            }

            if event.keyCode == 53 {
                close()
                return nil
            }

            guard !model.quickActionMode, !model.suggestions.isEmpty else {
                return event
            }

            let digits = CharacterSet.decimalDigits
            guard let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first,
                  digits.contains(scalar) else {
                return event
            }

            let index = Int(String(scalar))! - 1
            guard model.suggestions.indices.contains(index) else {
                return event
            }

            NSLog("WritingPolish: keyboard shortcut %d fired", index + 1)
            onUse?(model.suggestions[index])
            return nil
        }
    }

    private func removeKeyboardMonitor() {
        if let keyboardMonitor {
            NSEvent.removeMonitor(keyboardMonitor)
            self.keyboardMonitor = nil
        }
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
        // Force the panel to become key so that SwiftUI buttons inside it can receive clicks.
        // This is necessary because the panel uses .nonactivatingPanel style.
        panel.makeKeyAndOrderFront(nil)
    }

    private func preferredPanelSize(
        for suggestions: [String],
        original: String,
        near mouse: NSPoint
    ) -> CGSize {
        let screenHeight = visibleFrame(containing: mouse).height
        let maxHeight = max(Layout.minHeight, screenHeight - (Layout.screenMargin * 2))
        let textWidth = Layout.width - Layout.contentHorizontalPadding

        let trimmedOriginal = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalHeight = trimmedOriginal.isEmpty
            ? 0
            : estimatedTextHeight(trimmedOriginal, width: textWidth, font: Theme.serifFont(size: 14))
        let suggestionHeight = suggestions
            .map { estimatedTextHeight($0, width: textWidth, font: Theme.serifFont(size: 16.5)) }
            .max() ?? 0
        let desiredHeight = Layout.resultChromeHeight + originalHeight + suggestionHeight

        return CGSize(
            width: Layout.width,
            height: min(max(ceil(desiredHeight), Layout.minResultHeight), maxHeight)
        )
    }

    private func preferredPanelSize(forError message: String, near mouse: NSPoint) -> CGSize {
        let screenHeight = visibleFrame(containing: mouse).height
        let maxHeight = max(Layout.minHeight, screenHeight - (Layout.screenMargin * 2))
        let desiredHeight = 82 + estimatedTextHeight(message, width: Layout.width - 64, font: .systemFont(ofSize: 14)) + 42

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

    private func estimatedTextHeight(_ text: String, width: CGFloat, font: NSFont) -> CGFloat {
        let attributed = NSAttributedString(
            string: text.isEmpty ? " " : text,
            attributes: [.font: font]
        )
        let rect = attributed.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )

        return ceil(rect.height)
    }
}

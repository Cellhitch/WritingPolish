import AppKit
import ApplicationServices
import Carbon
import OSLog

final class SelectionMonitor {
    private static let logger = Logger(subsystem: "com.hitch.WritingPolish", category: "selection")

    var onSelection: ((SelectionContext) -> Void)?
    var onClear: (() -> Void)?

    private let settings: AppSettings
    private let permissionController: AccessibilityPermissionController
    private var eventMonitors: [Any] = []
    private var debounceTimer: Timer?
    private var delayedClipboardFallbackTimer: Timer?
    private var pollingTimer: Timer?
    private var lastSelectionFingerprint: String?
    private var lastSelectionSeenAt: Date?
    private var lastSelectionAppProcessIdentifier: pid_t?
    private var clipboardFallbackAllowedUntil: Date?
    private var automationPermissionRetryAfterByBundleIdentifier: [String: Date] = [:]
    private let currentProcessIdentifier = NSRunningApplication.current.processIdentifier
    private let selectionClearGraceInterval: TimeInterval = 2.0

    init(settings: AppSettings, permissionController: AccessibilityPermissionController) {
        self.settings = settings
        self.permissionController = permissionController
    }

    func start() {
        guard eventMonitors.isEmpty else {
            return
        }

        let mask: NSEvent.EventTypeMask = [.leftMouseUp, .keyUp]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard !Self.isCopyCommandKeyUp(event) else {
                return
            }
            self?.scheduleSelectionInspection(allowClipboardFallback: true)
        }) {
            eventMonitors.append(monitor)
        }

        startPolling()
        scheduleSelectionInspection()
    }

    func stop() {
        debounceTimer?.invalidate()
        debounceTimer = nil
        delayedClipboardFallbackTimer?.invalidate()
        delayedClipboardFallbackTimer = nil
        pollingTimer?.invalidate()
        pollingTimer = nil
        lastSelectionFingerprint = nil
        lastSelectionSeenAt = nil
        lastSelectionAppProcessIdentifier = nil
        clipboardFallbackAllowedUntil = nil

        eventMonitors.forEach { monitor in
            NSEvent.removeMonitor(monitor)
        }
        eventMonitors.removeAll()
    }

    func refreshAfterSettingsChange() {
        if settings.isSelectionHelperEnabled {
            startPolling()
            scheduleSelectionInspection()
        } else {
            pollingTimer?.invalidate()
            pollingTimer = nil
            delayedClipboardFallbackTimer?.invalidate()
            delayedClipboardFallbackTimer = nil
            lastSelectionFingerprint = nil
            lastSelectionSeenAt = nil
            lastSelectionAppProcessIdentifier = nil
            clipboardFallbackAllowedUntil = nil
            onClear?()
        }
    }

    private func scheduleSelectionInspection(allowClipboardFallback: Bool = false) {
        if allowClipboardFallback {
            clipboardFallbackAllowedUntil = Date().addingTimeInterval(1.4)
            delayedClipboardFallbackTimer?.invalidate()
            delayedClipboardFallbackTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: false) { [weak self] _ in
                self?.inspectSelection(allowClipboardFallback: self?.isClipboardFallbackActive() ?? false)
            }
        }

        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            let activeFallback = self?.isClipboardFallbackActive() ?? false
            self?.inspectSelection(allowClipboardFallback: allowClipboardFallback || activeFallback)
        }
    }

    private func startPolling() {
        guard pollingTimer == nil else {
            return
        }

        pollingTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
            self?.inspectSelection(allowClipboardFallback: self?.isClipboardFallbackActive() ?? false)
        }
        RunLoop.main.add(pollingTimer!, forMode: .common)
    }

    private func isClipboardFallbackActive() -> Bool {
        guard let clipboardFallbackAllowedUntil else {
            return false
        }

        guard Date() <= clipboardFallbackAllowedUntil else {
            self.clipboardFallbackAllowedUntil = nil
            return false
        }

        return true
    }

    private func inspectSelection(allowClipboardFallback: Bool) {
        permissionController.refresh()

        guard settings.isSelectionHelperEnabled, permissionController.isTrusted else {
            lastSelectionFingerprint = nil
            lastSelectionSeenAt = nil
            lastSelectionAppProcessIdentifier = nil
            onClear?()
            return
        }

        guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
              frontmostApp.processIdentifier != currentProcessIdentifier else {
            lastSelectionFingerprint = nil
            lastSelectionSeenAt = nil
            lastSelectionAppProcessIdentifier = nil
            onClear?()
            return
        }

        let appElement = AXUIElementCreateApplication(frontmostApp.processIdentifier)
        let focusedElement = copyFocusedElement(from: appElement)

        let selection = focusedElement.flatMap {
            findSelection(
                appElement: appElement,
                focusedElement: $0
            )
        }

        let selectedText: String
        let selectedElement: AXUIElement
        let selectedRange: CFRange?
        let selectedBounds: CGRect?

        let detectionSource: String

        if let selection {
            selectedText = selection.text
            selectedElement = selection.element
            selectedRange = copySelectedRange(from: selectedElement)
            selectedBounds = copySelectedBounds(from: selectedElement, range: selectedRange)
            detectionSource = "accessibility"
        } else if allowClipboardFallback,
                  needsClipboardSelectionFallback(for: frontmostApp),
                  let chromeSelection = copySelectedTextViaChromeJavaScript(for: frontmostApp)
                    ?? copySelectedTextViaClipboardFallback(for: frontmostApp) {
            selectedText = chromeSelection
            selectedElement = focusedElement ?? appElement
            selectedRange = nil
            selectedBounds = nil
            detectionSource = "chrome-fallback"
        } else {
            if allowClipboardFallback, needsClipboardSelectionFallback(for: frontmostApp), focusedElement == nil {
                Self.logger.info("Chrome clipboard fallback skipped because focused AX element was unavailable and no copied text was found app=\(frontmostApp.localizedName ?? "unknown", privacy: .public)")
            }
            clearSelectionUnlessRecentlySeen(in: frontmostApp.processIdentifier)
            return
        }

        let trimmed = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 4_000 else {
            clearSelectionUnlessRecentlySeen(in: frontmostApp.processIdentifier)
            return
        }

        let fingerprint = "\(frontmostApp.processIdentifier)|\(trimmed)"
        if fingerprint == lastSelectionFingerprint {
            lastSelectionSeenAt = Date()
            lastSelectionAppProcessIdentifier = frontmostApp.processIdentifier
            return
        }
        lastSelectionFingerprint = fingerprint
        lastSelectionSeenAt = Date()
        lastSelectionAppProcessIdentifier = frontmostApp.processIdentifier

        Self.logger.info("Selection detected source=\(detectionSource, privacy: .public) app=\(frontmostApp.localizedName ?? "unknown", privacy: .public) len=\(trimmed.count)")

        let context = SelectionContext(
            text: trimmed,
            focusedElement: selectedElement,
            selectedTextRange: selectedRange,
            selectedTextBounds: selectedBounds,
            appProcessIdentifier: frontmostApp.processIdentifier,
            appBundleURL: frontmostApp.bundleURL,
            appName: frontmostApp.localizedName ?? "the current app",
            mouseLocation: NSEvent.mouseLocation
        )

        onSelection?(context)
    }

    private func clearSelectionUnlessRecentlySeen(in appProcessIdentifier: pid_t) {
        if let lastSelectionSeenAt,
           lastSelectionAppProcessIdentifier == appProcessIdentifier,
           Date().timeIntervalSince(lastSelectionSeenAt) < selectionClearGraceInterval {
            return
        }

        lastSelectionFingerprint = nil
        lastSelectionSeenAt = nil
        lastSelectionAppProcessIdentifier = nil
        onClear?()
    }

    private func copyFocusedElement(from appElement: AXUIElement) -> AXUIElement? {
        guard let focusedValue = copyAttribute(
            kAXFocusedUIElementAttribute as CFString,
            from: appElement
        ), CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else {
            return nil
        }

        return (focusedValue as! AXUIElement)
    }

    private static func isCopyCommandKeyUp(_ event: NSEvent) -> Bool {
        event.type == .keyUp
            && event.keyCode == 0x08
            && event.modifierFlags.contains(.command)
    }

    private func needsClipboardSelectionFallback(for app: NSRunningApplication) -> Bool {
        let appName = (app.localizedName ?? "").lowercased()
        let bundleIdentifier = (app.bundleIdentifier ?? "").lowercased()

        return appName.contains("chrome")
            || appName.contains("chromium")
            || appName.contains("edge")
            || appName.contains("brave")
            || bundleIdentifier.contains("chrome")
            || bundleIdentifier.contains("chromium")
            || bundleIdentifier.contains("edge")
            || bundleIdentifier.contains("brave")
    }

    private func copySelectedTextViaChromeJavaScript(for app: NSRunningApplication) -> String? {
        guard let bundleIdentifier = app.bundleIdentifier else {
            return nil
        }
        guard requestAutomationPermissionIfNeeded(
            for: bundleIdentifier,
            appName: app.localizedName ?? "Chrome"
        ) else {
            return nil
        }

        let scriptSource = """
        tell application id "\(appleScriptEscaped(bundleIdentifier))"
            if not (exists window 1) then return ""
            return execute active tab of window 1 javascript "\(appleScriptEscaped(Self.chromeSelectionJavaScript))"
        end tell
        """

        var errorInfo: NSDictionary?
        guard let result = NSAppleScript(source: scriptSource)?.executeAndReturnError(&errorInfo) else {
            let message = (errorInfo?[NSAppleScript.errorMessage] as? String) ?? "unknown"
            Self.logger.info("Chrome JavaScript selection fallback failed app=\(app.localizedName ?? "unknown", privacy: .public) error=\(message, privacy: .public)")
            return nil
        }

        guard let text = result.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            Self.logger.info("Chrome JavaScript selection fallback found no text app=\(app.localizedName ?? "unknown", privacy: .public)")
            return nil
        }

        Self.logger.info("Chrome JavaScript selection fallback copied text app=\(app.localizedName ?? "unknown", privacy: .public) len=\(text.count)")
        return text
    }

    private func requestAutomationPermissionIfNeeded(for bundleIdentifier: String, appName: String) -> Bool {
        if let retryAfter = automationPermissionRetryAfterByBundleIdentifier[bundleIdentifier],
           retryAfter > Date() {
            return false
        }

        let descriptor = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier)
        guard var target = descriptor.aeDesc?.pointee else {
            Self.logger.info("Chrome Automation permission check failed because target descriptor was unavailable app=\(appName, privacy: .public)")
            return false
        }

        let status = AEDeterminePermissionToAutomateTarget(
            &target,
            typeWildCard,
            typeWildCard,
            true
        )

        guard status == noErr else {
            automationPermissionRetryAfterByBundleIdentifier[bundleIdentifier] = Date().addingTimeInterval(30)
            Self.logger.info("Chrome Automation permission denied app=\(appName, privacy: .public) status=\(status)")
            return false
        }

        automationPermissionRetryAfterByBundleIdentifier.removeValue(forKey: bundleIdentifier)
        return true
    }

    private func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    private func copySelectedTextViaClipboardFallback(for app: NSRunningApplication) -> String? {
        let pasteboard = NSPasteboard.general
        let previousItems = pasteboard.pasteboardItems ?? []

        pasteboard.clearContents()
        defer {
            pasteboard.clearContents()
            if !previousItems.isEmpty {
                pasteboard.writeObjects(previousItems)
            }
        }

        sendCopyKeystroke()

        let deadline = Date().addingTimeInterval(0.35)
        var copiedText: String?
        while Date() < deadline {
            if let text = pasteboard.string(forType: .string),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                copiedText = text
                break
            }
            Thread.sleep(forTimeInterval: 0.04)
        }

        guard let copiedText else {
            Self.logger.info("Clipboard selection fallback found no text app=\(app.localizedName ?? "unknown", privacy: .public)")
            return nil
        }

        Self.logger.info("Clipboard selection fallback copied text app=\(app.localizedName ?? "unknown", privacy: .public) len=\(copiedText.count)")
        return copiedText
    }

    private func sendCopyKeystroke() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private static let chromeSelectionJavaScript = """
    (() => {
      const readSelection = (win) => {
        try {
          const doc = win.document;
          const active = doc.activeElement;
          if (active) {
            const tag = active.tagName;
            if (tag === "TEXTAREA" || tag === "INPUT") {
              if (tag === "INPUT" && active.type === "password") return "";
              const start = active.selectionStart;
              const end = active.selectionEnd;
              if (typeof start === "number" && typeof end === "number" && end > start) {
                return active.value.substring(start, end);
              }
            }
            if (tag === "IFRAME" && active.contentWindow) {
              const frameText = readSelection(active.contentWindow);
              if (frameText && frameText.trim()) return frameText;
            }
          }

          const selection = win.getSelection ? win.getSelection().toString() : "";
          if (selection && selection.trim()) return selection;

          for (let index = 0; index < win.frames.length; index += 1) {
            const frameText = readSelection(win.frames[index]);
            if (frameText && frameText.trim()) return frameText;
          }
        } catch (_) {}
        return "";
      };
      return readSelection(window);
    })();
    """

    private func findSelection(
        appElement: AXUIElement,
        focusedElement: AXUIElement
    ) -> (element: AXUIElement, text: String)? {
        if let text = copyAttribute(kAXSelectedTextAttribute as CFString, from: focusedElement) as? String,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (focusedElement, text)
        }

        if let selection = findSelectionInTree(root: focusedElement) {
            return selection
        }

        guard let focusedWindowValue = copyAttribute(kAXFocusedWindowAttribute as CFString, from: appElement),
              CFGetTypeID(focusedWindowValue) == AXUIElementGetTypeID() else {
            return nil
        }

        return findSelectionInTree(root: focusedWindowValue as! AXUIElement)
    }

    private func findSelectionInTree(root: AXUIElement) -> (element: AXUIElement, text: String)? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var visited = 0

        while let (element, depth) = queue.first {
            queue.removeFirst()
            visited += 1
            guard visited <= 250, depth <= 8 else {
                continue
            }

            if let text = copyAttribute(kAXSelectedTextAttribute as CFString, from: element) as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (element, text)
            }

            guard let children = copyAttribute(kAXChildrenAttribute as CFString, from: element) as? [AXUIElement] else {
                continue
            }

            for child in children {
                queue.append((child, depth + 1))
            }
        }

        return nil
    }

    private func copyAttribute(_ attribute: CFString, from element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard result == .success else {
            return nil
        }
        return value
    }

    private func copySelectedRange(from element: AXUIElement) -> CFRange? {
        guard let value = copyAttribute(kAXSelectedTextRangeAttribute as CFString, from: element),
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }

        var range = CFRange()
        if AXValueGetValue(value as! AXValue, .cfRange, &range) {
            return range
        }
        return nil
    }

    private func copySelectedBounds(from element: AXUIElement, range: CFRange?) -> CGRect? {
        guard var range else {
            return nil
        }
        guard let rangeValue = AXValueCreate(.cfRange, &range) else {
            return nil
        }

        var parameterizedValue: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &parameterizedValue
        )
        guard result == .success,
              let axValue = parameterizedValue,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }

        var rect = CGRect.zero
        guard AXValueGetValue(axValue as! AXValue, .cgRect, &rect) else {
            return nil
        }
        return rect
    }
}

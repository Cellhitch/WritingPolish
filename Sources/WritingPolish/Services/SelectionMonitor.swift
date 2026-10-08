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
    /// Last non-WritingPolish frontmost app — used when Services steals focus.
    private(set) var lastKnownFrontApp: NSRunningApplication?
    private var clipboardFallbackAllowedUntil: Date?
    private var automationPermissionRetryAfterByBundleIdentifier: [String: Date] = [:]
    private var mouseDownLocation: NSPoint?
    private var chromeSelectionProbeAllowed = false
    private var lastChromeJavaScriptProbeAt: Date?
    private var lastCopyKeystrokeAt: Date?
    private var accessibilityEnabledChromiumPIDs: Set<pid_t> = []
    private var hasShownChromeJavaScriptDisabledAlert = false
    private let chromeJavaScriptProbeInterval: TimeInterval = 0.9
    private let copyKeystrokeMinimumInterval: TimeInterval = 1.5
    private let selectionDragThreshold: CGFloat = 4
    private let currentProcessIdentifier = NSRunningApplication.current.processIdentifier
    private let selectionClearGraceInterval: TimeInterval = 2.0
    private let inspectionQueue = DispatchQueue(
        label: "com.hitch.WritingPolish.selection-inspection",
        qos: .userInitiated
    )

    // Set to true while a paste replacement is in flight so the clipboard
    // fallback doesn't overwrite the replacement string with a stray Cmd+C.
    var isPasteInProgress: Bool = false

    init(settings: AppSettings, permissionController: AccessibilityPermissionController) {
        self.settings = settings
        self.permissionController = permissionController
    }

    func start() {
        guard eventMonitors.isEmpty else {
            return
        }

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .keyUp]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard let self else { return }
            guard !Self.isCopyCommandKeyUp(event) else {
                return
            }

            switch event.type {
            case .leftMouseDown:
                self.mouseDownLocation = NSEvent.mouseLocation
                if let front = NSWorkspace.shared.frontmostApplication,
                   front.processIdentifier != self.currentProcessIdentifier {
                    self.lastKnownFrontApp = front
                }
            case .leftMouseUp:
                let end = NSEvent.mouseLocation
                let dragDistance: CGFloat
                if let start = self.mouseDownLocation {
                    let dx = end.x - start.x
                    let dy = end.y - start.y
                    dragDistance = sqrt(dx * dx + dy * dy)
                } else {
                    dragDistance = 0
                }
                self.mouseDownLocation = nil

                let likelyTextSelection = dragDistance >= self.selectionDragThreshold || event.clickCount >= 2
                self.chromeSelectionProbeAllowed = likelyTextSelection

                let frontApp = NSWorkspace.shared.frontmostApplication
                let allowClipboard = frontApp.map { self.isOutlookApp($0) && likelyTextSelection } ?? false
                self.scheduleSelectionInspection(allowClipboardFallback: allowClipboard)
            case .keyUp:
                guard Self.isLikelySelectionKeyUp(event) else {
                    return
                }
                self.chromeSelectionProbeAllowed = true
                let frontApp = NSWorkspace.shared.frontmostApplication
                let allowClipboard = frontApp.map { self.isOutlookApp($0) } ?? false
                self.scheduleSelectionInspection(allowClipboardFallback: allowClipboard)
            default:
                break
            }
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
        mouseDownLocation = nil
        chromeSelectionProbeAllowed = false
        lastChromeJavaScriptProbeAt = nil
        lastCopyKeystrokeAt = nil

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
            mouseDownLocation = nil
            chromeSelectionProbeAllowed = false
            lastChromeJavaScriptProbeAt = nil
            onClear?()
        }
    }

    private func scheduleSelectionInspection(allowClipboardFallback: Bool = false) {
        if allowClipboardFallback {
            clipboardFallbackAllowedUntil = Date().addingTimeInterval(1.4)
            delayedClipboardFallbackTimer?.invalidate()
            delayedClipboardFallbackTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.inspectSelection(
                    allowClipboardFallback: self.isClipboardFallbackActive(),
                    allowChromeJavaScriptProbe: self.chromeSelectionProbeAllowed,
                    isPeriodicPoll: false
                )
            }
        }

        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            guard let self else { return }
            let activeFallback = self.isClipboardFallbackActive()
            self.inspectSelection(
                allowClipboardFallback: allowClipboardFallback || activeFallback,
                allowChromeJavaScriptProbe: self.chromeSelectionProbeAllowed,
                isPeriodicPoll: false
            )
        }
    }

    private func startPolling() {
        guard pollingTimer == nil else {
            return
        }

        pollingTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
            guard let self else { return }
            
            // If we don't have an active selection, periodic polling is unnecessary
            // and can cause UI jitter in apps like System Settings due to constant AX queries.
            // We rely on mouse/keyboard events to detect *new* selections.
            guard self.lastSelectionFingerprint != nil else {
                return
            }
            
            let allowChromeProbe = self.hasRecentChromeSelection()
            self.inspectSelection(
                allowClipboardFallback: false,
                allowChromeJavaScriptProbe: allowChromeProbe,
                isPeriodicPoll: true
            )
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

    /// Captures the current frontmost-app selection on demand (Services / menu bar).
    /// Works even when Selection Helper is paused, as long as Accessibility is granted.
    func captureCurrentSelection(completion: @escaping (SelectionContext?) -> Void) {
        let mouseLocation = NSEvent.mouseLocation
        inspectionQueue.async { [weak self] in
            let context = self?.buildSelectionContext(
                allowClipboardFallback: true,
                allowChromeJavaScriptProbe: true,
                requireSelectionHelper: false,
                mouseLocation: mouseLocation
            )
            DispatchQueue.main.async {
                completion(context)
            }
        }
    }

    private func inspectSelection(
        allowClipboardFallback: Bool,
        allowChromeJavaScriptProbe: Bool = false,
        isPeriodicPoll: Bool = false
    ) {
        let mouseLocation = NSEvent.mouseLocation
        inspectionQueue.async { [weak self] in
            self?.performSelectionInspection(
                allowClipboardFallback: allowClipboardFallback,
                allowChromeJavaScriptProbe: allowChromeJavaScriptProbe,
                isPeriodicPoll: isPeriodicPoll,
                mouseLocation: mouseLocation
            )
        }
    }

    private func performSelectionInspection(
        allowClipboardFallback: Bool,
        allowChromeJavaScriptProbe: Bool,
        isPeriodicPoll: Bool,
        mouseLocation: NSPoint
    ) {
        guard let context = buildSelectionContext(
            allowClipboardFallback: allowClipboardFallback,
            allowChromeJavaScriptProbe: allowChromeJavaScriptProbe,
            requireSelectionHelper: true,
            skipDeepSearchUnlessOutlook: isPeriodicPoll,
            mouseLocation: mouseLocation,
            onNoSelection: { [weak self] appPID in
                self?.clearSelectionUnlessRecentlySeen(in: appPID)
            },
            onDisabled: { [weak self] in
                self?.lastSelectionFingerprint = nil
                self?.lastSelectionSeenAt = nil
                self?.lastSelectionAppProcessIdentifier = nil
                self?.dispatchClear()
            }
        ) else {
            return
        }

        let trimmed = context.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = "\(context.appProcessIdentifier)|\(trimmed)"
        if fingerprint == lastSelectionFingerprint {
            lastSelectionSeenAt = Date()
            lastSelectionAppProcessIdentifier = context.appProcessIdentifier
            return
        }
        lastSelectionFingerprint = fingerprint
        lastSelectionSeenAt = Date()
        lastSelectionAppProcessIdentifier = context.appProcessIdentifier

        Self.logger.info("Selection detected source=monitor app=\(context.appName, privacy: .public) len=\(trimmed.count)")

        DispatchQueue.main.async { [weak self] in
            self?.onSelection?(context)
        }
    }

    private func buildSelectionContext(
        allowClipboardFallback: Bool,
        allowChromeJavaScriptProbe: Bool,
        requireSelectionHelper: Bool,
        skipDeepSearchUnlessOutlook: Bool = false,
        mouseLocation: NSPoint,
        onNoSelection: ((pid_t) -> Void)? = nil,
        onDisabled: (() -> Void)? = nil
    ) -> SelectionContext? {
        permissionController.refresh()

        if requireSelectionHelper {
            guard settings.isSelectionHelperEnabled, permissionController.isTrusted else {
                onDisabled?()
                return nil
            }
        } else {
            guard permissionController.isTrusted else {
                return nil
            }
        }

        guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
              frontmostApp.processIdentifier != currentProcessIdentifier else {
            onDisabled?()
            return nil
        }

        lastKnownFrontApp = frontmostApp

        let appElement = AXUIElementCreateApplication(frontmostApp.processIdentifier)
        enableChromiumAccessibilityIfNeeded(for: frontmostApp, appElement: appElement)
        let focusedElement = copyFocusedElement(from: appElement)
        let isOutlook = isOutlookApp(frontmostApp)
        let skipDeepSearch = skipDeepSearchUnlessOutlook && !isOutlook

        let selection = focusedElement.flatMap {
            findSelection(
                appElement: appElement,
                focusedElement: $0,
                isOutlook: isOutlook,
                skipDeepSearch: skipDeepSearch
            )
        }

        let selectedText: String
        let selectedElement: AXUIElement
        let selectedRange: CFRange?
        let selectedBounds: CGRect?

        if let selection {
            selectedText = selection.text
            selectedElement = selection.element
            selectedRange = copySelectedRange(from: selectedElement)
            selectedBounds = copySelectedBounds(from: selectedElement, range: selectedRange)
        } else if allowClipboardFallback,
                  isOutlook,
                  !isPasteInProgress {
            let realElement = findSettableTextElement(appElement: appElement) ?? focusedElement ?? appElement
            let rangeBeforeClipboard = copySelectedRange(from: realElement)

            guard let clipboardSelection = copySelectedTextViaClipboardFallback(for: frontmostApp) else {
                onNoSelection?(frontmostApp.processIdentifier)
                return nil
            }
            selectedText = clipboardSelection
            selectedElement = realElement
            let rangeAfterClipboard = copySelectedRange(from: realElement)
            var resolvedRange = rangeBeforeClipboard ?? rangeAfterClipboard
            if resolvedRange == nil || resolvedRange?.length == 0,
               let value = copyAttribute(kAXValueAttribute as CFString, from: realElement) as? String,
               let textRange = SelectionTextMatching.findOriginalRange(in: value, original: clipboardSelection) {
                resolvedRange = CFRange(location: textRange.location, length: textRange.length)
            }
            selectedRange = resolvedRange
            selectedBounds = copySelectedBounds(from: realElement, range: selectedRange)
        } else if isChromiumApp(frontmostApp),
                  allowChromeJavaScriptProbe,
                  (skipDeepSearchUnlessOutlook ? shouldRunChromeJavaScriptProbe() : true),
                  !isPasteInProgress,
                  let chromeSelection = copySelectedTextViaChromeJavaScript(for: frontmostApp) {
            let realElement = findSettableTextElement(appElement: appElement) ?? focusedElement ?? appElement
            selectedText = chromeSelection
            selectedElement = realElement
            selectedRange = copySelectedRange(from: realElement)
            selectedBounds = copySelectedBounds(from: realElement, range: selectedRange)
        } else {
            onNoSelection?(frontmostApp.processIdentifier)
            return nil
        }

        let trimmed = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 4_000 else {
            onNoSelection?(frontmostApp.processIdentifier)
            return nil
        }

        return SelectionContext(
            text: selectedText,
            focusedElement: selectedElement,
            selectedTextRange: selectedRange,
            selectedTextBounds: selectedBounds,
            appProcessIdentifier: frontmostApp.processIdentifier,
            appBundleURL: frontmostApp.bundleURL,
            appName: frontmostApp.localizedName ?? "the current app",
            mouseLocation: mouseLocation
        )
    }

    private func dispatchClear() {
        DispatchQueue.main.async { [weak self] in
            self?.onClear?()
        }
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
        dispatchClear()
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

    /// Only react to keyboard events that likely changed the text selection.
    /// Treating every keyUp as a selection probe caused repeated Cmd+C in Outlook
    /// while typing, which macOS beeps when nothing is selected.
    private static func isLikelySelectionKeyUp(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let arrowKeys: Set<UInt16> = [123, 124, 125, 126]

        if flags.contains(.command), event.keyCode == 0x00 {
            return true
        }

        if flags.contains(.shift), arrowKeys.contains(event.keyCode) {
            return true
        }

        return false
    }

    private func isOutlookApp(_ app: NSRunningApplication) -> Bool {
        let appName = (app.localizedName ?? "").lowercased()
        let bundleIdentifier = (app.bundleIdentifier ?? "").lowercased()
        return appName.contains("outlook") || bundleIdentifier.contains("outlook")
    }

    private func hasRecentChromeSelection() -> Bool {
        guard let pid = lastSelectionAppProcessIdentifier,
              let seenAt = lastSelectionSeenAt,
              lastSelectionFingerprint != nil,
              Date().timeIntervalSince(seenAt) < selectionClearGraceInterval,
              let app = NSRunningApplication(processIdentifier: pid),
              isChromiumApp(app) else {
            return false
        }
        return true
    }

    /// Chromium only builds its web-content accessibility tree when it believes an assistive
    /// technology is attached. Without this, AXSelectedText is empty for page content and the
    /// sparkle never appears.
    private func enableChromiumAccessibilityIfNeeded(for app: NSRunningApplication, appElement: AXUIElement) {
        guard isChromiumApp(app),
              !accessibilityEnabledChromiumPIDs.contains(app.processIdentifier) else {
            return
        }
        accessibilityEnabledChromiumPIDs.insert(app.processIdentifier)
        let manual = AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let enhanced = AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        Self.logger.info("Enabled Chromium accessibility app=\(app.localizedName ?? "unknown", privacy: .public) manual=\(manual.rawValue) enhanced=\(enhanced.rawValue)")
    }

    private func notifyChromeJavaScriptDisabledIfNeeded(appName: String, errorNumber: Int?) {
        // Error 12 means "Allow JavaScript from Apple Events" is off in Chrome.
        guard errorNumber == 12, !hasShownChromeJavaScriptDisabledAlert else {
            return
        }
        hasShownChromeJavaScriptDisabledAlert = true
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "WritingPolish needs one Chrome setting"
            alert.informativeText = "In \(appName), choose View > Developer > Allow JavaScript from Apple Events, then select text again. This lets WritingPolish read and replace text in web editors."
            alert.alertStyle = .informational
            alert.runModal()
        }
    }

    private func shouldRunChromeJavaScriptProbe() -> Bool {
        guard let lastChromeJavaScriptProbeAt else {
            return true
        }
        return Date().timeIntervalSince(lastChromeJavaScriptProbeAt) >= chromeJavaScriptProbeInterval
    }

    private func isChromiumApp(_ app: NSRunningApplication) -> Bool {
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

        lastChromeJavaScriptProbeAt = Date()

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
            notifyChromeJavaScriptDisabledIfNeeded(
                appName: app.localizedName ?? "Chrome",
                errorNumber: errorInfo?[NSAppleScript.errorNumber] as? Int
            )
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
        let previousChangeCount = pasteboard.changeCount

        sendCopyKeystroke()

        // Poll on a background thread so we don't block the main RunLoop.
        // Maximum wait: 350 ms in 40 ms slices.
        let deadline = Date().addingTimeInterval(0.35)
        var copiedText: String?
        while Date() < deadline {
            usleep(40_000)
            if pasteboard.changeCount != previousChangeCount,
               let text = pasteboard.string(forType: .string),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                copiedText = text
                break
            }
        }

        guard let copiedText else {
            Self.logger.info("Clipboard selection fallback found no text app=\(app.localizedName ?? "unknown", privacy: .public)")
            return nil
        }

        Self.logger.info("Clipboard selection fallback copied text app=\(app.localizedName ?? "unknown", privacy: .public) len=\(copiedText.count)")
        return copiedText
    }

    private func sendCopyKeystroke() {
        if let lastCopyKeystrokeAt,
           Date().timeIntervalSince(lastCopyKeystrokeAt) < copyKeystrokeMinimumInterval {
            return
        }
        lastCopyKeystrokeAt = Date()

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
        focusedElement: AXUIElement,
        isOutlook: Bool,
        skipDeepSearch: Bool
    ) -> (element: AXUIElement, text: String)? {
        if let text = copyAttribute(kAXSelectedTextAttribute as CFString, from: focusedElement) as? String,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (focusedElement, text)
        }
        
        if skipDeepSearch {
            return nil
        }

        if let selection = findSelectionInTree(root: focusedElement, isOutlook: isOutlook) {
            return selection
        }

        guard let focusedWindowValue = copyAttribute(kAXFocusedWindowAttribute as CFString, from: appElement),
              CFGetTypeID(focusedWindowValue) == AXUIElementGetTypeID() else {
            return nil
        }

        return findSelectionInTree(root: focusedWindowValue as! AXUIElement, isOutlook: isOutlook)
    }

    // Find the first AXTextArea/AXTextField in the focused window whose
    // AXSelectedText attribute is settable — this is Outlook's compose body.
    private func findSettableTextElement(appElement: AXUIElement) -> AXUIElement? {
        guard let windowValue = copyAttribute(kAXFocusedWindowAttribute as CFString, from: appElement),
              CFGetTypeID(windowValue) == AXUIElementGetTypeID() else {
            return nil
        }
        let window = windowValue as! AXUIElement
        return findSettableTextElementInTree(root: window)
    }

    private func findSettableTextElementInTree(root: AXUIElement) -> AXUIElement? {
        var queue: [AXUIElement] = [root]
        var visited = 0
        var candidates: [AXUIElement] = []

        while !queue.isEmpty {
            let element = queue.removeFirst()
            visited += 1
            guard visited <= 4000 else { break }

            let role = copyAttribute(kAXRoleAttribute as CFString, from: element) as? String ?? ""
            if role == "AXTextArea" || role == "AXTextField" {
                var settable = false as DarwinBoolean
                AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable)
                if settable.boolValue {
                    candidates.append(element)
                }
            }

            if let children = copyAttribute(kAXChildrenAttribute as CFString, from: element) as? [AXUIElement] {
                queue.append(contentsOf: children)
            }
        }

        if let focused = candidates.first(where: {
            (copyAttribute(kAXFocusedAttribute as CFString, from: $0) as? Bool) == true
        }) {
            return focused
        }

        for element in candidates.reversed() {
            if let selected = copyAttribute(kAXSelectedTextAttribute as CFString, from: element) as? String,
               !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return element
            }
        }

        // Outlook nests duplicate compose editors; the editable one is usually the last match.
        return candidates.last
    }

    private func findSelectionInTree(root: AXUIElement, isOutlook: Bool) -> (element: AXUIElement, text: String)? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var visited = 0
        let maxVisited = isOutlook ? 2500 : 150
        let maxDepth = isOutlook ? 12 : 6

        while let (element, depth) = queue.first {
            queue.removeFirst()
            visited += 1
            guard visited <= maxVisited, depth <= maxDepth else {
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

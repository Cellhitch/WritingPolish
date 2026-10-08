import AppKit
import ApplicationServices
import Carbon
import OSLog

enum TextReplacementService {
    private static let logger = Logger(subsystem: "com.hitch.WritingPolish", category: "replacement")
    private static var automationPermissionRetryAfterByBundleIdentifier: [String: Date] = [:]

    /// Human-readable reason for the most recent failed replacement, for the caller to show.
    private(set) static var lastFailureHint: String?

    private static func replacementPause(_ interval: TimeInterval) {
        guard interval > 0 else { return }
        usleep(useconds_t(interval * 1_000_000))
    }

    static func replaceSelection(in context: SelectionContext, with replacement: String) -> Bool {
        lastFailureHint = nil
        if context.appName.lowercased().contains("outlook") {
            return replaceOutlookComposeText(in: context, with: replacement)
        }

        if isChromiumBrowser(context) {
            return replaceChromiumSelection(in: context, with: replacement)
        }

        if setSelectedTextDirectly(in: context, replacement: replacement) {
            return true
        }

        return pasteReplacement(into: context, replacement: replacement)
    }

    private static func replaceChromiumSelection(in context: SelectionContext, with replacement: String) -> Bool {
        activateOriginalApp(context)
        _ = waitForFrontmostApp(processIdentifier: context.appProcessIdentifier, timeout: 1.2)
        replacementPause(0.20)

        // Prefer JavaScript: Services / LLM wait usually clears Chrome's live selection,
        // so paste alone often inserts nowhere useful while still reporting success.
        if replaceChromeSelectionViaJavaScript(in: context, replacement: replacement) {
            NSLog("WritingPolish: Chrome replace succeeded via JavaScript")
            return true
        }

        // Second JS attempt after another activate — Gmail/Outlook Web can be slow to focus.
        activateOriginalApp(context)
        _ = waitForFrontmostApp(processIdentifier: context.appProcessIdentifier, timeout: 0.8)
        replacementPause(0.25)
        if replaceChromeSelectionViaJavaScript(in: context, replacement: replacement) {
            NSLog("WritingPolish: Chrome replace succeeded via JavaScript (retry)")
            return true
        }

        if replaceChromiumViaPaste(in: context, replacement: replacement) {
            NSLog("WritingPolish: Chrome replace succeeded via paste")
            return true
        }

        // JavaScript from Apple Events may be disabled or Automation denied. Chrome keeps its
        // live selection while inactive, so fall back to Accessibility, then a single paste.
        if setSelectedTextDirectly(in: context, replacement: replacement) {
            NSLog("WritingPolish: Chrome replace succeeded via Accessibility")
            return true
        }

        if lastChromeJavaScriptFailedForPermission {
            activateOriginalApp(context)
            _ = waitForFrontmostApp(processIdentifier: context.appProcessIdentifier, timeout: 0.8)
            replacementPause(0.25)
            if pasteReplacement(into: context, replacement: replacement) {
                NSLog("WritingPolish: Chrome replace attempted via plain paste (JavaScript unavailable)")
                lastFailureHint = chromeSetupHint
                return true
            }
        }

        lastFailureHint = chromeSetupHint
        NSLog("WritingPolish: Chrome replace failed")
        return false
    }

    private static let chromeSetupHint = "If this keeps failing in Chrome, open View > Developer > Allow JavaScript from Apple Events and allow WritingPolish under System Settings > Privacy & Security > Automation."

    private static var lastChromeJavaScriptFailedForPermission = false

    private static func replaceChromiumViaPaste(in context: SelectionContext, replacement: String) -> Bool {
        // AX ranges for web content are unreliable, so always let the page re-select the text.
        guard reselectChromeTextViaJavaScript(in: context) else {
            logger.info("Chrome paste skipped — JS reselect failed")
            return false
        }

        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)
        setPasteboardOnMain(pasteboard, string: replacement)

        activateOriginalApp(context)
        _ = waitForFrontmostApp(processIdentifier: context.appProcessIdentifier, timeout: 0.8)
        replacementPause(0.35)
        sendPasteKeystroke(to: context.appProcessIdentifier)

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            restorePasteboardOnMain(pasteboard, previousString: previousString)
        }

        // Best-effort: verify via JS that original is gone / replacement present.
        replacementPause(0.2)
        if chromePageContainsText(in: context, text: replacement) {
            return true
        }
        if !chromePageContainsText(in: context, text: context.text) {
            // Original gone — likely replaced even if we can't find the new string exactly.
            return true
        }

        logger.info("Chrome paste did not verify replacement in page")
        return false
    }

    /// Outlook clears live selection once WritingPolish becomes active. Only replace the
    /// selected range via AXSelectedText so the rest of the email keeps its formatting.
    private static func replaceOutlookComposeText(in context: SelectionContext, with replacement: String) -> Bool {
        guard let composeElement = resolveOutlookComposeElement(
            appProcessIdentifier: context.appProcessIdentifier,
            originalText: context.text,
            fallback: context.focusedElement
        ) else {
            NSLog("WritingPolish: Outlook replace failed — compose element not found")
            return false
        }

        prepareOutlookComposeFocus(
            processIdentifier: context.appProcessIdentifier,
            composeElement: composeElement,
            selectionBounds: context.selectedTextBounds
        )

        let original = context.text
        let pid = context.appProcessIdentifier
        let storedRange = context.selectedTextRange

        if replaceOutlookViaUnicodeTyping(
            composeElement: composeElement,
            processIdentifier: pid,
            original: original,
            replacement: replacement,
            storedRange: storedRange
        ) {
            NSLog("WritingPolish: Outlook replace succeeded via unicode typing")
            return true
        }

        if outlookTextAlreadyReplaced(composeElement: composeElement, original: original, replacement: replacement) {
            NSLog("WritingPolish: Outlook replacement already present after typing; skipping fallbacks to avoid duplicate input")
            return true
        }

        if replaceOutlookViaPaste(
            composeElement: composeElement,
            processIdentifier: pid,
            original: original,
            replacement: replacement,
            storedRange: storedRange
        ) {
            NSLog("WritingPolish: Outlook replace succeeded via paste")
            return true
        }

        if outlookTextAlreadyReplaced(composeElement: composeElement, original: original, replacement: replacement) {
            NSLog("WritingPolish: Outlook replacement already present after paste; skipping fallbacks to avoid duplicate input")
            return true
        }

        if replaceOutlookViaValueSubstring(
            composeElement: composeElement,
            original: original,
            replacement: replacement,
            storedRange: storedRange
        ) {
            NSLog("WritingPolish: Outlook replace succeeded via AXValue fallback (format may change)")
            return true
        }

        NSLog("WritingPolish: Outlook replace failed — could not update only the selected range")
        return false
    }

    /// A slow-to-update compose body can fail verification even though the text landed.
    /// Retrying with another insertion method in that case is what produced doubled text.
    private static func outlookTextAlreadyReplaced(
        composeElement: AXUIElement,
        original: String,
        replacement: String
    ) -> Bool {
        replacementPause(0.25)
        guard let value = copyAttribute(kAXValueAttribute as CFString, from: composeElement) as? String else {
            return false
        }
        guard SelectionTextMatching.valueContainsReplacement(value, replacement: replacement) else {
            return false
        }
        let originalStillPresent = SelectionTextMatching.findOriginalRange(in: value, original: original) != nil
        let replacementContainsOriginal = SelectionTextMatching.valueContainsReplacement(replacement, replacement: original)
        return !originalStillPresent || replacementContainsOriginal
    }

    private static func prepareOutlookComposeFocus(
        processIdentifier: pid_t,
        composeElement: AXUIElement,
        selectionBounds: CGRect?
    ) {
        NSRunningApplication(processIdentifier: processIdentifier)?
            .activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
        _ = waitForFrontmostApp(processIdentifier: processIdentifier, timeout: 0.9)

        let appElement = AXUIElementCreateApplication(processIdentifier)
        _ = AXUIElementSetAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            composeElement
        )
        _ = AXUIElementPerformAction(composeElement, kAXRaiseAction as CFString)
        replacementPause(0.08)

        if let selectionBounds,
           selectionBounds.width > 1,
           selectionBounds.height > 1 {
            clickAtScreenPoint(
                CGPoint(x: selectionBounds.midX, y: selectionBounds.midY),
                processIdentifier: processIdentifier
            )
            replacementPause(0.08)
        }
    }

    private static func waitForFrontmostApp(processIdentifier: pid_t, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier {
                return true
            }
            usleep(30_000)
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier
    }

    private static func replaceOutlookViaUnicodeTyping(
        composeElement: AXUIElement,
        processIdentifier: pid_t,
        original: String,
        replacement: String,
        storedRange: CFRange?
    ) -> Bool {
        guard restoreOutlookSelectionRange(
            composeElement: composeElement,
            original: original,
            storedRange: storedRange
        ) else {
            NSLog("WritingPolish: Outlook typing failed — could not restore selection range")
            return false
        }

        replacementPause(0.08)
        sendUnicodeText(replacement, to: processIdentifier)
        return outlookReplaceVerifiedWithRetry(
            composeElement: composeElement,
            original: original,
            replacement: replacement,
            storedRange: storedRange
        )
    }

    private static func replaceOutlookViaPaste(
        composeElement: AXUIElement,
        processIdentifier: pid_t,
        original: String,
        replacement: String,
        storedRange: CFRange?
    ) -> Bool {
        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)

        setPasteboardOnMain(pasteboard, string: replacement)

        guard restoreOutlookSelectionRange(
            composeElement: composeElement,
            original: original,
            storedRange: storedRange
        ) else {
            NSLog("WritingPolish: Outlook paste failed — could not restore selection range")
            restorePasteboardOnMain(pasteboard, previousString: previousString)
            return false
        }

        replacementPause(0.10)
        sendPasteKeystroke(to: processIdentifier)

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            restorePasteboardOnMain(pasteboard, previousString: previousString)
        }

        return outlookReplaceVerifiedWithRetry(
            composeElement: composeElement,
            original: original,
            replacement: replacement,
            storedRange: storedRange
        )
    }

    private static func outlookReplaceVerifiedWithRetry(
        composeElement: AXUIElement,
        original: String,
        replacement: String,
        storedRange: CFRange?
    ) -> Bool {
        for delay in [0.06, 0.12, 0.20] {
            replacementPause(delay)
            if outlookReplaceVerified(
                composeElement: composeElement,
                original: original,
                replacement: replacement,
                storedRange: storedRange
            ) {
                return true
            }
        }
        return false
    }

    private static func setPasteboardOnMain(_ pasteboard: NSPasteboard, string: String) {
        runOnMainThread {
            pasteboard.clearContents()
            pasteboard.setString(string, forType: .string)
        }
    }

    private static func restorePasteboardOnMain(_ pasteboard: NSPasteboard, previousString: String?) {
        runOnMainThread {
            pasteboard.clearContents()
            if let previousString {
                pasteboard.setString(previousString, forType: .string)
            }
        }
    }

    private static func runOnMainThread(_ work: () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    private static func replaceOutlookViaValueSubstring(
        composeElement: AXUIElement,
        original: String,
        replacement: String,
        storedRange: CFRange?
    ) -> Bool {
        guard var value = copyAttribute(kAXValueAttribute as CFString, from: composeElement) as? String else {
            return false
        }

        let nsValue = value as NSString
        let range: NSRange
        if let storedRange,
           storedRange.length > 0,
           storedRange.location + storedRange.length <= nsValue.length {
            range = NSRange(location: storedRange.location, length: storedRange.length)
        } else if let found = SelectionTextMatching.findOriginalRange(in: value, original: original) {
            range = found
        } else {
            return false
        }

        value = nsValue.replacingCharacters(in: range, with: replacement) as String
        let writeResult = AXUIElementSetAttributeValue(
            composeElement,
            kAXValueAttribute as CFString,
            value as CFTypeRef
        )
        guard writeResult == .success else {
            return false
        }

        replacementPause(0.08)
        guard let readback = copyAttribute(kAXValueAttribute as CFString, from: composeElement) as? String else {
            return false
        }

        return SelectionTextMatching.valueContainsReplacement(readback, replacement: replacement)
    }

    private static func restoreOutlookSelectionRange(
        composeElement: AXUIElement,
        original: String,
        storedRange: CFRange?
    ) -> Bool {
        if let storedRange,
           storedRange.length > 0,
           let rangeValue = cfRangeValue(storedRange) {
            let result = AXUIElementSetAttributeValue(
                composeElement,
                kAXSelectedTextRangeAttribute as CFString,
                rangeValue
            )
            if result == .success {
                return true
            }
        }

        guard let value = copyAttribute(kAXValueAttribute as CFString, from: composeElement) as? String,
              let range = SelectionTextMatching.findOriginalRange(in: value, original: original),
              let rangeValue = cfRangeValue(CFRange(location: range.location, length: range.length)) else {
            return false
        }

        let result = AXUIElementSetAttributeValue(
            composeElement,
            kAXSelectedTextRangeAttribute as CFString,
            rangeValue
        )
        guard result == .success else {
            return false
        }

        if let selected = copyAttribute(kAXSelectedTextAttribute as CFString, from: composeElement) as? String {
            return SelectionTextMatching.selectionTextsMatch(selected, original)
                || !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        return true
    }

    private static func outlookReplaceVerified(
        composeElement: AXUIElement,
        original: String,
        replacement: String,
        storedRange: CFRange?
    ) -> Bool {
        if let selectedText = copyAttribute(kAXSelectedTextAttribute as CFString, from: composeElement) as? String,
           SelectionTextMatching.selectionTextsMatch(selectedText, replacement) {
            return true
        }

        guard let value = copyAttribute(kAXValueAttribute as CFString, from: composeElement) as? String else {
            return false
        }

        let nsValue = value as NSString
        guard SelectionTextMatching.valueContainsReplacement(value, replacement: replacement) else {
            return false
        }

        if let storedRange,
           storedRange.location >= 0,
           storedRange.location < nsValue.length {
            let sliceLength = min(max(storedRange.length, replacement.count) + 32, nsValue.length - storedRange.location)
            let slice = nsValue.substring(with: NSRange(location: storedRange.location, length: sliceLength))
            if SelectionTextMatching.valueContainsReplacement(slice, replacement: replacement),
               !SelectionTextMatching.selectionTextsMatch(slice, original) {
                return true
            }
        }

        if let range = SelectionTextMatching.findOriginalRange(in: value, original: original) {
            let sliceLength = min(max(range.length, replacement.count) + 32, nsValue.length - range.location)
            let slice = nsValue.substring(with: NSRange(location: range.location, length: sliceLength))
            if SelectionTextMatching.valueContainsReplacement(slice, replacement: replacement) {
                return true
            }
        }

        return !SelectionTextMatching.selectionTextsMatch(value, original)
    }

    private static func cfRangeValue(_ range: CFRange) -> AXValue? {
        var mutableRange = range
        return AXValueCreate(.cfRange, &mutableRange)
    }

    private static func resolveOutlookComposeElement(
        appProcessIdentifier: pid_t,
        originalText: String,
        fallback: AXUIElement
    ) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(appProcessIdentifier)
        var candidates: [AXUIElement] = []

        if let windows = copyAttribute(kAXWindowsAttribute as CFString, from: appElement) as? [AXUIElement] {
            for window in windows {
                collectOutlookComposeCandidates(in: window, into: &candidates)
            }
        } else if let focusedWindow = copyAttribute(kAXFocusedWindowAttribute as CFString, from: appElement),
                  CFGetTypeID(focusedWindow) == AXUIElementGetTypeID() {
            collectOutlookComposeCandidates(in: focusedWindow as! AXUIElement, into: &candidates)
        }

        if candidates.isEmpty {
            candidates.append(fallback)
        }

        let matching = candidates.filter { element in
            guard let value = copyAttribute(kAXValueAttribute as CFString, from: element) as? String else {
                return false
            }
            return SelectionTextMatching.findOriginalRange(in: value, original: originalText) != nil
        }

        let pool = matching.isEmpty ? candidates : matching
        let withContent = pool.filter { element in
            guard let value = copyAttribute(kAXValueAttribute as CFString, from: element) as? String else {
                return false
            }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let usePool = withContent.isEmpty ? pool : withContent

        if let focused = usePool.first(where: {
            (copyAttribute(kAXFocusedAttribute as CFString, from: $0) as? Bool) == true
        }) {
            return focused
        }

        return usePool.last ?? fallback
    }

    private static func collectOutlookComposeCandidates(in root: AXUIElement, into candidates: inout [AXUIElement]) {
        var queue: [AXUIElement] = [root]
        var visited = 0

        while !queue.isEmpty {
            let element = queue.removeFirst()
            visited += 1
            guard visited <= 4000 else { break }

            let role = copyAttribute(kAXRoleAttribute as CFString, from: element) as? String ?? ""
            if role == "AXTextArea" {
                var selectedTextSettable = false as DarwinBoolean
                AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &selectedTextSettable)
                if selectedTextSettable.boolValue {
                    candidates.append(element)
                }
            }

            if let children = copyAttribute(kAXChildrenAttribute as CFString, from: element) as? [AXUIElement] {
                queue.append(contentsOf: children)
            }
        }
    }

    private static func setSelectedTextDirectly(in context: SelectionContext, replacement: String) -> Bool {
        let result = AXUIElementSetAttributeValue(
            context.focusedElement,
            kAXSelectedTextAttribute as CFString,
            replacement as CFTypeRef
        )

        guard result == .success else {
            logger.info("AXSelectedText direct replace failed result=\(result.rawValue)")
            return false
        }

        guard let selectedText = copyAttribute(
            kAXSelectedTextAttribute as CFString,
            from: context.focusedElement
        ) as? String else {
            let verifiedByValue = valueReflectsReplacement(context, replacement: replacement)
            logger.info("AXSelectedText direct replace returned success and selection is no longer readable verified_by_value=\(verifiedByValue)")
            return verifiedByValue
        }

        let stillOriginal = selectedText.trimmingCharacters(in: .whitespacesAndNewlines) == context.text
        logger.info("AXSelectedText direct replace success still_original=\(stillOriginal)")
        return !stillOriginal
    }

    private static func pasteReplacement(into context: SelectionContext, replacement: String) -> Bool {
        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)
        setPasteboardOnMain(pasteboard, string: replacement)
        logger.info("Paste fallback prepared app=\(context.appName, privacy: .public) replacement_len=\(replacement.count)")

        activateOriginalApp(context)
        _ = waitForFrontmostApp(processIdentifier: context.appProcessIdentifier, timeout: 0.8)

        let pasteDelay: Double = isBrowser(context) ? 0.85 : 0.55
        replacementPause(pasteDelay)
        restoreFocusAndSelection(context)
        replacementPause(0.06)
        sendPasteKeystroke(to: context.appProcessIdentifier)

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            restorePasteboardOnMain(pasteboard, previousString: previousString)
            logger.info("Paste fallback restored pasteboard")
        }

        return true
    }

    private static func isBrowser(_ context: SelectionContext) -> Bool {
        let appName = context.appName.lowercased()
        let bundleIdentifier = context.appBundleURL?.deletingPathExtension().lastPathComponent.lowercased() ?? ""
        return appName.contains("chrome")
            || appName.contains("edge")
            || appName.contains("brave")
            || appName.contains("firefox")
            || appName.contains("safari")
            || bundleIdentifier.contains("chrome")
            || bundleIdentifier.contains("edge")
            || bundleIdentifier.contains("brave")
            || bundleIdentifier.contains("firefox")
            || bundleIdentifier.contains("safari")
    }

    private static func isChromiumBrowser(_ context: SelectionContext) -> Bool {
        let appName = context.appName.lowercased()
        let bundleIdentifier = NSRunningApplication(processIdentifier: context.appProcessIdentifier)?
            .bundleIdentifier?
            .lowercased() ?? ""

        return appName.contains("chrome")
            || appName.contains("chromium")
            || appName.contains("edge")
            || appName.contains("brave")
            || bundleIdentifier.contains("chrome")
            || bundleIdentifier.contains("chromium")
            || bundleIdentifier.contains("edge")
            || bundleIdentifier.contains("brave")
    }

    private static func replaceChromeSelectionViaJavaScript(
        in context: SelectionContext,
        replacement: String
    ) -> Bool {
        let status = runChromeJavaScript(
            in: context,
            script: chromeReplacementJavaScript(
                original: context.text,
                replacement: replacement
            )
        )
        logger.info("Chrome JavaScript replace status=\(status ?? "nil", privacy: .public)")
        guard status?.hasPrefix("OK") == true else {
            return false
        }

        replacementPause(0.2)
        let present = chromePageContainsText(in: context, text: replacement)
        let originalGone = !chromePageContainsText(in: context, text: context.text)
        let replacementContainsOriginal = SelectionTextMatching.valueContainsReplacement(replacement, replacement: context.text)
        logger.info("Chrome JavaScript replace verify present=\(present) original_gone=\(originalGone)")
        return present && (originalGone || replacementContainsOriginal)
    }

    private static func reselectChromeTextViaJavaScript(in context: SelectionContext) -> Bool {
        let status = runChromeJavaScript(
            in: context,
            script: chromeReselectJavaScript(original: context.text)
        )
        logger.info("Chrome JavaScript reselect status=\(status ?? "nil", privacy: .public)")
        return status == "OK"
    }

    private static func chromePageContainsText(in context: SelectionContext, text: String) -> Bool {
        let status = runChromeJavaScript(
            in: context,
            script: chromeContainsJavaScript(text: text)
        )
        return status == "YES"
    }

    private static func runChromeJavaScript(
        in context: SelectionContext,
        script: String
    ) -> String? {
        guard let bundleIdentifier = NSRunningApplication(processIdentifier: context.appProcessIdentifier)?
            .bundleIdentifier else {
            logger.info("Chrome JavaScript failed because bundle identifier was unavailable")
            return nil
        }

        guard requestAutomationPermissionIfNeeded(
            for: bundleIdentifier,
            appName: context.appName
        ) else {
            lastChromeJavaScriptFailedForPermission = true
            return nil
        }

        lastChromeJavaScriptFailedForPermission = false
        let scriptSource = """
        tell application id "\(appleScriptEscaped(bundleIdentifier))"
            if not (exists window 1) then return "NO_WINDOW"
            return execute active tab of window 1 javascript "\(appleScriptEscaped(script))"
        end tell
        """

        var errorInfo: NSDictionary?
        var scriptResult: NSAppleEventDescriptor?
        runOnMainThread {
            scriptResult = NSAppleScript(source: scriptSource)?.executeAndReturnError(&errorInfo)
        }

        guard let result = scriptResult else {
            let message = (errorInfo?[NSAppleScript.errorMessage] as? String) ?? "unknown"
            let errorNumber = errorInfo?[NSAppleScript.errorNumber] as? Int
            lastChromeJavaScriptFailedForPermission = errorNumber == 12 || errorNumber == -1743 || errorNumber == -1744
            logger.info("Chrome JavaScript failed app=\(context.appName, privacy: .public) error=\(message, privacy: .public)")
            return nil
        }

        return result.stringValue
    }

    private static func requestAutomationPermissionIfNeeded(for bundleIdentifier: String, appName: String) -> Bool {
        if let retryAfter = automationPermissionRetryAfterByBundleIdentifier[bundleIdentifier],
           retryAfter > Date() {
            return false
        }

        let descriptor = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier)
        guard var target = descriptor.aeDesc?.pointee else {
            logger.info("Chrome Automation permission check failed because target descriptor was unavailable app=\(appName, privacy: .public)")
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
            logger.info("Chrome Automation permission denied app=\(appName, privacy: .public) status=\(status)")
            return false
        }

        automationPermissionRetryAfterByBundleIdentifier.removeValue(forKey: bundleIdentifier)
        return true
    }

    private static func chromeReplacementJavaScript(original: String, replacement: String) -> String {
        """
        (() => {
          const original = \(javaScriptStringLiteral(original));
          const replacement = \(javaScriptStringLiteral(replacement));
          const normalize = (value) => String(value || "").replace(/\\s+/g, " ").trim();
          const originalNormalized = normalize(original);

          const findNormalizedRange = (value, needleNormalized) => {
            const source = String(value || "");
            if (!needleNormalized) return null;
            if (source.includes(original)) {
              const index = source.indexOf(original);
              return { start: index, end: index + original.length };
            }
            const collapsed = source.replace(/\\s+/g, " ");
            const needle = needleNormalized;
            const collapsedIndex = collapsed.indexOf(needle);
            if (collapsedIndex < 0) return null;

            // Map collapsed index back onto the original string.
            let collapsedPos = 0;
            let start = -1;
            let end = -1;
            for (let i = 0; i < source.length; i += 1) {
              const ch = source[i];
              if (/\\s/.test(ch)) {
                if (collapsedPos < collapsed.length && collapsed[collapsedPos] === " ") {
                  if (collapsedPos === collapsedIndex && start < 0) start = i;
                  collapsedPos += 1;
                  if (start >= 0 && collapsedPos === collapsedIndex + needle.length) {
                    end = i + 1;
                    break;
                  }
                }
                while (i + 1 < source.length && /\\s/.test(source[i + 1])) i += 1;
                continue;
              }
              if (collapsedPos === collapsedIndex && start < 0) start = i;
              collapsedPos += 1;
              if (start >= 0 && collapsedPos === collapsedIndex + needle.length) {
                end = i + 1;
                break;
              }
            }
            if (start >= 0 && end > start) return { start, end };
            return null;
          };

          let target = "";
          const describe = (element) => {
            const id = element.id ? "#" + element.id : "";
            const cls = typeof element.className === "string" && element.className
              ? "." + element.className.trim().split(/\\s+/).slice(0, 2).join(".") : "";
            return element.tagName.toLowerCase() + id + cls;
          };

          const dispatchInput = (element, win) => {
            try {
              element.dispatchEvent(new win.InputEvent("input", {
                bubbles: true,
                inputType: "insertText",
                data: replacement
              }));
            } catch (_) {
              element.dispatchEvent(new win.Event("input", { bubbles: true }));
            }
            element.dispatchEvent(new win.Event("change", { bubbles: true }));
          };

          const replaceTextControl = (element, win) => {
            if (!element || element.type === "password") return false;
            const start = element.selectionStart;
            const end = element.selectionEnd;
            if (typeof start === "number" && typeof end === "number" && end > start) {
              const selected = element.value.substring(start, end);
              if (normalize(selected) === originalNormalized) {
                element.focus();
                element.setRangeText(replacement, start, end, "end");
                dispatchInput(element, win);
                return true;
              }
            }

            const range = findNormalizedRange(element.value, originalNormalized);
            if (range) {
              element.focus();
              element.setRangeText(replacement, range.start, range.end, "end");
              dispatchInput(element, win);
              return true;
            }

            return false;
          };


          const escapeRegExp = (value) => value.replace(/[.*+?^${}()|[\\]\\\\]/g, "\\\\$&");

          // Locates the original text across element boundaries (bold/links/paragraph breaks)
          // and returns a DOM Range covering exactly that text.
          const buildRangeIn = (doc, root) => {
            const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT);
            const segments = [];
            let full = "";
            let textNode = walker.nextNode();
            while (textNode) {
              segments.push({ node: textNode, start: full.length, length: textNode.nodeValue.length });
              full += textNode.nodeValue;
              textNode = walker.nextNode();
            }
            if (!segments.length) return null;

            let start = full.indexOf(original);
            let end = start >= 0 ? start + original.length : -1;
            if (start < 0) {
              const tokens = original.trim().split(/\\s+/).filter(Boolean).map(escapeRegExp);
              if (!tokens.length) return null;
              const match = new RegExp(tokens.join("\\s*")).exec(full);
              if (!match) return null;
              start = match.index;
              end = start + match[0].length;
            }

            const locate = (offset, isEnd) => segments.find((segment) =>
              isEnd
                ? offset > segment.start && offset <= segment.start + segment.length
                : offset >= segment.start && offset < segment.start + segment.length
            );
            const first = locate(start, false);
            const last = locate(end, true);
            if (!first || !last) return null;

            const range = doc.createRange();
            range.setStart(first.node, start - first.start);
            range.setEnd(last.node, end - last.start);
            return range;
          };

          const replaceContentEditable = (root, win) => {
            if (!root) return false;
            const doc = win.document;
            const selection = win.getSelection ? win.getSelection() : null;
            const selectionInsideRoot = !!(selection && selection.rangeCount > 0
              && root.contains(selection.getRangeAt(0).commonAncestorContainer));
            if (selectionInsideRoot && normalize(selection.toString()) === originalNormalized) {
              root.focus();
              if (doc.execCommand && doc.execCommand("insertText", false, replacement)) {
                return true;
              }
              const range = selection.getRangeAt(0);
              range.deleteContents();
              const textNode = doc.createTextNode(replacement);
              range.insertNode(textNode);
              range.setStartAfter(textNode);
              range.setEndAfter(textNode);
              selection.removeAllRanges();
              selection.addRange(range);
              dispatchInput(root, win);
              return true;
            }

            // Prefer whole-root text replace when the editable contains the original once.
            const rootText = root.innerText || root.textContent || "";
            if (normalize(rootText) === originalNormalized) {
              root.focus();
              if (doc.execCommand && selection) {
                const range = doc.createRange();
                range.selectNodeContents(root);
                selection.removeAllRanges();
                selection.addRange(range);
                if (doc.execCommand("insertText", false, replacement)) {
                  return true;
                }
              }
              root.textContent = replacement;
              dispatchInput(root, win);
              return true;
            }

            const matchedRange = buildRangeIn(doc, root);
            if (matchedRange && selection) {
              root.focus();
              selection.removeAllRanges();
              selection.addRange(matchedRange);
              if (doc.execCommand && doc.execCommand("insertText", false, replacement)) {
                return true;
              }
              matchedRange.deleteContents();
              matchedRange.insertNode(doc.createTextNode(replacement));
              dispatchInput(root, win);
              return true;
            }

            return false;
          };

          const replaceInWindow = (win) => {
            try {
              const doc = win.document;
              const active = doc.activeElement;
              if (active) {
                if (active.tagName === "TEXTAREA" || active.tagName === "INPUT") {
                  if (replaceTextControl(active, win)) { target = describe(active); return true; }
                }
                if (active.isContentEditable || active.getAttribute?.("contenteditable") === "true" || active.classList?.contains("ql-editor")) {
                  if (replaceContentEditable(active, win)) { target = describe(active); return true; }
                }
                if (active.tagName === "IFRAME" && active.contentWindow) {
                  if (replaceInWindow(active.contentWindow)) return true;
                }
              }

              const candidates = Array.from(doc.querySelectorAll("textarea,input:not([type=password]),[contenteditable=true],[contenteditable=''],.ql-editor,[role=textbox]"))
                .filter((element) => !element.classList?.contains("read-mode"));
              for (const candidate of candidates) {
                if (candidate.tagName === "TEXTAREA" || candidate.tagName === "INPUT") {
                  if (replaceTextControl(candidate, win)) { target = describe(candidate); return true; }
                } else if (replaceContentEditable(candidate, win)) {
                  target = describe(candidate);
                  return true;
                }
              }

              for (let index = 0; index < win.frames.length; index += 1) {
                if (replaceInWindow(win.frames[index])) return true;
              }
            } catch (_) {}
            return false;
          };

          return replaceInWindow(window) ? "OK " + target : "NO_MATCH";
        })();
        """
    }

    private static func chromeReselectJavaScript(original: String) -> String {
        """
        (() => {
          const original = \(javaScriptStringLiteral(original));
          const normalize = (value) => String(value || "").replace(/\\s+/g, " ").trim();
          const originalNormalized = normalize(original);

          const escapeRegExp = (value) => value.replace(/[.*+?^${}()|[\\]\\\\]/g, "\\\\$&");

          // Locates the original text across element boundaries (bold/links/paragraph breaks)
          // and returns a DOM Range covering exactly that text.
          const buildRangeIn = (doc, root) => {
            const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT);
            const segments = [];
            let full = "";
            let textNode = walker.nextNode();
            while (textNode) {
              segments.push({ node: textNode, start: full.length, length: textNode.nodeValue.length });
              full += textNode.nodeValue;
              textNode = walker.nextNode();
            }
            if (!segments.length) return null;

            let start = full.indexOf(original);
            let end = start >= 0 ? start + original.length : -1;
            if (start < 0) {
              const tokens = original.trim().split(/\\s+/).filter(Boolean).map(escapeRegExp);
              if (!tokens.length) return null;
              const match = new RegExp(tokens.join("\\s*")).exec(full);
              if (!match) return null;
              start = match.index;
              end = start + match[0].length;
            }

            const locate = (offset, isEnd) => segments.find((segment) =>
              isEnd
                ? offset > segment.start && offset <= segment.start + segment.length
                : offset >= segment.start && offset < segment.start + segment.length
            );
            const first = locate(start, false);
            const last = locate(end, true);
            if (!first || !last) return null;

            const range = doc.createRange();
            range.setStart(first.node, start - first.start);
            range.setEnd(last.node, end - last.start);
            return range;
          };

          const selectInWindow = (win) => {
            try {
              const doc = win.document;
              const active = doc.activeElement;
              if (active && (active.tagName === "TEXTAREA" || active.tagName === "INPUT")) {
                const value = active.value || "";
                let start = value.indexOf(original);
                let end = start >= 0 ? start + original.length : -1;
                if (start < 0) {
                  // normalized search
                  const collapsed = value.replace(/\\s+/g, " ");
                  const idx = collapsed.indexOf(originalNormalized);
                  if (idx >= 0) {
                    start = 0; end = value.length;
                  }
                }
                if (start >= 0 && end > start) {
                  active.focus();
                  active.setSelectionRange(start, end);
                  return true;
                }
              }

              const candidates = Array.from(doc.querySelectorAll("[contenteditable=true],[contenteditable=''],.ql-editor,[role=textbox],textarea,input:not([type=password])"));
              for (const candidate of candidates) {
                if (candidate.tagName === "TEXTAREA" || candidate.tagName === "INPUT") {
                  const value = candidate.value || "";
                  const start = value.indexOf(original);
                  if (start >= 0) {
                    candidate.focus();
                    candidate.setSelectionRange(start, start + original.length);
                    return true;
                  }
                } else {
                  const range = buildRangeIn(doc, candidate);
                  if (range) {
                    candidate.focus();
                    const selection = win.getSelection();
                    selection.removeAllRanges();
                    selection.addRange(range);
                    return true;
                  }
                }
              }

              for (let index = 0; index < win.frames.length; index += 1) {
                if (selectInWindow(win.frames[index])) return true;
              }
            } catch (_) {}
            return false;
          };

          return selectInWindow(window) ? "OK" : "NO_MATCH";
        })();
        """
    }

    private static func chromeContainsJavaScript(text: String) -> String {
        """
        (() => {
          const needle = \(javaScriptStringLiteral(text));
          const normalize = (value) => String(value || "").replace(/\\s+/g, " ").trim();
          const needleNormalized = normalize(needle);
          const search = (win) => {
            try {
              const doc = win.document;
              const bodyText = doc.body ? (doc.body.innerText || doc.body.textContent || "") : "";
              if (normalize(bodyText).includes(needleNormalized)) return true;
              const controls = doc.querySelectorAll("textarea,input:not([type=password])");
              for (const control of controls) {
                if (normalize(control.value).includes(needleNormalized)) return true;
              }
              for (let index = 0; index < win.frames.length; index += 1) {
                if (search(win.frames[index])) return true;
              }
            } catch (_) {}
            return false;
          };
          return search(window) ? "YES" : "NO";
        })();
        """
    }

    private static func javaScriptStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let arrayLiteral = String(data: data, encoding: .utf8),
              arrayLiteral.count >= 2 else {
            return "\"\""
        }

        return String(arrayLiteral.dropFirst().dropLast())
    }

    private static func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    private static func activateOriginalApp(_ context: SelectionContext) {
        // Always activate by PID so we bring the existing window to front.
        // NSWorkspace.openApplication(at:) can launch a second instance (bad for Outlook).
        let activated = NSRunningApplication(processIdentifier: context.appProcessIdentifier)?
            .activate(options: [.activateIgnoringOtherApps]) ?? false
        logger.info("App activation by PID result=\(activated) app=\(context.appName, privacy: .public)")
    }

    private static func sendPasteKeystroke(to processIdentifier: pid_t? = nil) {
        postKeyboardEvents(to: processIdentifier) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            keyDown?.flags = .maskCommand
            keyUp?.flags = .maskCommand
            return [keyDown, keyUp]
        }
    }

    private static func sendUnicodeText(_ text: String, to processIdentifier: pid_t) {
        let utf16 = Array(text.utf16)
        guard !utf16.isEmpty else { return }

        postKeyboardEvents(to: processIdentifier) {
            let source = CGEventSource(stateID: .combinedSessionState)
            guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                return []
            }
            utf16.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                keyDown.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
                keyUp.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
            }
            return [keyDown, keyUp]
        }
    }

    private static func clickAtScreenPoint(_ point: CGPoint, processIdentifier: pid_t) {
        postKeyboardEvents(to: processIdentifier) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(
                mouseEventSource: source,
                mouseType: .leftMouseDown,
                mouseCursorPosition: point,
                mouseButton: .left
            )
            let up = CGEvent(
                mouseEventSource: source,
                mouseType: .leftMouseUp,
                mouseCursorPosition: point,
                mouseButton: .left
            )
            return [down, up]
        }
    }

    private static func postKeyboardEvents(
        to processIdentifier: pid_t?,
        makeEvents: () -> [CGEvent?]
    ) {
        runOnMainThread {
            let events = makeEvents().compactMap { $0 }
            for event in events {
                if let processIdentifier {
                    event.postToPid(processIdentifier)
                } else {
                    event.post(tap: .cghidEventTap)
                }
            }
        }
    }

    private static func restoreFocusAndSelection(_ context: SelectionContext) {
        let appElement = AXUIElementCreateApplication(context.appProcessIdentifier)

        // Focus the element first
        _ = AXUIElementSetAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            context.focusedElement
        )
        _ = AXUIElementPerformAction(context.focusedElement, kAXRaiseAction as CFString)

        // Re-select the original text so the paste replaces it rather than inserting
        if let range = context.selectedTextRange {
            var mutableRange = range
            if let rangeValue = AXValueCreate(.cfRange, &mutableRange) {
                let rangeResult = AXUIElementSetAttributeValue(
                    context.focusedElement,
                    kAXSelectedTextRangeAttribute as CFString,
                    rangeValue
                )
                logger.info("Restore selection range result=\(rangeResult.rawValue)")
            }
        } else {
            // No stored range — try selecting the original text by value so paste replaces it
            _ = AXUIElementSetAttributeValue(
                context.focusedElement,
                kAXSelectedTextAttribute as CFString,
                context.text as CFTypeRef
            )
            logger.info("Restore selection fallback: wrote original text as selected text")
        }
    }

    private static func valueReflectsReplacement(_ context: SelectionContext, replacement: String) -> Bool {
        guard let value = copyAttribute(kAXValueAttribute as CFString, from: context.focusedElement) as? String else {
            return false
        }

        if let range = context.selectedTextRange,
           range.location >= 0,
           range.length >= 0,
           range.location <= value.utf16.count,
           range.location + replacement.utf16.count <= value.utf16.count {
            let nsValue = value as NSString
            let replacementRange = NSRange(location: range.location, length: replacement.utf16.count)
            return nsValue.substring(with: replacementRange) == replacement
        }

        return value.contains(replacement) && !value.contains(context.text)
    }

    private static func copyAttribute(_ attribute: CFString, from element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard result == .success else {
            return nil
        }
        return value
    }
}

private extension String {
    func appendToFile(_ path: String) throws {
        let data = Data((self).utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            try data.write(to: URL(fileURLWithPath: path))
        }
    }
}

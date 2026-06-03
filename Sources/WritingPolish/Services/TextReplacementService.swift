import AppKit
import ApplicationServices
import Carbon
import OSLog

enum TextReplacementService {
    private static let logger = Logger(subsystem: "com.hitch.WritingPolish", category: "replacement")
    private static var automationPermissionRetryAfterByBundleIdentifier: [String: Date] = [:]

    static func replaceSelection(in context: SelectionContext, with replacement: String) -> Bool {
        if setSelectedTextDirectly(in: context, replacement: replacement) {
            return true
        }

        if isChromiumBrowser(context) {
            return replaceChromeSelectionViaJavaScript(in: context, replacement: replacement)
        }

        return pasteReplacement(into: context, replacement: replacement)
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
        let previousItems = pasteboard.pasteboardItems ?? []

        pasteboard.clearContents()
        pasteboard.setString(replacement, forType: .string)
        logger.info("Paste fallback prepared app=\(context.appName, privacy: .public) has_range=\(context.selectedTextRange != nil) replacement_len=\(replacement.count)")

        activateOriginalApp(context)

        let firstPasteDelay = isBrowser(context) ? 0.95 : 0.65
        DispatchQueue.main.asyncAfter(deadline: .now() + firstPasteDelay) {
            restoreFocusAndSelection(context)
            logger.info("Paste fallback sending cmd-v")
            sendPasteKeystroke()
        }

        if isBrowser(context) {
            DispatchQueue.main.asyncAfter(deadline: .now() + firstPasteDelay + 0.55) {
                logger.info("Browser paste fallback sending second cmd-v")
                sendPasteKeystroke()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            pasteboard.clearContents()
            if !previousItems.isEmpty {
                pasteboard.writeObjects(previousItems)
            }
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
        guard let bundleIdentifier = NSRunningApplication(processIdentifier: context.appProcessIdentifier)?
            .bundleIdentifier else {
            logger.info("Chrome JavaScript replace failed because bundle identifier was unavailable")
            return false
        }

        guard requestAutomationPermissionIfNeeded(
            for: bundleIdentifier,
            appName: context.appName
        ) else {
            return false
        }

        let script = chromeReplacementJavaScript(
            original: context.text,
            replacement: replacement
        )
        let scriptSource = """
        tell application id "\(appleScriptEscaped(bundleIdentifier))"
            if not (exists window 1) then return "NO_WINDOW"
            return execute active tab of window 1 javascript "\(appleScriptEscaped(script))"
        end tell
        """

        var errorInfo: NSDictionary?
        guard let result = NSAppleScript(source: scriptSource)?.executeAndReturnError(&errorInfo) else {
            let message = (errorInfo?[NSAppleScript.errorMessage] as? String) ?? "unknown"
            logger.info("Chrome JavaScript replace failed app=\(context.appName, privacy: .public) error=\(message, privacy: .public)")
            return false
        }

        let status = result.stringValue ?? "NO_RESULT"
        logger.info("Chrome JavaScript replace status=\(status, privacy: .public)")
        return status == "OK"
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

            const exactIndex = element.value.indexOf(original);
            if (exactIndex >= 0) {
              element.focus();
              element.setRangeText(replacement, exactIndex, exactIndex + original.length, "end");
              dispatchInput(element, win);
              return true;
            }

            return false;
          };

          const replaceContentEditable = (root, win) => {
            if (!root) return false;
            const doc = win.document;
            const selection = win.getSelection ? win.getSelection() : null;
            if (selection && selection.rangeCount > 0 && normalize(selection.toString()) === originalNormalized) {
              root.focus();
              if (doc.execCommand && doc.execCommand("insertText", false, replacement)) {
                dispatchInput(root, win);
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

            const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT);
            let node = walker.nextNode();
            while (node) {
              const index = node.nodeValue.indexOf(original);
              if (index >= 0) {
                const range = doc.createRange();
                range.setStart(node, index);
                range.setEnd(node, index + original.length);
                root.focus();
                selection.removeAllRanges();
                selection.addRange(range);
                if (doc.execCommand && doc.execCommand("insertText", false, replacement)) {
                  dispatchInput(root, win);
                  return true;
                }
                node.nodeValue = node.nodeValue.slice(0, index) + replacement + node.nodeValue.slice(index + original.length);
                dispatchInput(root, win);
                return true;
              }
              node = walker.nextNode();
            }

            return false;
          };

          const replaceInWindow = (win) => {
            try {
              const doc = win.document;
              const active = doc.activeElement;
              if (active) {
                if (active.tagName === "TEXTAREA" || active.tagName === "INPUT") {
                  if (replaceTextControl(active, win)) return true;
                }
                if (active.isContentEditable || active.classList?.contains("ql-editor")) {
                  if (replaceContentEditable(active, win)) return true;
                }
                if (active.tagName === "IFRAME" && active.contentWindow) {
                  if (replaceInWindow(active.contentWindow)) return true;
                }
              }

              const candidates = Array.from(doc.querySelectorAll("textarea,input:not([type=password]),[contenteditable=true],.ql-editor"))
                .filter((element) => !element.classList?.contains("read-mode"));
              for (const candidate of candidates) {
                if (candidate.tagName === "TEXTAREA" || candidate.tagName === "INPUT") {
                  if (replaceTextControl(candidate, win)) return true;
                } else if (replaceContentEditable(candidate, win)) {
                  return true;
                }
              }

              for (let index = 0; index < win.frames.length; index += 1) {
                if (replaceInWindow(win.frames[index])) return true;
              }
            } catch (_) {}
            return false;
          };

          return replaceInWindow(window) ? "OK" : "NO_MATCH";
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
        if let appBundleURL = context.appBundleURL {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(
                at: appBundleURL,
                configuration: configuration
            ) { app, error in
                if let error {
                    logger.info("LaunchServices activation failed error=\(error.localizedDescription, privacy: .public)")
                } else {
                    logger.info("LaunchServices activation requested app=\(app?.localizedName ?? context.appName, privacy: .public)")
                }
            }
        } else {
            let activated = NSRunningApplication(processIdentifier: context.appProcessIdentifier)?
                .activate(options: []) ?? false
            logger.info("Fallback process activation result=\(activated)")
        }
    }

    private static func sendPasteKeystroke() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private static func restoreFocusAndSelection(_ context: SelectionContext) {
        let appElement = AXUIElementCreateApplication(context.appProcessIdentifier)
        _ = AXUIElementSetAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            context.focusedElement
        )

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
        }

        let raiseResult = AXUIElementPerformAction(context.focusedElement, kAXRaiseAction as CFString)
        logger.info("Restore focus raise result=\(raiseResult.rawValue)")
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

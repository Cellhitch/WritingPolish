import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings()
    private let permissionController = AccessibilityPermissionController()
    private let inputMonitoringController = InputMonitoringPermissionController()
    private lazy var selectionMonitor = SelectionMonitor(
        settings: settings,
        permissionController: permissionController
    )

    private var statusItem: NSStatusItem?
    private var readinessMenuItem: NSMenuItem?
    private var helperMenuItem: NSMenuItem?
    private var permissionMenuItem: NSMenuItem?
    private var inputMonitoringMenuItem: NSMenuItem?
    private var quickActionMenuItem: NSMenuItem?
    private var settingsWindowController: SettingsWindowController?
    private let floatingButtonController = FloatingButtonController()
    private let suggestionsPanelController = SuggestionsPanelController()
    private let replacementQueue = DispatchQueue(
        label: "com.hitch.WritingPolish.replacement",
        qos: .userInitiated
    )
    private var currentTask: Task<Void, Never>?
    private var lastPanelActionIsQuickAction = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        floatingButtonController.setQuickActionTitle(settings.resolvedQuickActionName)
        setupStatusItem()
        setupSelectionHandling()

        permissionController.refresh()
        inputMonitoringController.refresh()
        selectionMonitor.start()

        if !settings.hasAPIKey {
            openSettingsWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        currentTask?.cancel()
        selectionMonitor.stop()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(
            systemSymbolName: "text.badge.checkmark",
            accessibilityDescription: "WritingPolish"
        )
        item.button?.imagePosition = .imageOnly

        let menu = NSMenu()
        menu.delegate = self

        let titleItem = NSMenuItem(title: "WritingPolish", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        let readinessItem = NSMenuItem(title: "Status: Starting...", action: nil, keyEquivalent: "")
        readinessItem.isEnabled = false
        readinessMenuItem = readinessItem
        menu.addItem(readinessItem)

        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(
            title: "Settings...",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let helperItem = NSMenuItem(
            title: "Selection Helper",
            action: #selector(toggleSelectionHelper),
            keyEquivalent: ""
        )
        helperItem.target = self
        helperMenuItem = helperItem
        menu.addItem(helperItem)

        let permissionItem = NSMenuItem(
            title: "Accessibility Permission",
            action: #selector(requestAccessibilityPermission),
            keyEquivalent: ""
        )
        permissionItem.target = self
        permissionMenuItem = permissionItem
        menu.addItem(permissionItem)

        let inputItem = NSMenuItem(
            title: "Input Monitoring Permission",
            action: #selector(requestInputMonitoringPermission),
            keyEquivalent: ""
        )
        inputItem.target = self
        inputMonitoringMenuItem = inputItem
        menu.addItem(inputItem)

        menu.addItem(NSMenuItem.separator())

        let improveItem = NSMenuItem(
            title: "Improve Current Selection",
            action: #selector(improveFromMenu),
            keyEquivalent: "i"
        )
        improveItem.keyEquivalentModifierMask = [.command, .shift]
        improveItem.target = self
        menu.addItem(improveItem)

        let customItem = NSMenuItem(title: "Custom Instruction...", action: #selector(customFromMenu), keyEquivalent: "")
        customItem.target = self
        menu.addItem(customItem)

        let quickActionItem = NSMenuItem(
            title: settings.resolvedQuickActionName,
            action: #selector(quickActionFromMenu),
            keyEquivalent: ""
        )
        quickActionItem.target = self
        quickActionMenuItem = quickActionItem
        menu.addItem(quickActionItem)

        let quickReplaceItem = NSMenuItem(
            title: "Quick Replace (Option 2)",
            action: #selector(quickReplaceFromMenu),
            keyEquivalent: "r"
        )
        quickReplaceItem.keyEquivalentModifierMask = [.command, .shift]
        quickReplaceItem.target = self
        menu.addItem(quickReplaceItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: "Quit WritingPolish",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    private func setupSelectionHandling() {
        selectionMonitor.onSelection = { [weak self] context in
            self?.floatingButtonController.show(for: context)
        }

        selectionMonitor.onClear = { [weak self] in
            self?.floatingButtonController.hide()
        }

        floatingButtonController.onImproveClick = { [weak self] context in
            self?.improve(context)
        }

        floatingButtonController.onQuickReplaceClick = { [weak self] context in
            self?.quickReplace(context)
        }

        floatingButtonController.onCustomClick = { [weak self] context in
            guard let self else { return }
            self.lastPanelActionIsQuickAction = false
            self.floatingButtonController.hide()
            self.currentTask?.cancel()
            self.suggestionsPanelController.setAPIName(self.settings.activeProfileName)
            self.suggestionsPanelController.showCustomEntry(for: context)
        }

        floatingButtonController.onQuickActionClick = { [weak self] context in
            self?.runQuickAction(context)
        }

        suggestionsPanelController.onUse = { [weak self] suggestion in
            self?.replaceSelection(with: suggestion)
        }

        suggestionsPanelController.onCopy = { suggestion in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(suggestion, forType: .string)
        }

        suggestionsPanelController.onRetry = { [weak self] context in
            guard let self else { return }
            if self.lastPanelActionIsQuickAction {
                self.runQuickAction(context)
            } else {
                self.improve(context)
            }
        }

        suggestionsPanelController.onCustom = { [weak self] context, input, prompt in
            guard let self else { return }
            do { try self.settings.validate() } catch {
                self.suggestionsPanelController.showCustomError(error.localizedDescription, for: context)
                return
            }
            self.currentTask?.cancel()
            let client = LLMClient(settings: self.settings)
            self.currentTask = Task {
                do {
                    let results = try await self.withTimeout(seconds: 35) {
                        try await client.improve(text: input, customPrompt: prompt)
                    }
                    guard !Task.isCancelled else { return }
                    await MainActor.run { self.suggestionsPanelController.showCustomResults(results, for: context) }
                } catch {
                    if self.isCancellation(error) { return }
                    await MainActor.run { self.suggestionsPanelController.showCustomError(error.localizedDescription, for: context) }
                }
            }
        }

        suggestionsPanelController.onSwitchAPI = { [weak self] context in
            guard let self else { return }
            self.settings.switchToNextProfile()
            if self.lastPanelActionIsQuickAction {
                self.runQuickAction(context)
            } else {
                self.improve(context)
            }
        }
        suggestionsPanelController.onOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        permissionController.refresh()
        inputMonitoringController.refresh()
        readinessMenuItem?.title = readinessTitle()
        helperMenuItem?.state = settings.isSelectionHelperEnabled ? .on : .off
        quickActionMenuItem?.title = settings.resolvedQuickActionName
        permissionMenuItem?.state = permissionController.isTrusted ? .on : .off
        permissionMenuItem?.title = permissionController.isTrusted
            ? "Accessibility Permission Granted"
            : "Request Accessibility Permission"

        inputMonitoringMenuItem?.state = inputMonitoringController.isTrusted ? .on : .off
        inputMonitoringMenuItem?.title = inputMonitoringController.isTrusted
            ? "Input Monitoring Granted"
            : "Request Input Monitoring"
    }

    private func improve(_ context: SelectionContext) {
        lastPanelActionIsQuickAction = false
        floatingButtonController.hide()
        suggestionsPanelController.setAPIName(settings.activeProfileName)
        suggestionsPanelController.showLoading(for: context)

        do {
            try settings.validate()
        } catch {
            suggestionsPanelController.showError(error.localizedDescription)
            openSettingsWindow()
            return
        }

        currentTask?.cancel()
        let client = LLMClient(settings: settings)
        currentTask = Task {
            do {
                let suggestions = try await withTimeout(seconds: 35) {
                    try await client.improve(
                        text: context.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                await MainActor.run {
                    suggestionsPanelController.showSuggestions(suggestions)
                }
            } catch {
                if isCancellation(error) {
                    return
                }
                await MainActor.run {
                    suggestionsPanelController.showError(error.localizedDescription)
                }
            }
        }
    }

    private func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return true
        }
        return false
    }

    private func withTimeout<T>(
        seconds: Double,
        operation: @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw TimeoutError()
            }

            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }

    private struct TimeoutError: LocalizedError {
        var errorDescription: String? {
            "Timed out waiting for the LLM response. Check your endpoint/model and network, then try again."
        }
    }

    private func quickReplace(_ context: SelectionContext) {
        floatingButtonController.hide()

        do {
            try settings.validate()
        } catch {
            showQuickReplaceError(error.localizedDescription)
            openSettingsWindow()
            return
        }

        currentTask?.cancel()
        let client = LLMClient(settings: settings)
        currentTask = Task {
            do {
                let suggestions = try await withTimeout(seconds: 35) {
                    try await client.improve(
                        text: context.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                guard !Task.isCancelled else {
                    return
                }

                await MainActor.run { [weak self] in
                    self?.performReplace(context: context, with: suggestions[1])
                }
            } catch {
                if isCancellation(error) {
                    return
                }
                await MainActor.run { [weak self] in
                    self?.showQuickReplaceError(error.localizedDescription)
                }
            }
        }
    }

    private func showQuickReplaceError(_ message: String, suggestion: String? = nil) {
        let alert = NSAlert()
        alert.messageText = "WritingPolish"
        alert.informativeText = message
        alert.alertStyle = .warning
        if suggestion != nil { alert.addButton(withTitle: "Copy Suggestion") }
        alert.addButton(withTitle: "Close")
        if alert.runModal() == .alertFirstButtonReturn, let suggestion {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(suggestion, forType: .string)
        }
    }

    private func replaceSelection(with suggestion: String) {
        guard let context = suggestionsPanelController.context else {
            NSLog("WritingPolish: GUARD FAILED: context is nil")
            return
        }

        suggestionsPanelController.close()
        performReplace(context: context, with: suggestion)
    }

    private func performReplace(context: SelectionContext, with suggestion: String) {
        NSLog("WritingPolish: performReplace called with suggestion len %d", suggestion.count)

        let appName = context.appName.lowercased()
        let bundleIdentifier = context.appBundleURL?.deletingPathExtension().lastPathComponent.lowercased() ?? ""
        let isOutlook = appName.contains("outlook")
        let isChromium = appName.contains("chrome")
            || appName.contains("chromium")
            || appName.contains("edge")
            || appName.contains("brave")
            || bundleIdentifier.contains("chrome")
            || bundleIdentifier.contains("chromium")
            || bundleIdentifier.contains("edge")
            || bundleIdentifier.contains("brave")

        if isOutlook || isChromium {
            NSRunningApplication(processIdentifier: context.appProcessIdentifier)?
                .activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
        }

        // Suppress clipboard-based selection detection while paste is in flight
        // so the polling Cmd+C doesn't overwrite the replacement on the clipboard.
        selectionMonitor.isPasteInProgress = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            self?.selectionMonitor.isPasteInProgress = false
        }

        // Services / quick-replace often lose the live selection during the LLM wait.
        // Give Chrome a bit longer to become frontmost before JS replace.
        let hasRange = (context.selectedTextRange?.length ?? 0) > 0
        let replaceDelay: TimeInterval
        if isOutlook {
            replaceDelay = 0.40
        } else if isChromium {
            replaceDelay = hasRange ? 0.25 : 0.55
        } else {
            replaceDelay = 0
        }
        replacementQueue.asyncAfter(deadline: .now() + replaceDelay) { [weak self] in
            let replaced = TextReplacementService.replaceSelection(
                in: context,
                with: suggestion
            )

            DispatchQueue.main.async {
                guard let self else { return }
                if !replaced {
                    self.selectionMonitor.isPasteInProgress = false
                    var message = "Could not confirm replacement in \(context.appName). Check the original text before trying again."
                    if let hint = TextReplacementService.lastFailureHint {
                        message += "\n\n" + hint
                    }
                    self.showQuickReplaceError(message, suggestion: suggestion)
                }
            }
        }
    }

    private func readinessTitle() -> String {
        if !permissionController.isTrusted {
            return "Status: Needs Accessibility Permission"
        }

        if !inputMonitoringController.isTrusted {
            return "Status: Needs Input Monitoring"
        }

        if !settings.isSelectionHelperEnabled {
            return "Status: Selection Helper Paused"
        }

        do {
            try settings.validate()
        } catch SettingsValidationError.missingAPIKey {
            return "Status: Add API Key"
        } catch SettingsValidationError.missingEndpoint {
            return "Status: Add API Endpoint"
        } catch SettingsValidationError.invalidEndpoint {
            return "Status: Fix API Endpoint"
        } catch SettingsValidationError.missingModel {
            return "Status: Add Model"
        } catch {
            return "Status: Check Settings"
        }

        return "Status: Ready"
    }

    @objc private func improveFromMenu() {
        triggerFromManualEntry(mode: .improve)
    }

    @objc private func customFromMenu() {
        lastPanelActionIsQuickAction = false
        floatingButtonController.hide()
        selectionMonitor.captureCurrentSelection { [weak self] captured in
            guard let self, let context = captured ?? self.makeFallbackContext(text: "") else { return }
            self.currentTask?.cancel()
            self.suggestionsPanelController.setAPIName(self.settings.activeProfileName)
            self.suggestionsPanelController.showCustomEntry(for: context)
        }
    }

    @objc private func quickActionFromMenu() {
        triggerFromManualEntry(mode: .quickAction)
    }

    @objc private func quickReplaceFromMenu() {
        triggerFromManualEntry(mode: .quickReplace)
    }

    private func runQuickAction(_ context: SelectionContext) {
        lastPanelActionIsQuickAction = true
        floatingButtonController.hide()
        let title = settings.resolvedQuickActionName
        let prompt = settings.resolvedQuickActionPrompt
        suggestionsPanelController.setAPIName(settings.activeProfileName)
        suggestionsPanelController.showQuickActionLoading(title: title, for: context)

        do {
            try settings.validate()
        } catch {
            suggestionsPanelController.showError(error.localizedDescription)
            openSettingsWindow()
            return
        }

        currentTask?.cancel()
        let client = LLMClient(settings: settings)
        currentTask = Task {
            do {
                let result = try await withTimeout(seconds: 35) {
                    try await client.runPrompt(
                        text: context.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        prompt: prompt
                    )
                }
                guard !Task.isCancelled else {
                    return
                }
                await MainActor.run {
                    suggestionsPanelController.showQuickActionResult(result, title: title)
                }
            } catch {
                if isCancellation(error) {
                    return
                }
                await MainActor.run {
                    suggestionsPanelController.showError(error.localizedDescription)
                }
            }
        }
    }

    /// Right-click Services: Improve Selection
    @objc func improveSelectionService(
        _ pboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, mode: .improve, error: error)
    }

    /// Right-click Services: Quick Replace (Option 2)
    @objc func quickReplaceSelectionService(
        _ pboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, mode: .quickReplace, error: error)
    }

    private enum ManualEntryMode {
        case improve
        case quickReplace
        case quickAction
    }

    private func handleService(
        pboard: NSPasteboard,
        mode: ManualEntryMode,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let serviceText = Self.readServiceText(from: pboard)
        // Remember the app that owned the selection before Services activated us.
        let sourceApp = selectionMonitor.lastKnownFrontApp
            ?? NSWorkspace.shared.frontmostApplication.flatMap { app in
                app.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : app
            }

        // Prefer the text macOS already put on the Services pasteboard.
        // AX capture often fails here because WritingPolish becomes frontmost.
        if let serviceText,
           serviceText.count >= 2,
           serviceText.count <= 4_000,
           let context = makeFallbackContext(text: serviceText, preferredApp: sourceApp) {
            switch mode {
            case .improve:
                improve(context)
            case .quickReplace:
                quickReplace(context)
            case .quickAction:
                runQuickAction(context)
            }
            return
        }

        triggerFromManualEntry(mode: mode, preferredText: serviceText, preferredApp: sourceApp) { message in
            error.pointee = message as NSString
        }
    }

    private static func readServiceText(from pboard: NSPasteboard) -> String? {
        let types: [NSPasteboard.PasteboardType] = [
            .string,
            NSPasteboard.PasteboardType("public.utf8-plain-text"),
            NSPasteboard.PasteboardType("public.plain-text"),
            .rtf
        ]

        for type in types {
            if type == .rtf,
               let data = pboard.data(forType: .rtf),
               let attributed = NSAttributedString(rtf: data, documentAttributes: nil) {
                let text = attributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    return text
                }
                continue
            }

            if let text = pboard.string(forType: type)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return text
            }
        }

        if let objects = pboard.readObjects(forClasses: [NSString.self], options: nil) as? [String],
           let text = objects.first?.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            return text
        }

        return nil
    }

    private func triggerFromManualEntry(
        mode: ManualEntryMode,
        preferredText: String? = nil,
        preferredApp: NSRunningApplication? = nil,
        onError: ((String) -> Void)? = nil
    ) {
        floatingButtonController.hide()

        selectionMonitor.captureCurrentSelection { [weak self] context in
            guard let self else { return }

            if let context {
                switch mode {
                case .improve:
                    self.improve(context)
                case .quickReplace:
                    self.quickReplace(context)
                case .quickAction:
                    self.runQuickAction(context)
                }
                return
            }

            if let preferredText,
               preferredText.count >= 2,
               preferredText.count <= 4_000,
               let fallback = self.makeFallbackContext(text: preferredText, preferredApp: preferredApp) {
                switch mode {
                case .improve:
                    self.improve(fallback)
                case .quickReplace:
                    self.quickReplace(fallback)
                case .quickAction:
                    self.runQuickAction(fallback)
                }
                return
            }

            let message = "No selected text found. Select text first, then try again."
            onError?(message)
            self.showQuickReplaceError(message)
        }
    }

    private func makeFallbackContext(
        text: String,
        preferredApp: NSRunningApplication? = nil
    ) -> SelectionContext? {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let app = preferredApp
            ?? selectionMonitor.lastKnownFrontApp
            ?? NSWorkspace.shared.runningApplications.first(where: {
                $0.isActive && $0.processIdentifier != selfPID
            })
            ?? NSWorkspace.shared.frontmostApplication.flatMap {
                $0.processIdentifier == selfPID ? nil : $0
            }

        guard let app, app.processIdentifier != selfPID else {
            // Still allow Improve/Copy with suggestions even if we lost the source app.
            // Replace may fail later, but at least the service won't show a false "no text" error.
            let dummy = AXUIElementCreateApplication(selfPID)
            return SelectionContext(
                text: text,
                focusedElement: dummy,
                selectedTextRange: nil,
                selectedTextBounds: nil,
                appProcessIdentifier: selfPID,
                appBundleURL: nil,
                appName: "the current app",
                mouseLocation: NSEvent.mouseLocation
            )
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        return SelectionContext(
            text: text,
            focusedElement: appElement,
            selectedTextRange: nil,
            selectedTextBounds: nil,
            appProcessIdentifier: app.processIdentifier,
            appBundleURL: app.bundleURL,
            appName: app.localizedName ?? "the current app",
            mouseLocation: NSEvent.mouseLocation
        )
    }

    @objc private func openSettings() {
        openSettingsWindow()
    }

    private func openSettingsWindow() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                settings: settings,
                permissionController: permissionController,
                inputMonitoringController: inputMonitoringController,
                onSettingsSaved: { [weak self] in
                    guard let self else { return }
                    self.floatingButtonController.setQuickActionTitle(self.settings.resolvedQuickActionName)
                    self.selectionMonitor.refreshAfterSettingsChange()
                }
            )
        }

        settingsWindowController?.show()
    }

    @objc private func toggleSelectionHelper() {
        settings.setSelectionHelperEnabled(!settings.isSelectionHelperEnabled)
        selectionMonitor.refreshAfterSettingsChange()

        if !settings.isSelectionHelperEnabled {
            floatingButtonController.hide()
            suggestionsPanelController.close()
        }
    }

    @objc private func requestAccessibilityPermission() {
        permissionController.request()
    }

    @objc private func requestInputMonitoringPermission() {
        inputMonitoringController.request()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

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
    private var helperMenuItem: NSMenuItem?
    private var permissionMenuItem: NSMenuItem?
    private var inputMonitoringMenuItem: NSMenuItem?
    private var settingsWindowController: SettingsWindowController?
    private let floatingButtonController = FloatingButtonController()
    private let suggestionsPanelController = SuggestionsPanelController()
    private var currentTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupSelectionHandling()

        permissionController.request()
        inputMonitoringController.request()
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

        floatingButtonController.onClick = { [weak self] context in
            self?.improve(context)
        }

        suggestionsPanelController.onUse = { [weak self] suggestion in
            self?.replaceSelection(with: suggestion)
        }

        suggestionsPanelController.onCopy = { suggestion in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(suggestion, forType: .string)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        permissionController.refresh()
        inputMonitoringController.refresh()
        helperMenuItem?.state = settings.isSelectionHelperEnabled ? .on : .off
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
        floatingButtonController.hide()
        suggestionsPanelController.showLoading(for: context)

        guard settings.hasAPIKey else {
            suggestionsPanelController.showError("Add an API key in Settings first.")
            openSettingsWindow()
            return
        }

        currentTask?.cancel()
        let client = LLMClient(settings: settings)
        currentTask = Task {
            do {
                let suggestions = try await withTimeout(seconds: 35) {
                    try await client.improve(text: context.text)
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

    private func replaceSelection(with suggestion: String) {
        guard let context = suggestionsPanelController.context else {
            return
        }

        suggestionsPanelController.close()
        let replaced = TextReplacementService.replaceSelection(
            in: context,
            with: suggestion
        )

        if !replaced {
            suggestionsPanelController.showError("Could not replace the selected text in \(context.appName).")
        }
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
                    self?.selectionMonitor.refreshAfterSettingsChange()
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

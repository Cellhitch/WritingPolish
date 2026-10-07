import AppKit
import SwiftUI

final class SettingsWindowController {
    private let window: NSWindow

    init(
        settings: AppSettings,
        permissionController: AccessibilityPermissionController,
        inputMonitoringController: InputMonitoringPermissionController,
        onSettingsSaved: @escaping () -> Void
    ) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.setContentSize(NSSize(width: 560, height: 580))
        window.title = "WritingPolish Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: SettingsView(
                settings: settings,
                permissionController: permissionController,
                inputMonitoringController: inputMonitoringController,
                onSettingsSaved: onSettingsSaved
            )
        )
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

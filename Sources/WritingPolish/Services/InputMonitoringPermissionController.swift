import AppKit
import CoreGraphics

final class InputMonitoringPermissionController: ObservableObject {
    @Published private(set) var isTrusted: Bool = CGPreflightListenEventAccess()

    func refresh() {
        isTrusted = CGPreflightListenEventAccess()
    }

    func request() {
        _ = CGRequestListenEventAccess()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.refresh()
        }
    }

    func openSystemSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

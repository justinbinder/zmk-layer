import AppKit
import IOKit.hid

/// Tracks the Input Monitoring permission that IOKit HID access requires.
/// The grant is tied to the app's code signature, so it is often lost after a rebuild.
@Observable
final class InputMonitoringMonitor {

    static let shared = InputMonitoringMonitor()

    private(set) var isGranted: Bool

    private var timer: Timer?

    private init() {
        isGranted = Self.currentAccess()
    }

    /// Re-checks the permission now; once it is granted, reopens the HID manager.
    func refresh() {
        let granted = Self.currentAccess()
        let becameGranted = granted && !isGranted
        isGranted = granted
        if becameGranted {
            SharedHIDManager.shared.restart()
        }
    }

    /// Polls while the permission is missing so the UI recovers as soon as it is granted.
    func startMonitoring() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func openSystemSettings() {
        // Prompts the first time; afterwards the system settings pane is the only way to change it.
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func currentAccess() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }
}

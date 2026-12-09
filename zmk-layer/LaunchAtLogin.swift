import AppKit
import ServiceManagement

/// Registers the app as a login item, and offers to install it in Applications first.
///
/// `SMAppService.mainApp` registers whichever copy is calling it, and a login item that points at a
/// build folder, a Downloads folder or a mounted disk image stops working once that location goes
/// away. So when the running copy isn't in an Applications folder, enabling "Launch at login" offers
/// to copy it there, relaunch from the copy, and register the copy instead.
@MainActor
@Observable
final class LaunchAtLogin {

    static let shared = LaunchAtLogin()

    /// Passed to the relaunched copy so it registers itself as the login item.
    static let enableArgument = "--enable-launch-at-login"

    private(set) var status: SMAppService.Status
    private(set) var lastError: String?

    private let service = SMAppService.mainApp
    private let fileManager = FileManager.default

    private init() {
        status = SMAppService.mainApp.status
    }

    var isEnabled: Bool { status == .enabled }
    var needsApproval: Bool { status == .requiresApproval }

    /// Re-reads the status; the user can change it behind our back in System Settings.
    func refresh() {
        status = service.status
    }

    // MARK: - Location

    var bundleURL: URL { Bundle.main.bundleURL }

    /// `/Applications` and `~/Applications`, the folders a login item can safely live in.
    private var installFolders: [URL] {
        [
            URL(filePath: "/Applications", directoryHint: .isDirectory),
            fileManager.homeDirectoryForCurrentUser.appending(path: "Applications", directoryHint: .isDirectory),
        ]
    }

    var isInstalledLocation: Bool {
        let folder = bundleURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        return installFolders.contains { $0.resolvingSymlinksInPath().path == folder }
    }

    /// `/Applications` when the user can write there, otherwise `~/Applications`.
    var installDestination: URL {
        let folder = fileManager.isWritableFile(atPath: installFolders[0].path) ? installFolders[0] : installFolders[1]
        return folder.appending(path: bundleURL.lastPathComponent)
    }

    /// Running a login item from a read-only disk image or a Gatekeeper translocation can't last.
    private var canRegisterInPlace: Bool {
        if bundleURL.path.contains("/AppTranslocation/") { return false }
        let readOnly = try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly
        return readOnly != true
    }

    // MARK: - Enable / disable

    func setEnabled(_ enabled: Bool) {
        lastError = nil
        if !enabled {
            do {
                try service.unregister()
            } catch {
                lastError = error.localizedDescription
            }
            refresh()
        } else if isInstalledLocation {
            register()
        } else {
            offerInstall()
        }
    }

    /// Called at launch: a copy that was just installed and relaunched finishes the job here.
    func handleLaunchArguments() {
        guard CommandLine.arguments.contains(Self.enableArgument), isInstalledLocation else { return }
        register(replacingExisting: true)
    }

    private func register(replacingExisting: Bool = false) {
        do {
            // Re-registering records this copy's location, in case an older copy was registered.
            if replacingExisting, service.status != .notRegistered {
                try? service.unregister()
            }
            try service.register()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
        if needsApproval { showApprovalAlert() }
    }

    // MARK: - Install

    /// Asks whether to copy the running app into Applications and make that copy the login item.
    func offerInstall() {
        let destination = installDestination
        let replacing = fileManager.fileExists(atPath: destination.path)
        let here = displayPath(bundleURL.deletingLastPathComponent())
        let there = displayPath(destination.deletingLastPathComponent())

        let alert = NSAlert()
        alert.messageText = "Install in Applications?"
        var detail = "This copy is running from \(here). To keep launching at login it needs to live in a "
            + "permanent place. It can be copied to \(there) and relaunched from there, and that copy will "
            + "become the one that opens at login."
        if replacing {
            detail += " The copy already in \(there) will be moved to the Trash."
        }
        alert.informativeText = detail
        alert.addButton(withTitle: "Copy and Relaunch")
        let canRunHere = canRegisterInPlace
        if canRunHere { alert.addButton(withTitle: "Use This Location") }
        alert.addButton(withTitle: "Cancel")

        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { await installAndRelaunch(to: destination) }
        case .alertSecondButtonReturn where canRunHere:
            register()
        default:
            refresh()
        }
    }

    private func installAndRelaunch(to destination: URL) async {
        do {
            try fileManager.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

            // Another copy (typically the installed one) may be running; quit it so it can be replaced.
            let others = otherRunningCopies()
            others.forEach { $0.terminate() }
            var polls = 0
            while polls < 30, others.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(for: .milliseconds(100))
                polls += 1
            }

            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.trashItem(at: destination, resultingItemURL: nil)
            }
            try fileManager.copyItem(at: bundleURL, to: destination)
        } catch {
            lastError = error.localizedDescription
            showAlert(title: "Couldn\u{2019}t install the app", message: error.localizedDescription)
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [Self.enableArgument]
        do {
            _ = try await NSWorkspace.shared.openApplication(at: destination, configuration: configuration)
            NSApp.terminate(nil)
        } catch {
            lastError = error.localizedDescription
            showAlert(
                title: "Installed, but couldn\u{2019}t relaunch",
                message: "The app was copied to \(displayPath(destination)). Open that copy and turn on "
                    + "Launch at login there.\n\n\(error.localizedDescription)")
        }
    }

    private func otherRunningCopies() -> [NSRunningApplication] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me }
    }

    // MARK: - Alerts

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func showApprovalAlert() {
        let alert = NSAlert()
        alert.messageText = "Allow ZMK Layer Monitor in Login Items"
        alert.informativeText = "macOS needs you to allow this app under Login Items before it can open at login."
        alert.addButton(withTitle: "Open Login Items Settings")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { openLoginItemsSettings() }
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }

    /// `~/Applications` rather than the full home path.
    func displayPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}

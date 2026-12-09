import SwiftUI

/// Minimal menu bar popover with key actions only.
struct ContentView: View {

    let hidManager: HIDManager

    @Environment(\.openSettings) private var openSettings
    private let permission = InputMonitoringMonitor.shared
    @State private var hasLayout = KeymapParser.load() != nil
    @State private var layoutShown = SharedKeyboardOverlay.shared.isShown

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if hasLayout {
                Button(layoutShown ? "Hide Layout" : "Show Layout") {
                    SharedKeyboardOverlay.shared.toggle()
                    layoutShown = SharedKeyboardOverlay.shared.isShown
                }

                Divider()
            }

            if !permission.isGranted {
                Button("\u{26A0}\u{FE0F} Input Monitoring Not Granted\u{2026}") {
                    permission.openSystemSettings()
                }

                Divider()
            }

            Button("Settings\u{2026}") {
                openSettings()
                NSApp.activate()
            }

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(4)
        .onAppear {
            permission.refresh()
            hasLayout = KeymapParser.load() != nil
            layoutShown = SharedKeyboardOverlay.shared.isShown
        }
    }
}

//
//  zmk_layerApp.swift
//  zmk-layer
//
//  Created by Piotr Filipp on 26/02/2026.
//

import SwiftUI

@main
struct zmk_layerApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra {
            ContentView(hidManager: SharedHIDManager.shared)
        } label: {
            MenuBarLabel(hidManager: SharedHIDManager.shared)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
        }
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var overlayController: OverlayWindowController?
    private let hotkeyService = HotkeyService()
    private var onboardingWindow: OnboardingWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchAtLogin.shared.handleLaunchArguments()
        if OnboardingState.hasCompletedOnboarding {
            startNormalFlow()
        } else {
            showOnboarding()
        }
    }

    private func showOnboarding() {
        let window = OnboardingWindow()
        window.onComplete = { [weak self] in
            self?.onboardingWindow = nil
            self?.startNormalFlow()
        }
        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func startNormalFlow() {
        InputMonitoringMonitor.shared.startMonitoring()
        let controller = OverlayWindowController(hidManager: SharedHIDManager.shared)
        self.overlayController = controller
        controller.showOverlay()

        setupHotkey()
    }

    private func setupHotkey() {
        let settings = SharedHotkeySettings.shared
        hotkeyService.onHotkeyPressed = {
            SharedKeyboardOverlay.shared.toggle()
        }
        settings.onShortcutChanged = { [weak self] in
            self?.hotkeyService.restart(settings: SharedHotkeySettings.shared)
        }
        hotkeyService.start(settings: settings)
    }

    @objc func toggleKeyboardOverlay() {
        SharedKeyboardOverlay.shared.toggle()
    }
}

// MARK: - Shared HID Manager

/// Singleton so both the menu bar popover and the overlay panel observe the same HID state.
enum SharedHIDManager {
    static let shared = HIDManager()
}

/// Singleton for the keyboard overlay so ContentView can toggle it without going through the delegate.
enum SharedKeyboardOverlay {
    static let shared = KeyboardOverlayController(hidManager: SharedHIDManager.shared)
}

/// Singleton for hotkey settings so both the popover and app delegate share the same instance.
enum SharedHotkeySettings {
    static let shared = HotkeySettings()
}

// MARK: - Menu Bar Label

/// The status item: a keyboard icon, plus the current layer name at a constant width when enabled.
/// A layer with an assigned color gets that color as a rounded background behind the whole item.
struct MenuBarLabel: View {

    let hidManager: HIDManager

    var body: some View {
        let settings = LayerSettings.shared
        // Reading these here makes the label re-render when the layer or any setting changes.
        let layer = hidManager.currentLayer
        if settings.indicatorMode.showsMenuBar {
            let showName = hidManager.isConnected && settings.showsInMenuBar(layer)
            let background = showName ? settings.color(for: layer) : nil
            let foreground = background?.contrastingForeground ?? .black

            let content = HStack(spacing: 4) {
                Image(systemName: "keyboard")
                LayerLabel(
                    text: showName ? settings.displayName(for: layer) : "",
                    widthLabels: settings.menuBarLabels
                )
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .opacity(showName && hidManager.isLocked ? 1 : 0)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(foreground)
            // Padding is applied with or without a color so the item keeps one width.
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background {
                if let background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(background)
                }
            }

            // Status items size to their content; rendering to an image keeps the width fixed.
            // Uncolored layers use a template image so the system tints it for light/dark menu bars.
            let renderer = ImageRenderer(content: content)
            let _ = renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
            if let image = renderer.nsImage {
                let _ = image.isTemplate = background == nil
                Image(nsImage: image)
            } else {
                Image(systemName: "keyboard")
            }
        } else {
            Image(systemName: "keyboard")
        }
    }
}

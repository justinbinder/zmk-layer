import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {

    @State private var importedLayout: KeyboardLayoutData? = KeymapParser.load()
    @State private var importError: String?
    private let permission = InputMonitoringMonitor.shared
    private let launchAtLogin = LaunchAtLogin.shared

    var body: some View {
        Form {

            // MARK: Layers

            Section("Layers") {
                Grid(alignment: .center, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        Text("#")
                            .frame(width: Column.index, alignment: .trailing)
                        Text("Name")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        columnHeader("Menu", width: Column.menu, help: "Show the layer in the menu bar item")
                        columnHeader("Overlay", width: Column.overlay, help: "Show the layer in the floating overlay")
                        columnHeader("Timeout", width: Column.timeout, help: "Overlay only: hide after the timeout instead of staying up while the layer is active")
                        columnHeader("Color", width: Column.color, help: "Background color for the layer")
                        Color.clear.frame(width: Column.remove, height: 1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Divider()

                    ForEach(Array(LayerSettings.shared.layers.enumerated()), id: \.element.id) { arrayIndex, config in
                        GridRow {
                            Text("\(config.index)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: Column.index, alignment: .trailing)

                            TextField("Name", text: binding(for: arrayIndex, keyPath: \.name))
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: .infinity)

                            checkbox(binding(for: arrayIndex, keyPath: \.showInMenuBar), width: Column.menu)
                                .help("Show this layer in the menu bar item")

                            checkbox(binding(for: arrayIndex, keyPath: \.showInOverlay), width: Column.overlay)
                                .help("Show this layer in the floating overlay")

                            checkbox(binding(for: arrayIndex, keyPath: \.hidesAfterTimeout), width: Column.timeout)
                                .disabled(!config.showInOverlay)
                                .help("Hide the overlay after the timeout instead of keeping it up while this layer is active")

                            colorControl(for: arrayIndex)
                                .frame(width: Column.color)

                            Button {
                                LayerSettings.shared.removeLayer(at: arrayIndex)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .frame(width: Column.remove)
                            .help("Remove this layer")
                        }
                    }
                }

                optionNote("A layer with both Menu and Overlay unchecked is never shown. Timeout only applies to the overlay.")

                HStack {
                    Button {
                        LayerSettings.shared.addLayer()
                    } label: {
                        Label("Add Layer", systemImage: "plus.circle")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button("Reset") {
                        LayerSettings.shared.resetToDefaults()
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }

            // MARK: Display

            Section {
                Toggle("Show only when locked", isOn: Binding(
                    get: { LayerSettings.shared.showOnlyWhenLocked },
                    set: { LayerSettings.shared.showOnlyWhenLocked = $0 }
                ))
                optionNote("The overlay appears only for layers you have switched to and left on (for example with a toggle key), not for layers you are merely holding. Returning to the base layer still flashes the overlay briefly.")

                Toggle("Show momentary from locked", isOn: Binding(
                    get: { LayerSettings.shared.showMomentaryFromLocked },
                    set: { LayerSettings.shared.showMomentaryFromLocked = $0 }
                ))
                .disabled(!LayerSettings.shared.showOnlyWhenLocked)
                optionNote("Requires \u{201C}Show only when locked.\u{201D} While a layer is locked, still show the overlay when you hold a key to reach another layer, and hide it again when you let go.")

                optionNote("Both options affect the overlay only. The menu bar item always shows the current layer. Use the Menu and Overlay columns in the Layers table to choose where each layer appears.")
            } header: {
                Text("Display")
            }

            // MARK: Overlay Appearance

            Section("Layer Indicator") {
                Picker("Show In", selection: Binding(
                    get: { LayerSettings.shared.indicatorMode },
                    set: { LayerSettings.shared.indicatorMode = $0 }
                )) {
                    ForEach(IndicatorMode.allCases) { Text($0.label).tag($0) }
                }

                Toggle("Constant overlay width", isOn: Binding(
                    get: { LayerSettings.shared.overlayConstantWidth },
                    set: { LayerSettings.shared.overlayConstantWidth = $0 }
                ))
                .help("Size the overlay to the widest layer name so it doesn't resize when layers change")

                Toggle("Use layer colors in overlay", isOn: Binding(
                    get: { LayerSettings.shared.overlayUsesLayerColors },
                    set: { LayerSettings.shared.overlayUsesLayerColors = $0 }
                ))
                .help("Fill the overlay with the layer's color. Layers without a color keep the dark background.")

                LabeledContent("Size") {
                    HStack {
                        Slider(value: Binding(
                            get: { LayerSettings.shared.overlayScale },
                            set: { LayerSettings.shared.overlayScale = $0 }
                        ), in: LayerSettings.scaleRange)
                        Text("\(Int((LayerSettings.shared.overlayScale * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Opacity") {
                    HStack {
                        Slider(value: Binding(
                            get: { LayerSettings.shared.overlayOpacity },
                            set: { LayerSettings.shared.overlayOpacity = $0 }
                        ), in: LayerSettings.opacityRange)
                        Text("\(Int((LayerSettings.shared.overlayOpacity * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                LabeledContent("Timeout") {
                    HStack {
                        Slider(value: Binding(
                            get: { LayerSettings.shared.overlayTimeout },
                            set: { LayerSettings.shared.overlayTimeout = $0 }
                        ), in: LayerSettings.timeoutRange, step: 0.5)
                        Text(String(format: "%.1fs", LayerSettings.shared.overlayTimeout))
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                Picker("Position", selection: Binding(
                    get: { LayerSettings.shared.overlayPosition },
                    set: { LayerSettings.shared.overlayPosition = $0 }
                )) {
                    ForEach(OverlayPosition.allCases) { Text($0.label).tag($0) }
                }

                Picker("Animation", selection: Binding(
                    get: { LayerSettings.shared.overlayAnimation },
                    set: { LayerSettings.shared.overlayAnimation = $0 }
                )) {
                    ForEach(OverlayAnimation.allCases) { Text($0.label).tag($0) }
                }
            }

            // MARK: Startup

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))

                LabeledContent("Running from") {
                    Text(launchAtLogin.displayPath(launchAtLogin.bundleURL))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(launchAtLogin.bundleURL.path)
                }

                if !launchAtLogin.isInstalledLocation {
                    optionNote("This copy isn\u{2019}t in an Applications folder. Install it so the login item keeps working.")
                    Button("Install in Applications\u{2026}") {
                        launchAtLogin.offerInstall()
                    }
                }

                if launchAtLogin.needsApproval {
                    optionNote("macOS is waiting for you to allow this app in Login Items.")
                    Button("Open Login Items Settings\u{2026}") {
                        launchAtLogin.openLoginItemsSettings()
                    }
                }

                if let error = launchAtLogin.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            // MARK: Permissions

            Section("Permissions") {
                LabeledContent("Input Monitoring") {
                    if permission.isGranted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("Not granted", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                if !permission.isGranted {
                    Text("Required to read your keyboard\u{2019}s layer. After rebuilding the app, the old entry may need to be removed (\u{2212}) and re-added in System Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Open Input Monitoring Settings\u{2026}") {
                        permission.openSystemSettings()
                    }
                }
            }

            // MARK: Keyboard Layout

            Section("Keyboard Layout") {
                if let layout = importedLayout {
                    LabeledContent("Imported") {
                        Text("\(layout.physicalKeys.count) keys, \(layout.layers.count) layers")
                            .foregroundStyle(.secondary)
                    }
                }

                if let error = importError {
                    Text(error)
                        .foregroundStyle(.red)
                }

                HStack(spacing: 8) {
                    Button("Import Layout\u{2026}") {
                        importKeymapFile()
                    }

                    if importedLayout != nil {
                        Button("Show Layout") {
                            SharedKeyboardOverlay.shared.toggle()
                        }
                    }
                }

                LabeledContent("Toggle Layout") {
                    ShortcutRecorderView(keyCombo: Binding(
                        get: { SharedHotkeySettings.shared.overlayShortcut },
                        set: { SharedHotkeySettings.shared.overlayShortcut = $0 }
                    ))
                }
            }

            // MARK: About

            Section {
                VStack(spacing: 4) {
                    Text("ZMK Layer Monitor")
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Text(verbatim: "\u{00A9} \(Calendar.current.component(.year, from: Date())) Piotr Filipp")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Link(destination: URL(string: "https://apps.filipp.tech")!) {
                        Text(verbatim: "apps.filipp.tech")
                    }
                    .font(.footnote)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 760)
        .onAppear {
            permission.refresh()
            launchAtLogin.refresh()
        }
    }

    // MARK: - Import

    private func importKeymapFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "keymap")!]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Select a .keymap file"

        guard panel.runModal() == .OK, let keymapURL = panel.url else { return }

        do {
            let layoutData = try KeymapParser.parse(keymapURL: keymapURL)
            KeymapParser.save(layoutData)
            importedLayout = layoutData
            importError = nil
            SharedKeyboardOverlay.shared.reloadLayout()
        } catch {
            importError = error.localizedDescription
        }
    }

    // MARK: - Helpers

    private enum Column {
        static let index: CGFloat = 18
        static let menu: CGFloat = 44
        static let overlay: CGFloat = 54
        static let timeout: CGFloat = 54
        static let color: CGFloat = 62
        static let remove: CGFloat = 20
    }

    private func columnHeader(_ title: String, width: CGFloat, help: String) -> some View {
        Text(title)
            .frame(width: width)
            .help(help)
    }

    private func checkbox(_ isOn: Binding<Bool>, width: CGFloat) -> some View {
        Toggle("", isOn: isOn)
            .labelsHidden()
            .toggleStyle(.checkbox)
            .frame(width: width)
    }

    private func optionNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A swatch that picks the layer's menu bar color, with a way to clear it again.
    @ViewBuilder
    private func colorControl(for index: Int) -> some View {
        let layers = LayerSettings.shared.layers
        if layers.indices.contains(index), let hex = layers[index].colorHex {
            HStack(spacing: 4) {
                ColorPicker("Color", selection: Binding(
                    get: { Color(hex: hex) ?? .accentColor },
                    set: { newColor in
                        guard LayerSettings.shared.layers.indices.contains(index) else { return }
                        LayerSettings.shared.layers[index].colorHex = newColor.hexString
                    }
                ), supportsOpacity: false)
                .labelsHidden()

                Button {
                    guard LayerSettings.shared.layers.indices.contains(index) else { return }
                    LayerSettings.shared.layers[index].colorHex = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove this layer's color")
            }
        } else {
            Button {
                guard LayerSettings.shared.layers.indices.contains(index) else { return }
                LayerSettings.shared.layers[index].colorHex = Self.defaultLayerColorHex
            } label: {
                Image(systemName: "paintpalette")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Give this layer a background color")
        }
    }

    private static let defaultLayerColorHex = "0A84FF"

    // MARK: - Binding Helper

    private func binding(for index: Int, keyPath: WritableKeyPath<LayerConfig, String>) -> Binding<String> {
        Binding(
            get: {
                guard LayerSettings.shared.layers.indices.contains(index) else { return "" }
                return LayerSettings.shared.layers[index][keyPath: keyPath]
            },
            set: { newValue in
                guard LayerSettings.shared.layers.indices.contains(index) else { return }
                LayerSettings.shared.layers[index][keyPath: keyPath] = newValue
            }
        )
    }

    private func binding(for index: Int, keyPath: WritableKeyPath<LayerConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: {
                guard LayerSettings.shared.layers.indices.contains(index) else { return true }
                return LayerSettings.shared.layers[index][keyPath: keyPath]
            },
            set: { newValue in
                guard LayerSettings.shared.layers.indices.contains(index) else { return }
                LayerSettings.shared.layers[index][keyPath: keyPath] = newValue
            }
        )
    }
}

//
//  LayerSettings.swift
//  zmk-layer
//
//  Created by Piotr Filipp on 26/02/2026.
//

import SwiftUI

/// The old per-layer Stay/Timeout/Hide setting, kept only to read settings saved by earlier versions.
private enum LegacyLayerBehavior: String, Codable {
    case stay, timeout, hide
}

enum IndicatorMode: String, CaseIterable, Identifiable {
    case overlay, menuBar, both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .overlay: "Overlay"
        case .menuBar: "Menu Bar"
        case .both: "Overlay and Menu Bar"
        }
    }

    var showsOverlay: Bool { self != .menuBar }
    var showsMenuBar: Bool { self != .overlay }
}

struct LayerConfig: Codable, Identifiable {
    var id: UInt8 { index }
    let index: UInt8
    var name: String
    var emoji: String
    /// Whether this layer's name appears in the menu bar item.
    var showInMenuBar: Bool
    /// Whether this layer's name appears in the floating overlay.
    var showInOverlay: Bool
    /// When true the overlay hides after the timeout; when false it stays up while the layer is active.
    var hidesAfterTimeout: Bool
    /// Menu bar (and optionally overlay) background as `RRGGBB` hex; nil means no color.
    var colorHex: String?

    init(index: UInt8, name: String, emoji: String, hidesAfterTimeout: Bool? = nil) {
        self.index = index
        self.name = name
        self.emoji = emoji
        self.showInMenuBar = true
        self.showInOverlay = true
        // The base layer is the one you return to constantly, so it flashes instead of staying up.
        self.hidesAfterTimeout = hidesAfterTimeout ?? (index == 0)
        self.colorHex = nil
    }

    private enum CodingKeys: String, CodingKey {
        case index, name, emoji, showInMenuBar, showInOverlay, hidesAfterTimeout, colorHex
        case behavior // legacy
        case persists // legacy
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = try c.decode(UInt8.self, forKey: .index)
        name = try c.decode(String.self, forKey: .name)
        emoji = try c.decode(String.self, forKey: .emoji)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)

        // Settings from before Stay/Timeout/Hide became checkboxes.
        let legacyBehavior = (try? c.decodeIfPresent(LegacyLayerBehavior.self, forKey: .behavior)).flatMap { $0 }
        let legacyPersists = (try? c.decodeIfPresent(Bool.self, forKey: .persists)).flatMap { $0 }

        if let saved = try c.decodeIfPresent(Bool.self, forKey: .hidesAfterTimeout) {
            hidesAfterTimeout = saved
        } else if let legacyBehavior {
            hidesAfterTimeout = legacyBehavior == .timeout
        } else if let legacyPersists {
            hidesAfterTimeout = !legacyPersists
        } else {
            hidesAfterTimeout = index == 0
        }

        // "Hide" used to be its own behavior; it now means shown nowhere.
        let wasHidden = legacyBehavior == .hide
        let savedMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? true
        let savedOverlay = try c.decodeIfPresent(Bool.self, forKey: .showInOverlay) ?? true
        showInMenuBar = savedMenuBar && !wasHidden
        showInOverlay = savedOverlay && !wasHidden
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(index, forKey: .index)
        try c.encode(name, forKey: .name)
        try c.encode(emoji, forKey: .emoji)
        try c.encode(showInMenuBar, forKey: .showInMenuBar)
        try c.encode(showInOverlay, forKey: .showInOverlay)
        try c.encode(hidesAfterTimeout, forKey: .hidesAfterTimeout)
        try c.encodeIfPresent(colorHex, forKey: .colorHex)
    }
}

enum OverlayPosition: String, CaseIterable, Identifiable {
    case topLeft, topCenter, topRight
    case middle
    case bottomLeft, bottomCenter, bottomRight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .topLeft: "Top Left"
        case .topCenter: "Top Center"
        case .topRight: "Top Right"
        case .middle: "Middle"
        case .bottomLeft: "Bottom Left"
        case .bottomCenter: "Bottom Center"
        case .bottomRight: "Bottom Right"
        }
    }
}

enum OverlayAnimation: String, CaseIterable, Identifiable {
    case none, bounce, zoom, flash, flashCooldown, flashWhenHidden

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: "None"
        case .bounce: "Bounce"
        case .zoom: "Zoom"
        case .flash: "Opacity Flash"
        case .flashCooldown: "Opacity Flash (1s cooldown)"
        case .flashWhenHidden: "Opacity Flash (only when appearing)"
        }
    }
}

@Observable
final class LayerSettings {

    static let shared = LayerSettings()

    var layers: [LayerConfig] {
        didSet { save() }
    }

    private static let defaultLayers: [LayerConfig] = [
        LayerConfig(index: 0, name: "Base", emoji: ""),
        LayerConfig(index: 1, name: "Lower", emoji: ""),
        LayerConfig(index: 2, name: "Raise", emoji: ""),
        LayerConfig(index: 3, name: "Adjust", emoji: ""),
        LayerConfig(index: 4, name: "Nav", emoji: ""),
        LayerConfig(index: 5, name: "Num", emoji: ""),
        LayerConfig(index: 6, name: "Sym", emoji: ""),
        LayerConfig(index: 7, name: "Fun", emoji: ""),
    ]

    var showOnlyWhenLocked: Bool {
        didSet { UserDefaults.standard.set(showOnlyWhenLocked, forKey: Self.lockedOnlyKey) }
    }

    var showMomentaryFromLocked: Bool {
        didSet { UserDefaults.standard.set(showMomentaryFromLocked, forKey: Self.momentaryFromLockedKey) }
    }

    static let scaleRange: ClosedRange<Double> = 0.6...5.0
    static let opacityRange: ClosedRange<Double> = 0.2...1.0
    static let timeoutRange: ClosedRange<Double> = 0.5...10.0

    /// Seconds before the indicator hides for layers that don't persist.
    var overlayTimeout: Double {
        didSet { UserDefaults.standard.set(overlayTimeout, forKey: Self.timeoutKey) }
    }

    /// Size multiplier for the layer pill (1.0 = 100%).
    var overlayScale: Double {
        didSet { UserDefaults.standard.set(overlayScale, forKey: Self.scaleKey) }
    }

    var overlayOpacity: Double {
        didSet { UserDefaults.standard.set(overlayOpacity, forKey: Self.opacityKey) }
    }

    var overlayPosition: OverlayPosition {
        didSet { UserDefaults.standard.set(overlayPosition.rawValue, forKey: Self.positionKey) }
    }

    var indicatorMode: IndicatorMode {
        didSet { UserDefaults.standard.set(indicatorMode.rawValue, forKey: Self.modeKey) }
    }

    /// Size the overlay for the widest layer label so it doesn't resize as layers change.
    var overlayConstantWidth: Bool {
        didSet { UserDefaults.standard.set(overlayConstantWidth, forKey: Self.constantWidthKey) }
    }

    /// Fill the overlay pill with the layer's color (when it has one) instead of the default dark background.
    var overlayUsesLayerColors: Bool {
        didSet { UserDefaults.standard.set(overlayUsesLayerColors, forKey: Self.overlayColorsKey) }
    }

    var overlayAnimation: OverlayAnimation {
        didSet { UserDefaults.standard.set(overlayAnimation.rawValue, forKey: Self.animationKey) }
    }

    private static let scaleKey = "overlayScale"
    private static let modeKey = "indicatorMode"
    private static let constantWidthKey = "overlayConstantWidth"
    private static let timeoutKey = "overlayTimeout"
    private static let opacityKey = "overlayOpacity"
    private static let positionKey = "overlayPosition"
    private static let animationKey = "overlayAnimation"
    private static let overlayColorsKey = "overlayUsesLayerColors"
    private static let storageKey = "layerConfigs"
    private static let lockedOnlyKey = "showOnlyWhenLocked"
    private static let momentaryFromLockedKey = "showMomentaryFromLocked"

    private init() {
        self.showOnlyWhenLocked = UserDefaults.standard.bool(forKey: Self.lockedOnlyKey)
        self.showMomentaryFromLocked = UserDefaults.standard.bool(forKey: Self.momentaryFromLockedKey)
        let defaults = UserDefaults.standard
        let scale = defaults.object(forKey: Self.scaleKey) as? Double ?? 1.0
        self.overlayScale = min(max(scale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        self.indicatorMode = defaults.string(forKey: Self.modeKey).flatMap(IndicatorMode.init) ?? .overlay
        self.overlayConstantWidth = defaults.bool(forKey: Self.constantWidthKey)
        let timeout = defaults.object(forKey: Self.timeoutKey) as? Double ?? 2.0
        self.overlayTimeout = min(max(timeout, Self.timeoutRange.lowerBound), Self.timeoutRange.upperBound)
        let opacity = defaults.object(forKey: Self.opacityKey) as? Double ?? 1.0
        self.overlayOpacity = min(max(opacity, Self.opacityRange.lowerBound), Self.opacityRange.upperBound)
        self.overlayPosition = defaults.string(forKey: Self.positionKey).flatMap(OverlayPosition.init) ?? .topRight
        self.overlayUsesLayerColors = defaults.bool(forKey: Self.overlayColorsKey)
        self.overlayAnimation = defaults.string(forKey: Self.animationKey).flatMap(OverlayAnimation.init) ?? .bounce
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([LayerConfig].self, from: data) {
            self.layers = decoded
        } else {
            self.layers = Self.defaultLayers
        }
    }

    func displayName(for index: UInt8) -> String {
        let config = layers.first { $0.index == index }
        let name = config?.name ?? "Layer \(index)"
        let emoji = config?.emoji ?? ""
        return emoji.isEmpty ? name : "\(emoji) \(name)"
    }

    /// Whether the overlay hides after the timeout for this layer, rather than staying up.
    func hidesAfterTimeout(for index: UInt8) -> Bool {
        layers.first { $0.index == index }?.hidesAfterTimeout ?? (index == 0)
    }

    /// Whether the overlay may show this layer: both the global mode and the layer's checkbox allow it.
    func showsInOverlay(_ index: UInt8) -> Bool {
        guard indicatorMode.showsOverlay else { return false }
        return layers.first { $0.index == index }?.showInOverlay ?? true
    }

    /// Whether the menu bar item may show this layer's name.
    func showsInMenuBar(_ index: UInt8) -> Bool {
        guard indicatorMode.showsMenuBar else { return false }
        return layers.first { $0.index == index }?.showInMenuBar ?? true
    }

    /// Background color assigned to a layer, if any.
    func color(for index: UInt8) -> Color? {
        layers.first { $0.index == index }?.colorHex.flatMap(Color.init(hex:))
    }

    /// Labels of every layer the overlay can show, for sizing a constant-width overlay.
    var overlayLabels: [String] {
        layers.filter { showsInOverlay($0.index) }.map { displayName(for: $0.index) }
    }

    /// Labels of every layer the menu bar can show, for sizing its fixed-width item.
    var menuBarLabels: [String] {
        layers.filter { showsInMenuBar($0.index) }.map { displayName(for: $0.index) }
    }

    /// Fills the lowest unused layer number, so a deleted layer (e.g. 0) can be restored.
    func addLayer() {
        let used = Set(layers.map(\.index))
        guard let nextIndex = (0...UInt8.max).first(where: { !used.contains($0) }) else { return }
        let name = nextIndex == 0 ? "Base" : "Layer \(nextIndex)"
        layers.append(LayerConfig(index: nextIndex, name: name, emoji: ""))
        layers.sort { $0.index < $1.index }
    }

    func removeLayer(at index: Int) {
        guard layers.indices.contains(index) else { return }
        layers.remove(at: index)
    }

    func resetToDefaults() {
        layers = Self.defaultLayers
    }

    private func save() {
        if let data = try? JSONEncoder().encode(layers) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - Color <-> hex

extension Color {

    /// Parses `RRGGBB` (an optional leading `#` is ignored).
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// `RRGGBB` in sRGB, or nil if the color can't be converted.
    var hexString: String? {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }

    /// Black or white, whichever reads better on top of this color.
    var contrastingForeground: Color {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return .white }
        let luminance = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return luminance > 0.6 ? .black : .white
    }
}

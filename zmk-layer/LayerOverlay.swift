//
//  LayerOverlay.swift
//  zmk-layer
//
//  Created by Piotr Filipp on 26/02/2026.
//

import SwiftUI
import AppKit

// MARK: - Overlay Panel

/// A non-activating floating panel that sits above all windows and ignores mouse events.
final class OverlayPanel: NSPanel {

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Above notification banners (Notification Center sits at window layer 23) so a top-right overlay isn't covered.
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        hasShadow = false
    }
}

// MARK: - Label

/// Text that is sized to the widest of `widthLabels` (if any), so its width doesn't change with the layer.
struct LayerLabel: View {
    let text: String
    let widthLabels: [String]

    var body: some View {
        ZStack {
            ForEach(widthLabels, id: \.self) { label in
                Text(label).hidden().accessibilityHidden(true)
            }
            Text(text)
        }
    }
}

// MARK: - Overlay View

extension OverlayPosition {
    var alignment: Alignment {
        switch self {
        case .topLeft: .topLeading
        case .topCenter: .top
        case .topRight: .topTrailing
        case .middle: .center
        case .bottomLeft: .bottomLeading
        case .bottomCenter: .bottom
        case .bottomRight: .bottomTrailing
        }
    }

    var anchor: UnitPoint {
        switch self {
        case .topLeft: .topLeading
        case .topCenter: .top
        case .topRight: .topTrailing
        case .middle: .center
        case .bottomLeft: .bottomLeading
        case .bottomCenter: .bottom
        case .bottomRight: .bottomTrailing
        }
    }
}

/// Values animated by the attention effect when the layer changes.
private struct AttentionValues {
    var scale: CGFloat = 1
    var offsetY: CGFloat = 0
    /// 0 = at the configured opacity, 1 = fully opaque.
    var boost: Double = 0
}

/// The floating pill overlay that shows the current layer name and optional lock indicator.
struct LayerOverlayView: View {

    let layer: UInt8
    let isLocked: Bool
    let isVisible: Bool
    /// Changes whenever the attention animation should play.
    let attentionToken: Int

    private var settings: LayerSettings { LayerSettings.shared }

    private var layerDisplayName: String {
        settings.displayName(for: layer)
    }

    var body: some View {
        let baseOpacity = settings.overlayOpacity
        // Flash enters at 2x the set opacity (capped at 100%), expressed as a fraction of the way to opaque.
        let flashPeak = baseOpacity < 1 ? (min(1, baseOpacity * 2) - baseOpacity) / (1 - baseOpacity) : 0
        return pill
            .keyframeAnimator(initialValue: AttentionValues(), trigger: attentionToken) { content, value in
                content
                    .scaleEffect(value.scale)
                    .offset(y: value.offsetY)
                    .opacity(baseOpacity + (1 - baseOpacity) * value.boost)
            } keyframes: { _ in
                attentionKeyframes(for: settings.overlayAnimation, flashPeak: flashPeak)
            }
            .scaleEffect(isVisible ? 1 : 0.85, anchor: settings.overlayPosition.anchor)
            .opacity(isVisible ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.overlayPosition.alignment)
            .animation(.spring(duration: 0.35, bounce: 0.25), value: isVisible)
    }

    /// Laid out at the real size (fonts and padding scale) so text stays crisp at any setting.
    private var pill: some View {
        let s = settings.overlayScale
        let layerColor = settings.overlayUsesLayerColors ? settings.color(for: layer) : nil
        return HStack(spacing: 4 * s) {
            if isLocked || settings.overlayConstantWidth {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10 * s, weight: .semibold))
                    .opacity(isLocked ? 1 : 0)
            }

            LayerLabel(
                text: layerDisplayName,
                widthLabels: settings.overlayConstantWidth ? settings.overlayLabels : []
            )
            .font(.system(size: 13 * s, weight: .medium, design: .rounded))
        }
        .foregroundStyle(layerColor?.contrastingForeground ?? .white)
        .padding(.horizontal, 12 * s)
        .padding(.vertical, 6 * s)
        .background(layerColor ?? Color.black.opacity(0.55))
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5 * s)
        )
        .fixedSize()
    }

    @KeyframesBuilder<AttentionValues>
    private func attentionKeyframes(for animation: OverlayAnimation, flashPeak: Double) -> some Keyframes<AttentionValues> {
        KeyframeTrack(\.offsetY) {
            LinearKeyframe(animation == .bounce ? -10 * settings.overlayScale : 0, duration: 0.12)
            SpringKeyframe(0, duration: 0.5, spring: .bouncy)
        }
        KeyframeTrack(\.scale) {
            SpringKeyframe(animation == .zoom ? 1.4 : 1, duration: 0.15)
            SpringKeyframe(1, duration: 0.4, spring: .smooth)
        }
        KeyframeTrack(\.boost) {
            let isFlash = animation == .flash || animation == .flashCooldown || animation == .flashWhenHidden
            CubicKeyframe(isFlash ? flashPeak : 0, duration: 0.08)
            CubicKeyframe(0, duration: 0.7)
        }
    }
}

// MARK: - Overlay Window Controller

/// Manages the overlay panel lifecycle and positioning.
final class OverlayWindowController {

    /// Panel size at 100% scale; large enough for the pill with a long layer name.
    private static let baseSize = NSSize(width: 260, height: 50)
    private static let edgePadding: CGFloat = 12

    private var panel: OverlayPanel?
    private let hidManager: HIDManager

    init(hidManager: HIDManager) {
        self.hidManager = hidManager
        observeSettings()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateFrame()
        }
    }

    func showOverlay() {
        if panel == nil {
            createPanel()
        }
        panel?.orderFrontRegardless()
        panel?.ignoresMouseEvents = true
    }

    // MARK: - Panel Creation

    private func createPanel() {
        let panel = OverlayPanel(contentRect: NSRect(origin: .zero, size: Self.baseSize))
        panel.contentView = NSHostingView(rootView: OverlayContentWrapper(hidManager: hidManager))
        self.panel = panel
        updateFrame()
    }

    // MARK: - Layout

    /// Re-runs `updateFrame` whenever the size or position setting changes.
    private func observeSettings() {
        withObservationTracking {
            _ = LayerSettings.shared.overlayScale
            _ = LayerSettings.shared.overlayPosition
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.updateFrame()
                self?.observeSettings()
            }
        }
    }

    private func updateFrame() {
        guard let panel, let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        let pad = Self.edgePadding
        let scale = CGFloat(LayerSettings.shared.overlayScale)
        let size = NSSize(
            width: min(Self.baseSize.width * scale, area.width - pad * 2),
            height: min(Self.baseSize.height * scale, area.height - pad * 2)
        )

        let position = LayerSettings.shared.overlayPosition
        let x: CGFloat
        switch position {
        case .topLeft, .bottomLeft: x = area.minX + pad
        case .topRight, .bottomRight: x = area.maxX - size.width - pad
        case .topCenter, .middle, .bottomCenter: x = area.midX - size.width / 2
        }
        let y: CGFloat
        switch position {
        case .topLeft, .topCenter, .topRight: y = area.maxY - size.height - pad
        case .bottomLeft, .bottomCenter, .bottomRight: y = area.minY + pad
        case .middle: y = area.midY - size.height / 2
        }

        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    }
}

// MARK: - SwiftUI Wrapper (bridges controller visibility state into SwiftUI)

/// A small wrapper that observes both the HIDManager and the controller's visibility flag.
struct OverlayContentWrapper: View {

    let hidManager: HIDManager

    @State private var isVisible = false
    @State private var hideTask: Task<Void, Never>?
    @State private var hasReceivedNonZeroLayer = false
    @State private var attentionToken = 0
    @State private var lastFlash = Date.distantPast

    var body: some View {
        LayerOverlayView(
            layer: hidManager.currentLayer,
            isLocked: hidManager.isLocked,
            isVisible: isVisible,
            attentionToken: attentionToken
        )
        .onChange(of: hidManager.currentLayer) { oldValue, newValue in
            handleLayerChange(from: oldValue, to: newValue)
        }
        .onChange(of: hidManager.isLocked) { _, locked in
            guard LayerSettings.shared.showOnlyWhenLocked else { return }
            if locked && hidManager.currentLayer != 0 {
                show()
            } else if !locked && !(LayerSettings.shared.showMomentaryFromLocked && hidManager.isMomentaryFromLocked) {
                withAnimation { isVisible = false }
            }
        }
        .onChange(of: hidManager.isMomentaryFromLocked) { _, momentary in
            guard LayerSettings.shared.showOnlyWhenLocked,
                  LayerSettings.shared.showMomentaryFromLocked else { return }
            // When momentary ends and we return to a locked layer, isLocked handles visibility.
            // When momentary starts, ensure overlay stays visible.
            if momentary {
                show()
            }
        }
        .onChange(of: LayerSettings.shared.indicatorMode) { _, mode in
            if !mode.showsOverlay { withAnimation { isVisible = false } }
        }
        .onChange(of: hidManager.isConnected) { _, connected in
            if !connected {
                withAnimation { isVisible = false }
                hasReceivedNonZeroLayer = false
            }
        }
    }

    private func handleLayerChange(from oldLayer: UInt8, to newLayer: UInt8) {
        hideTask?.cancel()
        hideTask = nil

        if newLayer != 0 { hasReceivedNonZeroLayer = true }
        if !LayerSettings.shared.showsInOverlay(newLayer) {
            withAnimation { isVisible = false }
            return
        }

        triggerAttention()

        let lockedOnly = LayerSettings.shared.showOnlyWhenLocked

        if newLayer == 0 {
            // Don't show overlay if we've never left the base layer
            guard hasReceivedNonZeroLayer else { return }

            // Base layer: show briefly then fade out
            if !lockedOnly {
                show()
            } else {
                hideTask = Task {
                    try? await Task.sleep(for: .seconds(LayerSettings.shared.overlayTimeout))
                    guard !Task.isCancelled else { return }
                    withAnimation { isVisible = false }
                }
            }
        } else {
            hasReceivedNonZeroLayer = true
            if lockedOnly && !hidManager.isLocked
                && !(LayerSettings.shared.showMomentaryFromLocked && hidManager.isMomentaryFromLocked) {
                withAnimation { isVisible = false }
            } else {
                show()
            }
        }
    }

    /// Plays the attention animation, unless the chosen flash variant suppresses it right now.
    private func triggerAttention() {
        switch LayerSettings.shared.overlayAnimation {
        case .none:
            return
        case .bounce, .zoom, .flash:
            break
        case .flashCooldown:
            guard Date().timeIntervalSince(lastFlash) > 1 else { return }
        case .flashWhenHidden:
            guard !isVisible else { return }
        }
        lastFlash = Date()
        attentionToken += 1
    }

    /// Shows the indicator, then hides it after the timeout unless the current layer persists.
    private func show() {
        hideTask?.cancel()
        hideTask = nil
        guard LayerSettings.shared.showsInOverlay(hidManager.currentLayer) else {
            withAnimation { isVisible = false }
            return
        }
        withAnimation { isVisible = true }

        guard LayerSettings.shared.hidesAfterTimeout(for: hidManager.currentLayer) else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(LayerSettings.shared.overlayTimeout))
            guard !Task.isCancelled else { return }
            withAnimation { isVisible = false }
        }
    }
}

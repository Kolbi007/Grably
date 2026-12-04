//
//  KeystrokeOverlay.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import ApplicationServices
import SwiftUI

/// Shows keyboard shortcuts pressed during a screen recording as a label near the bottom of
/// the screen, so they end up in the video.
///
/// Only shortcuts (keys held with ⌘, ⌃ or ⌥) and special keys such as Return or the arrows
/// are shown, never plain typing, so passwords and messages typed while recording stay out
/// of the video. Seeing keys pressed in other apps needs Accessibility permission.
@MainActor
final class KeystrokeOverlayCoordinator {

    private var panel: NSPanel?
    private var monitors: [Any] = []
    private let state = KeystrokeState()
    private var hideTask: Task<Void, Never>?

    /// Whether Grably may see keys pressed in other apps, asking the user if it may not
    @discardableResult
    static func requestPermission() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Starts showing shortcuts on `screen`. Call after the recording has started: Grably's
    /// windows that exist when it starts are left out of the video.
    /// - Returns: Whether keys in other apps can be seen; without permission only Grably's own are.
    @discardableResult
    func start(on screen: NSScreen) -> Bool {
        stop()

        let hostingView = NSHostingView(rootView: KeystrokeLabel(state: state))
        let size = CGSize(width: 520, height: 90)
        let frame = CGRect(
            x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 60,
            width: size.width, height: size.height)

        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = hostingView
        panel.orderFrontRegardless()
        self.panel = panel

        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let text = Self.describe(event)
            Task { @MainActor in self?.show(text) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.show(Self.describe(event))
            return event
        }) {
            monitors.append(local)
        }
        return Self.requestPermission()
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        hideTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
        state.text = nil
    }

    private func show(_ text: String?) {
        guard let text else { return }
        state.text = text
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.state.text = nil
        }
    }

    /// The shortcut as it is written in menus, like ⌘⇧S, or nil for plain typing
    nonisolated static func describe(_ event: NSEvent) -> String? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers = ""
        if flags.contains(.control) { modifiers += "⌃" }
        if flags.contains(.option) { modifiers += "⌥" }
        if flags.contains(.shift) { modifiers += "⇧" }
        if flags.contains(.command) { modifiers += "⌘" }

        let special: [UInt16: String] = [
            36: "↩", 76: "↩", 48: "⇥", 49: "Space", 51: "⌫", 117: "⌦", 53: "esc",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ]
        let isShortcut = !flags.isDisjoint(with: [.command, .control, .option])

        if let key = special[event.keyCode] {
            // Space alone is typing
            return key == "Space" && !isShortcut ? nil : modifiers + key
        }
        guard isShortcut, let key = event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else {
            return nil
        }
        return modifiers + key
    }
}

@MainActor
@Observable
private final class KeystrokeState {
    var text: String?
}

private struct KeystrokeLabel: View {
    let state: KeystrokeState

    var body: some View {
        ZStack {
            if let text = state.text {
                Text(text)
                    .font(.system(.largeTitle, design: .rounded))
                    .bold()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.7), in: .rect(cornerRadius: 14))
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .id(text)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.15), value: state.text)
    }
}

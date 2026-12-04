//
//  ScreenshotQuickMenuPanel.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import SwiftUI

/// A floating panel that can take keyboard focus, so the quick menu's shortcuts work
private final class ScreenshotQuickMenuNSPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
}

/// Shows the quick menu for a screenshot in the bottom-right corner of the screen under the
/// pointer, where macOS shows its own screenshot thumbnail.
@MainActor
final class ScreenshotQuickMenuCoordinator {

    private var panel: ScreenshotQuickMenuNSPanel?

    func show(image: CGImage, onAction: @escaping (ScreenshotAction) -> Void) {
        dismiss()

        let width: CGFloat = 300
        let height: CGFloat = 330
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let contentRect = CGRect(x: visible.maxX - width - 16, y: visible.minY + 16, width: width, height: height)

        let newPanel = ScreenshotQuickMenuNSPanel(contentRect: contentRect)

        let visualEffect = NSVisualEffectView(frame: .init(origin: .zero, size: contentRect.size))
        visualEffect.material = .menu
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 12
        visualEffect.layer?.masksToBounds = true

        let hostingView = NSHostingView(rootView: ScreenshotQuickMenuView(image: image) { [weak self] action in
            self?.dismiss()
            onAction(action)
        })
        hostingView.frame = visualEffect.bounds
        hostingView.autoresizingMask = [.width, .height]

        visualEffect.addSubview(hostingView)
        newPanel.contentView = visualEffect

        // A menu bar app is not active on its own; activating it lets the panel take the
        // keyboard, so ⌘C, ⌘S and escape work right away
        NSApp.activate()
        newPanel.makeKeyAndOrderFront(nil)
        panel = newPanel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

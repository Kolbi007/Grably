//
//  CaptureChooserPanel.swift
//  Grably
//

import AppKit
import SwiftUI

/// A floating panel that can take keyboard focus, so return and escape work in the chooser
private final class CaptureChooserNSPanel: NSPanel {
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
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
}

/// Shows the capture chooser in the middle of a screen
@MainActor
final class CaptureChooserCoordinator {

    private var panel: CaptureChooserNSPanel?

    /// - Parameter onChoice: Called with the chosen capture, or nil when cancelled.
    func show(on screen: NSScreen?, onChoice: @escaping (QuickCapture?) -> Void) {
        dismiss()

        let hostingView = NSHostingView(rootView: CaptureChooserView { [weak self] kind in
            self?.dismiss()
            onChoice(kind)
        })
        let size = hostingView.fittingSize
        let screen = screen
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.frame
        let contentRect = CGRect(
            x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
            width: size.width, height: size.height)

        let newPanel = CaptureChooserNSPanel(contentRect: contentRect)

        let visualEffect = NSVisualEffectView(frame: .init(origin: .zero, size: size))
        visualEffect.material = .menu
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 12
        visualEffect.layer?.masksToBounds = true

        hostingView.frame = visualEffect.bounds
        hostingView.autoresizingMask = [.width, .height]
        visualEffect.addSubview(hostingView)
        newPanel.contentView = visualEffect

        // A menu bar app is not active on its own; activating it lets the panel take the
        // keyboard, so return and escape work right away
        NSApp.activate()
        newPanel.makeKeyAndOrderFront(nil)
        panel = newPanel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

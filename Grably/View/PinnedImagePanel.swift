//
//  PinnedImagePanel.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import SwiftUI

/// Keeps screenshots floating above all windows for a minute, as a reference while working.
/// Each can be dragged around and closed early.
@MainActor
final class PinnedImageCoordinator {

    /// How long a pinned image stays before it fades away
    static let lifetime: Duration = .seconds(60)

    private var panels: [NSPanel] = []

    func pin(_ image: CGImage) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }

        // Actual size, unless that is more than half the screen
        let visible = screen.visibleFrame
        var size = CGSize(
            width: Double(image.width) / screen.backingScaleFactor,
            height: Double(image.height) / screen.backingScaleFactor)
        let fit = min(1, visible.width * 0.5 / size.width, visible.height * 0.5 / size.height)
        size = CGSize(width: size.width * fit, height: size.height * fit)

        // Offset each new pin a little so they don't stack exactly on top of each other
        let offset = Double(panels.count % 6) * 24
        let frame = CGRect(
            x: visible.midX - size.width / 2 + offset, y: visible.midY - size.height / 2 - offset,
            width: size.width, height: size.height)

        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: PinnedImageView(image: image) { [weak self, weak panel] in
            guard let panel else { return }
            self?.close(panel)
        })
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        panels.append(panel)

        Task { [weak self, weak panel] in
            try? await Task.sleep(for: Self.lifetime)
            guard let panel else { return }
            self?.close(panel)
        }
    }

    private func close(_ panel: NSPanel) {
        guard panels.contains(panel) else { return }
        panels.removeAll { $0 === panel }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor in panel.orderOut(nil) }
        }
    }
}

private struct PinnedImageView: View {
    let image: CGImage
    let onClose: () -> Void

    @State private var isHovered = false
    @State private var startedAt = Date.now

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.white.opacity(0.35), lineWidth: 1)
            }
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    HStack(spacing: 6) {
                        // Time left before the pin goes away by itself
                        TimelineView(.periodic(from: startedAt, by: 1)) { context in
                            let left = max(0, 60 - Int(context.date.timeIntervalSince(startedAt)))
                            Text("\(left)s")
                                .font(.caption2)
                                .monospacedDigit()
                        }
                        Button("Close", systemImage: "xmark", action: onClose)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.6), in: .capsule)
                    .padding(6)
                }
            }
            .onHover { isHovered = $0 }
            .help("Drag to move. Goes away after a minute.")
    }
}

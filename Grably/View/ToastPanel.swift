//
//  ToastPanel.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import SwiftUI

/// A brief confirmation, such as "Text copied", shown near the bottom of the screen under
/// the pointer and fading out on its own. It never takes focus or clicks.
@MainActor
final class ToastCoordinator {

    struct Toast {
        enum Style {
            case success
            case warning
        }

        let style: Style
        let title: String
        var detail: String?
    }

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ toast: Toast, for duration: Duration = .seconds(2)) {
        hideTask?.cancel()
        panel?.orderOut(nil)

        let hostingView = NSHostingView(rootView: ToastView(toast: toast))
        let size = hostingView.fittingSize

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let frame = CGRect(x: visible.midX - size.width / 2, y: visible.minY + 80, width: size.width, height: size.height)

        let newPanel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.level = .statusBar
        newPanel.ignoresMouseEvents = true
        newPanel.isReleasedWhenClosed = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        newPanel.contentView = hostingView
        newPanel.alphaValue = 0
        newPanel.orderFrontRegardless()
        newPanel.animator().alphaValue = 1
        panel = newPanel

        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let panel = self?.panel else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            self?.panel = nil
        }
    }
}

private struct ToastView: View {
    let toast: ToastCoordinator.Toast

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: toast.style == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(toast.style == .success ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.headline)
                if let detail = toast.detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: 320, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
    }
}

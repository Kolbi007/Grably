//
//  ScrollingCaptureControls.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import SwiftUI

/// What the scrolling capture panel shows, and what the user chose in it
@MainActor
@Observable
final class ScrollingCaptureState {
    enum Result {
        case done
        case cancelled
    }

    /// The height of the image so far, in pixels
    var height = 0
    /// Whether the last frame could not be matched, usually from scrolling too fast
    var isLost = false
    var isFull = false
    var result: Result?
}

/// The panel next to the area during a scrolling capture, with its progress, Done and Cancel
@MainActor
final class ScrollingCaptureControlsCoordinator {

    private var panel: NSPanel?

    /// - Parameter areaRect: The captured area in screen coordinates (bottom-left origin)
    func show(around areaRect: CGRect, on screen: NSScreen, state: ScrollingCaptureState) {
        dismiss()

        let hostingView = NSHostingView(rootView: ScrollingCaptureControlsView(state: state))
        let size = hostingView.fittingSize
        let visible = screen.visibleFrame
        let x = min(max(areaRect.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        // Below the area, else above it: never over it, so it stays out of the image
        let y = areaRect.minY - 16 - size.height >= visible.minY
            ? areaRect.minY - 16 - size.height
            : min(areaRect.maxY + 16, visible.maxY - size.height)

        let panel = NSPanel(
            contentRect: CGRect(origin: CGPoint(x: x, y: y), size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .screenSaver
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hostingView
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct ScrollingCaptureControlsView: View {
    let state: ScrollingCaptureState

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.doc")
                .foregroundStyle(state.isLost ? .orange : .secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(message)
                    .font(.callout)
                Text("\(state.height) px tall")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(minWidth: 190, alignment: .leading)

            Button("Cancel") {
                state.result = .cancelled
            }
            Button("Done") {
                state.result = .done
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: .capsule)
        .fixedSize()
    }

    private var message: String {
        if state.isFull { return "Maximum length reached" }
        if state.isLost { return "Scroll back up a little, then slower" }
        return "Scroll down slowly"
    }
}

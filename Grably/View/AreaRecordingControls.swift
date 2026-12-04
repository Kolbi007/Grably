//
//  AreaRecordingControls.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import SwiftUI

/// A small bar with the elapsed time, pause and stop, attached to the frame of an area
/// that is being recorded. It sits outside the recorded area whenever there is room, and
/// Grably's own windows are left out of recordings regardless.
@MainActor
final class AreaRecordingControlsCoordinator {

    private var panel: NSPanel?

    /// - Parameters:
    ///   - areaRect: The recorded area in screen coordinates (bottom-left origin).
    ///   - screen: The screen the area is on.
    func show(around areaRect: CGRect, on screen: NSScreen, viewModel: RecorderViewModel) {
        dismiss()

        let hostingView = NSHostingView(rootView: AreaRecordingControlsView(viewModel: viewModel))
        let size = hostingView.fittingSize
        let frame = CGRect(origin: origin(for: size, around: areaRect, in: screen.visibleFrame), size: size)

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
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

    /// Below the frame, else above it, else inside its bottom edge
    private func origin(for size: CGSize, around area: CGRect, in visible: CGRect) -> CGPoint {
        // The border is drawn 8 points outside the area
        let gap: CGFloat = 8 + 8
        let x = min(max(area.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)

        if area.minY - gap - size.height >= visible.minY {
            return CGPoint(x: x, y: area.minY - gap - size.height)
        }
        if area.maxY + gap + size.height <= visible.maxY {
            return CGPoint(x: x, y: area.maxY + gap)
        }
        return CGPoint(x: x, y: max(area.minY, visible.minY) + 12)
    }
}

private struct AreaRecordingControlsView: View {
    let viewModel: RecorderViewModel

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(viewModel.isPaused ? .orange : .red)
                .frame(width: 8, height: 8)

            Text(viewModel.isPaused ? "Paused" : viewModel.formattedDuration)
                .font(.callout)
                .monospacedDigit()
                .frame(minWidth: 52, alignment: .leading)

            Divider()
                .frame(height: 16)

            Button(viewModel.isPaused ? "Resume" : "Pause",
                   systemImage: viewModel.isPaused ? "play.fill" : "pause.fill") {
                viewModel.togglePause()
            }
            .labelStyle(.iconOnly)
            .help(viewModel.isPaused ? "Resume" : "Pause")

            Button("Stop", systemImage: "stop.fill") {
                Task {
                    await viewModel.stopRecording()
                }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.red)
            .help("Stop and save")
        }
        .buttonStyle(.plain)
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: .capsule)
        .fixedSize()
    }
}

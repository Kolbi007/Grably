//
//  RecentCapturePreviewView.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import SwiftUI

/// Shows the capture that was just saved in the menu's preview field. Clicking it opens
/// the file; dragging it drops the file into another app, such as a chat or an email.
struct RecentCapturePreviewView: View {
    let preview: CapturePreview
    let fileURL: URL
    let onOpen: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            ZStack {
                if preview.kind == .audio {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.black.opacity(0.75))
                    Image(decorative: preview.image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .padding(18)
                } else {
                    Image(decorative: preview.image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 8))
                }

                if isHovered {
                    Label("Click to open · drag to share", systemImage: preview.kind == .image ? "eye.fill" : "play.fill")
                        .font(.callout)
                        .bold()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: .capsule)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .overlay(alignment: .topLeading) {
                badge("LATEST")
            }
            .overlay(alignment: .bottomTrailing) {
                if let duration = preview.duration {
                    badge(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
                }
            }
            .contentShape(.rect)
            .onDrag {
                NSItemProvider(contentsOf: fileURL) ?? NSItemProvider()
            } preview: {
                Image(decorative: preview.image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 160)
                    .clipShape(.rect(cornerRadius: 6))
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .bold()
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.55), in: .capsule)
            .padding(6)
    }
}

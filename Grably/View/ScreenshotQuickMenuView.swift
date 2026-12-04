//
//  ScreenshotQuickMenuView.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import SwiftUI

/// What to do with a screenshot that was just taken
enum ScreenshotAction {
    case copy
    case save
    case edit
    case copyText
    case pin
    case discard
}

/// The quick menu shown after taking a screenshot: a thumbnail and the actions for it.
/// Nothing is saved or copied until an action is chosen.
struct ScreenshotQuickMenuView: View {
    let image: CGImage
    let onAction: (ScreenshotAction) -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: 160)
                .clipShape(.rect(cornerRadius: 6))
                .shadow(radius: 2)

            Text("\(image.width) × \(image.height)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    actionButton("Copy", systemImage: "doc.on.doc", action: .copy)
                        .keyboardShortcut("c")
                    actionButton("Save", systemImage: "square.and.arrow.down", action: .save)
                        .keyboardShortcut("s")
                }
                HStack(spacing: 6) {
                    actionButton("Edit", systemImage: "pencil.tip.crop.circle", action: .edit)
                        .keyboardShortcut("e")
                    actionButton("Copy Text", systemImage: "text.viewfinder", action: .copyText)
                        .keyboardShortcut("t")
                }
                HStack(spacing: 6) {
                    actionButton("Pin", systemImage: "pin", action: .pin)
                        .keyboardShortcut("p")
                    actionButton("Discard", systemImage: "trash", action: .discard)
                        .keyboardShortcut(.cancelAction)
                }
            }

            Text("⌘C copy · ⌘S save · ⌘E edit · ⌘T text · ⌘P pin · esc discard")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
    }

    private func actionButton(_ title: String, systemImage: String, action: ScreenshotAction) -> some View {
        Button {
            onAction(action)
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
    }
}

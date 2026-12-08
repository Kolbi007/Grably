//
//  CaptureChooserView.swift
//  Grably
//

import SwiftUI

/// Asks what to make of a selected window or screen: a screenshot, a video or a GIF.
/// A screenshot is the default, taken with return.
struct CaptureChooserView: View {
    let onChoice: (QuickCapture?) -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(QuickCapture.allCases, id: \.self) { kind in
                    CaptureChooserButton(kind: kind) { onChoice(kind) }
                }
            }

            Button("Cancel", role: .cancel) { onChoice(nil) }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

private struct CaptureChooserButton: View {
    let kind: QuickCapture
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            VStack(spacing: 6) {
                if let icon = kind.icon {
                    Image(systemName: icon)
                        .font(.title2)
                } else {
                    Text(kind.label)
                        .font(.title3)
                        .fontWeight(.heavy)
                }
                Text(kind.label)
                    .font(.caption)
            }
            .frame(width: 84, height: 64)
        }
        .buttonStyle(.bordered)

        if kind == .screenshot {
            button
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
        } else {
            button
        }
    }
}

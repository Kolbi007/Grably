//
//  RecentFileButton.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import SwiftUI

/// Shows a file that was just saved in Finder. The menu puts it at the top for a short
/// while after a recording, screenshot or compression finishes.
struct RecentFileButton: View {
    let fileURL: URL
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Show in Finder")
                        .font(.callout)
                        .bold()
                    Text(fileURL.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.green.opacity(isHovered ? 0.2 : 0.12), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(fileURL.path(percentEncoded: false))
        .onHover { isHovered = $0 }
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}

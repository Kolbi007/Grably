//
//  BackgroundTaskRow.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import SwiftUI

/// Shows the progress of work that continues after a recording stopped, such as compressing it
struct BackgroundTaskRow: View {
    let title: String
    let fraction: Double
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.callout)
            ProgressView(value: fraction)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

//
//  QuickTargetButtons.swift
//  Grably
//

import SwiftUI

/// Three tiles that start a capture of an area, a window or the screen
struct QuickTargetButtons: View {
    let action: (QuickTarget) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(QuickTarget.allCases, id: \.self) { target in
                QuickTargetTile(target: target) { action(target) }
            }
        }
    }
}

private struct QuickTargetTile: View {
    let target: QuickTarget
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: target.icon)
                    .font(.title3)
                Text(target.label)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(.gray.opacity(isHovered ? 0.3 : 0.15), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

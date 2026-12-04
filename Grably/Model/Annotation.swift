//
//  Annotation.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit

/// A mark drawn on a screenshot in the editor. Positions are in the image's pixels, with
/// the origin at the top left.
struct Annotation {
    enum Kind {
        case arrow(from: CGPoint, to: CGPoint)
        case rectangle(CGRect)
        case highlight(CGRect)
        /// Pixelated so the content can't be read
        case redact(CGRect)
        case text(at: CGPoint, String)
    }

    var kind: Kind
    var color: AnnotationColor
}

/// The editor's drawing tools
enum AnnotationTool: String, CaseIterable, Identifiable {
    case arrow, rectangle, highlight, text, redact

    var id: String { rawValue }

    var label: String {
        switch self {
        case .arrow: "Arrow"
        case .rectangle: "Box"
        case .highlight: "Highlight"
        case .text: "Text"
        case .redact: "Redact"
        }
    }

    var systemImage: String {
        switch self {
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .highlight: "highlighter"
        case .text: "textformat"
        case .redact: "eye.slash"
        }
    }
}

enum AnnotationColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, black, white

    var id: String { rawValue }

    var nsColor: NSColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemBlue
        case .black: .black
        case .white: .white
        }
    }
}

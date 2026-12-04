//
//  ImageEditorModel.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit

/// The state of the screenshot editor: the marks made so far and the image with them drawn in
@MainActor
@Observable
final class ImageEditorModel {

    let base: CGImage
    private(set) var annotations: [Annotation] = []
    /// The screenshot with every annotation drawn in, at full resolution
    private(set) var rendered: CGImage

    var tool: AnnotationTool = .arrow
    var color: AnnotationColor = .red

    /// Where a text annotation is being typed, in image pixels
    var pendingTextPoint: CGPoint?
    var pendingText = ""

    var imageSize: CGSize { CGSize(width: base.width, height: base.height) }
    var canUndo: Bool { !annotations.isEmpty }

    init(image: CGImage) {
        base = image
        rendered = image
    }

    func add(_ kind: Annotation.Kind) {
        annotations.append(Annotation(kind: kind, color: color))
        render()
    }

    func undo() {
        guard canUndo else { return }
        annotations.removeLast()
        render()
    }

    /// Adds the text being typed, if any, and stops typing
    func commitText() {
        defer {
            pendingTextPoint = nil
            pendingText = ""
        }
        guard let point = pendingTextPoint, !pendingText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        add(.text(at: point, pendingText))
    }

    /// The mark a drag from `start` to `end` makes with the current tool, or nil if it is too small
    func annotationKind(from start: CGPoint, to end: CGPoint) -> Annotation.Kind? {
        let rect = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(end.x - start.x), height: abs(end.y - start.y))
        let minimum = AnnotationRenderer.lineWidth(for: imageSize) * 2

        switch tool {
        case .arrow:
            return hypot(end.x - start.x, end.y - start.y) >= minimum * 2 ? .arrow(from: start, to: end) : nil
        case .rectangle:
            return rect.width >= minimum && rect.height >= minimum ? .rectangle(rect) : nil
        case .highlight:
            return rect.width >= minimum && rect.height >= minimum ? .highlight(rect) : nil
        case .redact:
            return rect.width >= minimum && rect.height >= minimum ? .redact(rect) : nil
        case .text:
            return nil
        }
    }

    private func render() {
        rendered = AnnotationRenderer.render(base, annotations: annotations) ?? base
    }
}

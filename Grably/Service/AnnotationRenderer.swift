//
//  AnnotationRenderer.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import CoreImage

/// Draws annotations onto a screenshot at its full resolution
enum AnnotationRenderer {

    private static let ciContext = CIContext()

    /// The line width for an image, so marks look the same on small and large screenshots
    static func lineWidth(for imageSize: CGSize) -> Double {
        max(3, max(imageSize.width, imageSize.height) / 400)
    }

    static func fontSize(for imageSize: CGSize) -> Double {
        lineWidth(for: imageSize) * 9
    }

    static func render(_ base: CGImage, annotations: [Annotation]) -> CGImage? {
        let size = CGSize(width: base.width, height: base.height)
        guard let context = CGContext(
            data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: base.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // Flipped, so annotations can use the top-left origin they are stored in
        let graphics = NSGraphicsContext(cgContext: context, flipped: true)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        defer { NSGraphicsContext.restoreGraphicsState() }

        draw(base, in: CGRect(origin: .zero, size: size))
        for annotation in annotations {
            draw(annotation, on: base, imageSize: size)
        }
        return context.makeImage()
    }

    private static func draw(_ image: CGImage, in rect: CGRect) {
        NSImage(cgImage: image, size: rect.size)
            .draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private static func draw(_ annotation: Annotation, on base: CGImage, imageSize: CGSize) {
        let lineWidth = lineWidth(for: imageSize)
        let color = annotation.color.nsColor

        switch annotation.kind {
        case let .arrow(from, to):
            arrowPath(from: from, to: to, lineWidth: lineWidth).forEach { path in
                color.set()
                path.fill()
                path.stroke()
            }

        case let .rectangle(rect):
            let path = NSBezierPath(roundedRect: rect, xRadius: lineWidth, yRadius: lineWidth)
            path.lineWidth = lineWidth
            color.setStroke()
            path.stroke()

        case let .highlight(rect):
            // Plain translucent color: a multiply blend vanishes on dark backgrounds
            color.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: rect, xRadius: lineWidth, yRadius: lineWidth).fill()

        case let .redact(rect):
            if let pixelated = pixelate(base, rect: rect.intersection(CGRect(origin: .zero, size: imageSize))) {
                draw(pixelated, in: rect.intersection(CGRect(origin: .zero, size: imageSize)))
            }

        case let .text(point, string):
            NSAttributedString(string: string, attributes: textAttributes(color: annotation.color, imageSize: imageSize))
                .draw(at: point)
        }
    }

    static func textAttributes(color: AnnotationColor, imageSize: CGSize) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: fontSize(for: imageSize), weight: .bold),
            .foregroundColor: color.nsColor,
            // An outline in the opposite tone keeps text readable on any background
            .strokeColor: color == .white || color == .yellow ? NSColor.black : NSColor.white,
            .strokeWidth: -2.5
        ]
    }

    /// The shaft and the head of an arrow, which is filled
    static func arrowPath(from start: CGPoint, to end: CGPoint, lineWidth: Double) -> [NSBezierPath] {
        let angle = Double(atan2(end.y - start.y, end.x - start.x))
        let headLength = lineWidth * 6
        let spread = 0.45
        let left = CGPoint(x: end.x - headLength * cos(angle - spread), y: end.y - headLength * sin(angle - spread))
        let right = CGPoint(x: end.x - headLength * cos(angle + spread), y: end.y - headLength * sin(angle + spread))
        let shaftEnd = CGPoint(x: end.x - headLength * 0.7 * cos(angle), y: end.y - headLength * 0.7 * sin(angle))

        let shaft = NSBezierPath()
        shaft.move(to: start)
        shaft.line(to: shaftEnd)
        shaft.lineWidth = lineWidth
        shaft.lineCapStyle = .round

        let head = NSBezierPath()
        head.move(to: end)
        head.line(to: left)
        head.line(to: right)
        head.close()
        head.lineWidth = lineWidth * 0.5
        head.lineJoinStyle = .round
        return [shaft, head]
    }

    /// The area of the original image in large blocks, too coarse to read text from
    private static func pixelate(_ image: CGImage, rect: CGRect) -> CGImage? {
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        // Core Image counts from the bottom left
        let ciRect = CGRect(x: rect.minX, y: Double(image.height) - rect.maxY, width: rect.width, height: rect.height)
        // About two blocks per line of text, so few that the text can't be reconstructed
        let block = max(20, min(rect.width, rect.height) / 2)
        let output = CIImage(cgImage: image)
            .clampedToExtent()
            .applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: block,
                kCIInputCenterKey: CIVector(x: ciRect.minX, y: ciRect.minY)
            ])
            .cropped(to: ciRect)
        return ciContext.createCGImage(output, from: ciRect)
    }
}

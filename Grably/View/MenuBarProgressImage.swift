//
//  MenuBarProgressImage.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit

/// The menu bar icon, drawn like the app icon: viewfinder corners around a dot. While a
/// recording is converted or compressed, the gaps between the corners fill in as progress,
/// and once it is saved the dot briefly turns into a green checkmark.
enum MenuBarProgressImage {

    private static let size = NSSize(width: 18, height: 18)
    private static let lineWidth = 1.8
    private static let cornerRadius = 3.5
    /// How far each corner reaches along its sides, measured from the frame's edge
    private static let armLength = 5.5

    /// The frame the corners sit on
    private static func frameRect(in rect: NSRect) -> NSRect {
        rect.insetBy(dx: 1.5, dy: 1.5)
    }

    private static func dotRadius(in frame: NSRect) -> Double {
        frame.width * 0.2
    }

    /// The four viewfinder corners
    private static func corners(in frame: NSRect) -> NSBezierPath {
        let path = NSBezierPath()
        let r = cornerRadius, arm = armLength
        // Each corner: arm end on one side, around the rounded corner, arm end on the other
        path.move(to: NSPoint(x: frame.minX, y: frame.maxY - arm))
        path.appendArc(from: NSPoint(x: frame.minX, y: frame.maxY), to: NSPoint(x: frame.minX + arm, y: frame.maxY), radius: r)
        path.line(to: NSPoint(x: frame.minX + arm, y: frame.maxY))

        path.move(to: NSPoint(x: frame.maxX - arm, y: frame.maxY))
        path.appendArc(from: NSPoint(x: frame.maxX, y: frame.maxY), to: NSPoint(x: frame.maxX, y: frame.maxY - arm), radius: r)
        path.line(to: NSPoint(x: frame.maxX, y: frame.maxY - arm))

        path.move(to: NSPoint(x: frame.maxX, y: frame.minY + arm))
        path.appendArc(from: NSPoint(x: frame.maxX, y: frame.minY), to: NSPoint(x: frame.maxX - arm, y: frame.minY), radius: r)
        path.line(to: NSPoint(x: frame.maxX - arm, y: frame.minY))

        path.move(to: NSPoint(x: frame.minX + arm, y: frame.minY))
        path.appendArc(from: NSPoint(x: frame.minX, y: frame.minY), to: NSPoint(x: frame.minX, y: frame.minY + arm), radius: r)
        path.line(to: NSPoint(x: frame.minX, y: frame.minY + arm))

        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    /// The whole frame as one rounded rectangle, starting at the top middle and running
    /// clockwise, so a dash of the right length draws the first part of it.
    private static func perimeter(in frame: NSRect) -> (path: NSBezierPath, length: Double) {
        let r = cornerRadius
        let path = NSBezierPath()
        path.move(to: NSPoint(x: frame.midX, y: frame.maxY))
        path.appendArc(from: NSPoint(x: frame.maxX, y: frame.maxY), to: NSPoint(x: frame.maxX, y: frame.midY), radius: r)
        path.appendArc(from: NSPoint(x: frame.maxX, y: frame.minY), to: NSPoint(x: frame.midX, y: frame.minY), radius: r)
        path.appendArc(from: NSPoint(x: frame.minX, y: frame.minY), to: NSPoint(x: frame.minX, y: frame.midY), radius: r)
        path.appendArc(from: NSPoint(x: frame.minX, y: frame.maxY), to: NSPoint(x: frame.midX, y: frame.maxY), radius: r)
        path.line(to: NSPoint(x: frame.midX, y: frame.maxY))
        let length = 2 * (frame.width + frame.height) - 8 * r + 2 * .pi * r
        return (path, length)
    }

    private static func fillDot(in frame: NSRect, radius: Double) {
        NSBezierPath(ovalIn: NSRect(
            x: frame.midX - radius, y: frame.midY - radius, width: radius * 2, height: radius * 2)).fill()
    }

    /// The icon when nothing is going on
    static func idle() -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let frame = frameRect(in: rect)
            NSColor.black.set()
            corners(in: frame).stroke()
            fillDot(in: frame, radius: dotRadius(in: frame))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Grably"
        return image
    }

    /// A frame of the shutter animation shown when a screenshot is taken: the dot grows until
    /// it fills the frame, like a shutter closing, and shrinks back.
    /// - Parameter closure: 0 is the normal dot, 1 is fully closed.
    static func shutter(closure: Double) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let frame = frameRect(in: rect)
            NSColor.black.set()
            corners(in: frame).stroke()

            let open = dotRadius(in: frame), closed = frame.width / 2 - 1.5
            fillDot(in: frame, radius: open + (closed - open) * min(max(closure, 0), 1))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Screenshot taken"
        return image
    }

    /// Progress: the corners stay faint as the track, and the frame is drawn over them
    /// clockwise from the top as the work gets done, closing into a full frame at 100%.
    static func make(fraction: Double) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let frame = frameRect(in: rect)

            // Faint corners as the track, so the icon keeps its shape at 0%
            NSColor.black.withAlphaComponent(0.3).setStroke()
            corners(in: frame).stroke()

            let (path, length) = perimeter(in: frame)
            let done = length * min(max(fraction, 0.02), 1)
            path.setLineDash([done, length], count: 2, phase: 0)
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            NSColor.black.setStroke()
            path.stroke()

            NSColor.black.setFill()
            fillDot(in: frame, radius: dotRadius(in: frame))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Converting recording, \(Int(fraction * 100)) percent"
        return image
    }

    // MARK: - Completion Animation

    /// The length of the completion animation, from the dot turning into a checkmark to the
    /// dot coming back.
    static let completionDuration: TimeInterval = 2.95

    /// A frame of the completion animation, at `time` seconds into it.
    ///
    /// 1. In: the dot shrinks away while the green checkmark draws itself in.
    /// 2. Highlight: the corners glow green and a soft green fill fades out behind the check.
    /// 3. Hold: the green checkmark rests in the frame.
    /// 4. Out: the check fades and shrinks while the dot grows back.
    ///
    /// Not a template image, since the checkmark is green. The corners use `labelColor`, which
    /// resolves when the menu bar draws the image, so it still follows light and dark menu bars.
    static func completion(at time: TimeInterval) -> NSImage {
        let inEnd = 0.35, highlightEnd = 0.9, holdEnd = 2.5

        let drawIn = ease(time / inEnd)
        let highlight = time < inEnd || time > highlightEnd
            ? 0 : sin(.pi * (time - inEnd) / (highlightEnd - inEnd))
        let out = ease((time - holdEnd) / (completionDuration - holdEnd))

        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let ringRect = frameRect(in: rect)
            let center = NSPoint(x: ringRect.midX, y: ringRect.midY)

            // Soft green fill behind the check, only during the highlight
            if highlight > 0 {
                NSColor.systemGreen.withAlphaComponent(0.28 * highlight).setFill()
                NSBezierPath(roundedRect: ringRect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            }

            // The corners, blending to green at the peak of the highlight
            let frameCorners = corners(in: ringRect)
            frameCorners.lineWidth = lineWidth + 0.6 * highlight
            (NSColor.labelColor.blended(withFraction: highlight, of: .systemGreen) ?? .labelColor).setStroke()
            frameCorners.stroke()

            // The dot: shrinks away on the way in, grows back on the way out
            let dotScale = time < holdEnd ? 1 - drawIn : out
            if dotScale > 0 {
                NSColor.labelColor.setFill()
                fillDot(in: ringRect, radius: dotRadius(in: ringRect) * dotScale)
            }

            // The checkmark: drawn in stroke by stroke, then faded and shrunk on the way out
            let checkAlpha = 1 - out
            if drawIn > 0, checkAlpha > 0 {
                let scale = 1 - 0.35 * out
                func point(_ x: Double, _ y: Double) -> NSPoint {
                    NSPoint(
                        x: center.x + (ringRect.minX + ringRect.width * x - center.x) * scale,
                        y: center.y + (ringRect.minY + ringRect.height * y - center.y) * scale)
                }
                let start = point(0.28, 0.52), corner = point(0.44, 0.34), end = point(0.73, 0.68)
                let check = partialPath([start, corner, end], fraction: drawIn)
                check.lineWidth = 2.2
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                NSColor.systemGreen.withAlphaComponent(checkAlpha).setStroke()
                check.stroke()
            }
            return true
        }
        image.accessibilityDescription = "Done"
        return image
    }

    /// Ease in and out over 0...1, clamping anything outside it.
    private static func ease(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The first `fraction` of the polyline through `points`, by length.
    private static func partialPath(_ points: [NSPoint], fraction: Double) -> NSBezierPath {
        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var remaining = lengths.reduce(0, +) * min(max(fraction, 0), 1)

        let path = NSBezierPath()
        path.move(to: points[0])
        for (index, length) in lengths.enumerated() {
            let from = points[index], to = points[index + 1]
            if remaining >= length {
                path.line(to: to)
                remaining -= length
            } else {
                let t = length > 0 ? remaining / length : 0
                path.line(to: NSPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
                break
            }
        }
        return path
    }
}

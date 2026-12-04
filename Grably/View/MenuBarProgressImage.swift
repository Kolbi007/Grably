//
//  MenuBarProgressImage.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit

/// The menu bar icon while a recording is being converted or compressed: the record icon's
/// dot, with its circle turned into a progress ring. Once the recording is saved, the dot
/// briefly turns into a green checkmark.
enum MenuBarProgressImage {

    /// A frame of the shutter animation shown when a screenshot is taken: the dot grows until
    /// it fills the ring, like a shutter closing, and shrinks back.
    /// - Parameter closure: 0 is the normal dot, 1 is fully closed.
    static func shutter(closure: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let ringRect = rect.insetBy(dx: 1.5, dy: 1.5)
            let center = NSPoint(x: ringRect.midX, y: ringRect.midY)

            let ring = NSBezierPath(ovalIn: ringRect)
            ring.lineWidth = 1.8
            NSColor.black.setStroke()
            ring.stroke()

            let openRadius = ringRect.width * 0.27
            let closedRadius = ringRect.width / 2
            let radius = openRadius + (closedRadius - openRadius) * min(max(closure, 0), 1)
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(
                x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Screenshot taken"
        return image
    }

    /// The progress ring: a faint full circle as the track, the done part drawn over it, and
    /// the record dot in the middle.
    static func make(fraction: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let lineWidth = 1.8
            let ringRect = rect.insetBy(dx: 1.5, dy: 1.5)
            let center = NSPoint(x: ringRect.midX, y: ringRect.midY)

            // Faint full circle as the track, so the icon keeps its shape at 0%
            let track = NSBezierPath(ovalIn: ringRect)
            track.lineWidth = lineWidth
            NSColor.black.withAlphaComponent(0.25).setStroke()
            track.stroke()

            let arc = NSBezierPath()
            arc.appendArc(
                withCenter: center, radius: ringRect.width / 2,
                startAngle: 90, endAngle: 90 - 360 * min(max(fraction, 0.02), 1), clockwise: true)
            arc.lineWidth = lineWidth
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()

            // The record dot
            let dotRadius = ringRect.width * 0.27
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(
                x: center.x - dotRadius, y: center.y - dotRadius,
                width: dotRadius * 2, height: dotRadius * 2)).fill()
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
    /// 2. Highlight: the ring glows green and a soft green fill fades out behind the check.
    /// 3. Hold: the green checkmark rests in the ring.
    /// 4. Out: the check fades and shrinks while the dot grows back.
    ///
    /// Not a template image, since the checkmark is green. The ring uses `labelColor`, which
    /// resolves when the menu bar draws the image, so it still follows light and dark menu bars.
    static func completion(at time: TimeInterval) -> NSImage {
        let inEnd = 0.35, highlightEnd = 0.9, holdEnd = 2.5

        let drawIn = ease(time / inEnd)
        let highlight = time < inEnd || time > highlightEnd
            ? 0 : sin(.pi * (time - inEnd) / (highlightEnd - inEnd))
        let out = ease((time - holdEnd) / (completionDuration - holdEnd))

        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let ringRect = rect.insetBy(dx: 1.5, dy: 1.5)
            let center = NSPoint(x: ringRect.midX, y: ringRect.midY)

            // Soft green fill behind the check, only during the highlight
            if highlight > 0 {
                NSColor.systemGreen.withAlphaComponent(0.28 * highlight).setFill()
                NSBezierPath(ovalIn: ringRect).fill()
            }

            // The ring, blending to green at the peak of the highlight
            let ring = NSBezierPath(ovalIn: ringRect)
            ring.lineWidth = 1.8 + 0.6 * highlight
            (NSColor.labelColor.blended(withFraction: highlight, of: .systemGreen) ?? .labelColor).setStroke()
            ring.stroke()

            // The dot: shrinks away on the way in, grows back on the way out
            let dotScale = time < holdEnd ? 1 - drawIn : out
            if dotScale > 0 {
                let radius = ringRect.width * 0.27 * dotScale
                NSColor.labelColor.setFill()
                NSBezierPath(ovalIn: NSRect(
                    x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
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

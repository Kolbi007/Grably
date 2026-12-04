//
//  ScrollStitcher.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import CoreGraphics

/// Builds one tall image from screenshots of the same area taken while its content scrolls.
///
/// Each new frame is compared with the last one to find how far the content moved, and only
/// the rows that scrolled into view are added. Rows are compared by their median difference,
/// so a header that stays put while the page scrolls doesn't throw the match off.
nonisolated struct ScrollStitcher {

    enum Outcome: Equatable {
        /// The first frame, kept whole
        case started
        /// The content moved by this many rows, which were added
        case added(Int)
        /// Nothing moved since the last frame
        case unchanged
        /// No match was found, most likely because the content scrolled too far at once
        case lost
        /// The image reached its maximum height
        case full
    }

    /// The tallest image built, in pixels
    static let maximumHeight = 40_000

    private var pieces: [CGImage] = []
    private var previous: GrayFrame?
    private(set) var height = 0

    mutating func add(_ image: CGImage) -> Outcome {
        guard let frame = GrayFrame(image) else { return .lost }

        guard let previous else {
            pieces = [image]
            height = image.height
            self.previous = frame
            return .started
        }
        guard frame.width == previous.width, frame.height == previous.height else { return .lost }
        guard height < Self.maximumHeight else { return .full }

        switch Self.offset(from: previous, to: frame) {
        case .none:
            return .lost
        case 0:
            return .unchanged
        case let shift?:
            // The rows that scrolled into view, at the bottom of the new frame
            let rows = min(shift, Self.maximumHeight - height)
            guard let piece = image.cropping(to: CGRect(x: 0, y: image.height - rows, width: image.width, height: rows)) else {
                return .lost
            }
            pieces.append(piece)
            height += rows
            self.previous = frame
            return .added(rows)
        }
    }

    /// The stitched image, or nil before the first frame
    func image() -> CGImage? {
        guard let first = pieces.first,
              let context = CGContext(
                data: nil, width: first.width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: first.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // Core Graphics counts from the bottom, so the first piece goes at the top
        var top = 0
        for piece in pieces {
            context.draw(piece, in: CGRect(x: 0, y: height - top - piece.height, width: piece.width, height: piece.height))
            top += piece.height
        }
        return context.makeImage()
    }

    // MARK: - Matching

    /// How many rows the content moved up from `old` to `new`, 0 if it did not move, or nil
    /// if no shift matches.
    private static func offset(from old: GrayFrame, to new: GrayFrame) -> Int? {
        let height = new.height
        let rowsToCompare = new.contentRows
        // Blank frames can't be matched: every shift fits them equally well
        guard rowsToCompare.count >= 8 else { return 0 }

        if difference(old, new, shift: 0, rows: rowsToCompare) < 2 {
            return 0
        }

        let minimumOverlap = max(24, height / 8)
        var best: (shift: Int, error: Double)?
        for shift in 1...(height - minimumOverlap) {
            // Rows of the new frame that were already in the old one, `shift` rows lower
            let rows = rowsToCompare.filter { $0 < height - shift }
            guard rows.count >= 6 else { continue }
            let error = difference(old, new, shift: shift, rows: rows)
            if error < best?.error ?? .infinity {
                best = (shift, error)
            }
        }
        guard let best, best.error < 6 else { return nil }
        return best.shift
    }

    /// The median, over `rows`, of how much row r of `new` differs from row r + shift of `old`
    private static func difference(_ old: GrayFrame, _ new: GrayFrame, shift: Int, rows: [Int]) -> Double {
        var errors = rows.map { row in
            let a = old.samples[row + shift], b = new.samples[row]
            var total = 0
            for column in a.indices {
                total += abs(Int(a[column]) - Int(b[column]))
            }
            return Double(total) / Double(a.count)
        }
        errors.sort()
        return errors[errors.count / 2]
    }
}

/// A frame reduced to brightness at a fixed set of columns, for quick comparison
private nonisolated struct GrayFrame {
    let width: Int
    let height: Int
    /// For every row, the brightness at the sampled columns
    let samples: [[UInt8]]
    /// Up to 80 rows that are not a single flat color, spread over the frame
    let contentRows: [Int]

    init?(_ image: CGImage) {
        // Locals, since closures can't use the properties before they are all set
        let width = image.width, height = image.height
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height)

        // Leave out the edges, where scroll bars and window borders sit
        let columnCount = 64
        let columns = (0..<columnCount).map { width * 5 / 100 + $0 * (width * 87 / 100) / columnCount }
        // The bitmap's first row is the top of the image
        let samples = (0..<height).map { row in
            columns.map { pixels[row * width + $0] }
        }

        let varied = (0..<height).filter { row in
            let values = samples[row]
            return (values.max() ?? 0) - (values.min() ?? 0) > 24
        }
        let step = max(1, varied.count / 80)
        self.width = width
        self.height = height
        self.samples = samples
        contentRows = stride(from: 0, to: varied.count, by: step).map { varied[$0] }
    }
}

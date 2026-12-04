//
//  ProgressReporter.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import CoreMedia

/// Turns media timestamps into a fraction done, reporting only when it moved noticeably so a
/// long file does not flood the main actor with updates.
nonisolated struct ProgressReporter {
    private let duration: Double
    private let report: @Sendable (Double) -> Void
    private var lastReported = -1.0

    init(duration: Double, report: @escaping @Sendable (Double) -> Void) {
        self.duration = duration
        self.report = report
    }

    mutating func update(at time: CMTime) {
        guard duration > 0, time.isNumeric else { return }
        let fraction = min(max(time.seconds / duration, 0), 1)
        guard fraction - lastReported >= 0.005 else { return }
        lastReported = fraction
        report(fraction)
    }
}

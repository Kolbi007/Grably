//
//  BackgroundTaskIndicator.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import Foundation

/// Tracks work that continues after a recording has stopped, such as converting or
/// compressing it. While it runs, the app's menu bar icon turns its circle into a progress
/// ring (see ``MenuBarProgressImage``), and hovering the icon shows the task, the file, the
/// progress and the estimated time left.
@MainActor
@Observable
final class BackgroundTaskIndicator {

    struct Activity {
        let title: String
        let fileName: String
        var fraction: Double = 0
        var pass = 1
        var passStartedAt = Date()
    }

    private(set) var activity: Activity?

    /// What just finished, such as "Saved: …", while the icon plays its checkmark animation
    private(set) var completionMessage: String?

    /// Seconds into the checkmark animation while it plays, see
    /// ``MenuBarProgressImage/completion(at:)``
    private(set) var completionTime: TimeInterval?

    @ObservationIgnored private var completionTask: Task<Void, Never>?

    /// A file just saved, which clicking the icon reveals in Finder until the deadline
    @ObservationIgnored private var recentFile: (url: URL, until: Date)?

    /// How long after saving a click on the icon shows the file instead of opening the menu
    private static let revealWindow: TimeInterval = 5

    /// The file saved in the last half minute, which the menu offers to show in Finder
    private(set) var recentlySavedFile: URL?

    /// A picture of ``recentlySavedFile`` for the menu's preview field, once generated
    private(set) var recentPreview: CapturePreview?

    @ObservationIgnored private var recentlySavedTask: Task<Void, Never>?

    /// How far the icon's shutter is closed while the screenshot animation plays, else nil
    private(set) var shutterClosure: Double?

    @ObservationIgnored private var shutterTask: Task<Void, Never>?

    // MARK: - Lifecycle

    func begin(_ title: String, fileName: String) {
        clearCompletion()
        activity = Activity(title: title, fileName: fileName)
        refreshToolTip()
    }

    /// - Parameters:
    ///   - fraction: The fraction done of the current pass.
    ///   - pass: The pass number. A new pass restarts the progress and the time estimate.
    func update(fraction: Double, pass: Int = 1) {
        guard var activity else { return }
        if pass != activity.pass {
            activity.pass = pass
            activity.passStartedAt = Date()
        }
        activity.fraction = fraction
        self.activity = activity
        refreshToolTip()
    }

    func end() {
        activity = nil
        refreshToolTip()
    }

    /// Briefly shows a green checkmark in the icon, for example for a saved file whether or
    /// not it had to be converted or compressed first.
    /// - Parameters:
    ///   - message: Shown when hovering the icon, such as "Saved: name.mov".
    ///   - fileURL: The saved file. For a few seconds, clicking the icon shows it in Finder.
    func complete(_ message: String, fileURL: URL? = nil) {
        completionTask?.cancel()
        completionMessage = fileURL == nil ? message : "\(message)\nClick to show in Finder"
        if let fileURL {
            recentFile = (fileURL, Date().addingTimeInterval(Self.revealWindow))
            offerRecentlySaved(fileURL)
        }
        refreshToolTip()

        // Steps the animation at about 30 frames per second; it lasts under three seconds
        completionTask = Task { [weak self] in
            let start = ContinuousClock.now
            while !Task.isCancelled {
                let elapsed = (ContinuousClock.now - start) / .seconds(1)
                guard elapsed < MenuBarProgressImage.completionDuration else { break }
                self?.completionTime = elapsed
                try? await Task.sleep(for: .milliseconds(33))
            }
            guard !Task.isCancelled else { return }
            self?.clearCompletion()
        }
    }

    /// Plays a quick shutter in the icon: the dot closes over the ring and opens again.
    func snap() {
        shutterTask?.cancel()
        shutterTask = Task { [weak self] in
            for closure in [0.5, 1, 1, 0.6, 0.25] {
                self?.shutterClosure = closure
                try? await Task.sleep(for: .milliseconds(55))
                guard !Task.isCancelled else { return }
            }
            self?.shutterClosure = nil
        }
    }

    /// Keeps the file on offer in the menu for 30 seconds
    private func offerRecentlySaved(_ url: URL) {
        recentlySavedTask?.cancel()
        recentlySavedFile = url
        recentPreview = nil
        recentlySavedTask = Task { [weak self] in
            let preview = await CapturePreviewGenerator.preview(for: url)
            guard !Task.isCancelled else { return }
            self?.recentPreview = preview

            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.recentlySavedFile = nil
            self?.recentPreview = nil
        }
    }

    /// Reveals the file saved in the last few seconds in Finder, if there is one.
    /// - Returns: Whether a file was revealed, in which case the click should do nothing else.
    func revealRecentFile() -> Bool {
        guard let recentFile, Date() < recentFile.until else { return false }
        self.recentFile = nil
        NSWorkspace.shared.activateFileViewerSelecting([recentFile.url])
        return true
    }

    private func clearCompletion() {
        completionTask?.cancel()
        completionTask = nil
        guard completionMessage != nil else { return }
        completionMessage = nil
        completionTime = nil
        refreshToolTip()
    }

    // MARK: - Presentation

    /// The estimated seconds left in the current pass, once there is enough progress to tell.
    var secondsRemaining: TimeInterval? {
        guard let activity, activity.fraction >= 0.03 else { return nil }
        let elapsed = Date().timeIntervalSince(activity.passStartedAt)
        return elapsed / activity.fraction * (1 - activity.fraction)
    }

    /// For example "42% · about 35 s left", with the pass number from the second pass on.
    var progressText: String {
        guard let activity else { return "" }
        var parts = [activity.fraction.formatted(.percent.precision(.fractionLength(0)))]
        if activity.pass > 1 {
            parts.append("pass \(activity.pass)")
        }
        if let secondsRemaining {
            parts.append("about \(Self.format(secondsRemaining)) left")
        } else {
            parts.append("estimating time left…")
        }
        return parts.joined(separator: " · ")
    }

    private static func format(_ seconds: TimeInterval) -> String {
        let rounded = Int(seconds.rounded(.up))
        if rounded < 60 {
            return "\(max(rounded, 1)) s"
        }
        return "\(rounded / 60) min \(rounded % 60) s"
    }

    /// Puts the progress on the app's menu bar icon as a tooltip, or clears it.
    ///
    /// SwiftUI's `MenuBarExtra` offers no tooltip, so the status bar buttons are looked up
    /// directly. This covers both the comfortable and the compact layout's icon.
    private func refreshToolTip() {
        let toolTip = activity.map { "\($0.title)\n\($0.fileName)\n\(progressText)" }
            ?? completionMessage
        for window in NSApp.windows where window.className.contains("NSStatusBarWindow") {
            guard let contentView = window.contentView else { continue }
            for button in Self.buttons(in: contentView) {
                button.toolTip = toolTip
            }
        }
    }

    private static func buttons(in view: NSView) -> [NSButton] {
        if let button = view as? NSButton {
            return [button]
        }
        return view.subviews.flatMap(buttons(in:))
    }
}

//
//  ScreenshotService.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Takes still images of the selected content: a display, window, application or area.
///
/// Uses the same content filters as recording, so whatever can be recorded can also be
/// captured as a screenshot. Images are always taken at native (Retina) resolution.
@MainActor
final class ScreenshotService {

    private let contentFilterService = ContentFilterService()

    /// Captures the content and saves it as a PNG.
    /// - Parameters:
    ///   - filter: The content to capture.
    ///   - sourceRect: The area to crop to, for area selections (display points, top-left origin).
    ///   - url: Where to save the PNG.
    ///   - settings: Cursor, wallpaper, menu bar and dock visibility.
    /// - Returns: The captured image.
    @discardableResult
    func capture(
        _ filter: SCContentFilter,
        sourceRect: CGRect?,
        to url: URL,
        settings: SettingsStore
    ) async throws -> CGImage {
        let image = try await captureImage(filter, sourceRect: sourceRect, settings: settings)
        try save(image, to: url)
        return image
    }

    /// Captures the content as an image, without saving it.
    func captureImage(
        _ filter: SCContentFilter,
        sourceRect: CGRect?,
        settings: SettingsStore
    ) async throws -> CGImage {
        let filtered = try await contentFilterService.applySettings(to: filter, settings: settings)
        let size = CaptureSizeCalculator.videoSize(for: filter, sourceRect: sourceRect, useNativeResolution: true)

        let configuration = SCStreamConfiguration()
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.showsCursor = settings.screenshotShowsCursor
        configuration.ignoreShadowsSingleWindow = !settings.showWindowShadows
        configuration.ignoreShadowsDisplay = !settings.showWindowShadows
        configuration.captureResolution = .best
        if CaptureFilterStyle(filtered) == .window {
            configuration.scalesToFit = true
        }
        if let sourceRect {
            configuration.sourceRect = sourceRect
        }

        return try await SCScreenshotManager.captureImage(contentFilter: filtered, configuration: configuration)
    }

    func save(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else {
            throw ScreenshotError.saveFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ScreenshotError.saveFailed
        }
    }
}

enum ScreenshotError: LocalizedError {
    case saveFailed

    var errorDescription: String? {
        "The screenshot could not be saved."
    }
}

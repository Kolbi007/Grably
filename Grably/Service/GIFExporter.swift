//
//  GIFExporter.swift
//  Grably
//

import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Turns a recorded video into a looping animated GIF
enum GIFExporter {
    static let framesPerSecond = 12.0
    /// Longest side of the GIF in pixels; larger frames are scaled down to keep the file small
    static let maxDimension: CGFloat = 960

    static func export(
        from videoURL: URL,
        to gifURL: URL,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: videoURL)
        let duration = try await asset.load(.duration).seconds
        let frameCount = max(1, Int(duration * framesPerSecond))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        guard let destination = CGImageDestinationCreateWithURL(
            gifURL as CFURL, UTType.gif.identifier as CFString, frameCount, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        let frameProperties = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / framesPerSecond],
        ] as CFDictionary

        for index in 0..<frameCount {
            let time = CMTime(seconds: Double(index) / framesPerSecond, preferredTimescale: 600)
            let image = try await generator.image(at: time).image
            CGImageDestinationAddImage(destination, image, frameProperties)
            await progress(Double(index + 1) / Double(frameCount))
        }

        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

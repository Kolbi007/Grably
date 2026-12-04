//
//  CapturePreviewGenerator.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// A picture of a saved capture for the menu: the screenshot itself, a frame of a video,
/// or the waveform of an audio recording.
struct CapturePreview: Sendable {
    enum Kind: Sendable {
        case image
        case video
        case audio
    }

    let kind: Kind
    let image: CGImage
    /// The length of a video or audio recording
    var duration: TimeInterval?
}

nonisolated enum CapturePreviewGenerator {

    /// The longest side of a preview, in pixels. The menu shows it at about 300 points.
    private static let maximumSize = 800

    @concurrent
    static func preview(for url: URL) async -> CapturePreview? {
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
            return imagePreview(for: url)
        }

        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds else { return nil }

        if let videoTracks = try? await asset.loadTracks(withMediaType: .video), !videoTracks.isEmpty {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maximumSize, height: maximumSize)
            let time = CMTime(seconds: min(1, duration / 2), preferredTimescale: 600)
            guard let frame = try? await generator.image(at: time).image else { return nil }
            return CapturePreview(kind: .video, image: frame, duration: duration)
        }

        guard let waveform = try? await waveformImage(for: asset) else { return nil }
        return CapturePreview(kind: .audio, image: waveform, duration: duration)
    }

    private static func imagePreview(for url: URL) -> CapturePreview? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumSize
            ] as CFDictionary)
        else { return nil }
        return CapturePreview(kind: .image, image: thumbnail)
    }

    /// Draws the recording's loudness over time as mirrored bars.
    private static func waveformImage(for asset: AVURLAsset) async throws -> CGImage? {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { return nil }

        // Mono at a low sample rate is plenty for a picture and quick to read
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 8000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        guard reader.startReading() else { return nil }

        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { bytes in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: bytes.baseAddress!)
            }
            samples.append(contentsOf: chunk)
        }
        guard !samples.isEmpty else { return nil }

        let barCount = 90
        let perBar = max(samples.count / barCount, 1)
        var peaks = stride(from: 0, to: samples.count, by: perBar).prefix(barCount).map { start in
            samples[start..<min(start + perBar, samples.count)].reduce(0) { max($0, abs($1)) }
        }
        let loudest = peaks.max() ?? 0
        if loudest > 0 {
            peaks = peaks.map { $0 / loudest }
        }

        let width = 720, height = 300
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        context.setFillColor(NSColor.systemGreen.cgColor)
        let slot = CGFloat(width) / CGFloat(barCount)
        let barWidth = slot * 0.6
        let middle = CGFloat(height) / 2
        for (index, peak) in peaks.enumerated() {
            let barHeight = max(CGFloat(peak) * CGFloat(height) * 0.85, 4)
            let rect = CGRect(
                x: CGFloat(index) * slot + (slot - barWidth) / 2, y: middle - barHeight / 2,
                width: barWidth, height: barHeight)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
        }
        context.fillPath()
        return context.makeImage()
    }
}

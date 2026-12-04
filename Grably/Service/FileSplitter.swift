//
//  FileSplitter.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AVFoundation
import Foundation

/// Splits a recording into parts that each fit a size limit, keeping the full quality:
/// video is cut without re-encoding, audio is copied sample for sample.
nonisolated enum FileSplitter {

    /// How many times the parts are made again with one more part, when one comes out too big
    private static let maximumAttempts = 6

    /// Splits `url` into parts next to it, named "name (part 1 of 3).ext".
    /// - Returns: The parts, in order. Empty if the file already fits.
    @concurrent
    static func split(
        _ url: URL,
        maxBytes: Int,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [URL] {
        let size = try fileSize(url)
        guard size > maxBytes else { return [] }

        let asset = AVURLAsset(url: url)
        // Compressed formats are cut as they are; PCM-based ones (FLAC, WAV) are copied by sample
        let cutsWithoutDecoding = try await !asset.loadTracks(withMediaType: .video).isEmpty
            || url.pathExtension.lowercased() == "m4a"

        // Aim a little under the limit: a cut can't land exactly on the byte, and the
        // parts of a recording are rarely equally dense
        var partCount = Int((Double(size) / (Double(maxBytes) * 0.9)).rounded(.up))

        for _ in 0..<maximumAttempts {
            let parts = (1...partCount).map { partURL(for: url, index: $0, count: partCount) }
            do {
                if cutsWithoutDecoding {
                    try await splitWithoutDecoding(asset, into: parts, sourceURL: url, progress: progress)
                } else {
                    try splitAudio(url, into: parts, progress: progress)
                }
            } catch {
                parts.forEach { try? FileManager.default.removeItem(at: $0) }
                throw error
            }

            if try parts.allSatisfy({ try fileSize($0) <= maxBytes }) {
                return parts
            }
            parts.forEach { try? FileManager.default.removeItem(at: $0) }
            partCount += 1
        }
        throw FileSplitterError.partsTooLarge
    }

    private static func partURL(for url: URL, index: Int, count: Int) -> URL {
        let name = url.deletingPathExtension().lastPathComponent
        return url.deletingLastPathComponent()
            .appending(path: "\(name) (part \(index) of \(count)).\(url.pathExtension)")
    }

    private static func fileSize(_ url: URL) throws -> Int {
        try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    }

    /// Cuts a video or AAC file into equally long parts without re-encoding
    private static func splitWithoutDecoding(
        _ asset: AVURLAsset, into parts: [URL], sourceURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let duration = try await asset.load(.duration)
        let partLength = CMTimeMultiplyByRatio(duration, multiplier: 1, divisor: Int32(parts.count))
        let fileType: AVFileType = switch sourceURL.pathExtension.lowercased() {
        case "mp4": .mp4
        case "m4a": .m4a
        default: .mov
        }

        for (index, partURL) in parts.enumerated() {
            try? FileManager.default.removeItem(at: partURL)
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
                throw FileSplitterError.cannotExport
            }
            let start = CMTimeMultiply(partLength, multiplier: Int32(index))
            let end = index == parts.count - 1 ? duration : CMTimeAdd(start, partLength)
            session.timeRange = CMTimeRange(start: start, end: end)
            try await session.export(to: partURL, as: fileType)
            progress(Double(index + 1) / Double(parts.count))
        }
    }

    /// Copies the audio into equally long parts in the same format
    private static func splitAudio(
        _ url: URL, into parts: [URL],
        progress: @escaping @Sendable (Double) -> Void
    ) throws {
        let source = try AVAudioFile(forReading: url)
        let format = source.processingFormat
        let totalFrames = source.length
        let framesPerPart = (totalFrames + AVAudioFramePosition(parts.count) - 1) / AVAudioFramePosition(parts.count)
        let chunk: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw FileSplitterError.cannotExport
        }

        for (index, partURL) in parts.enumerated() {
            try? FileManager.default.removeItem(at: partURL)
            source.framePosition = AVAudioFramePosition(index) * framesPerPart
            let partEnd = min(source.framePosition + framesPerPart, totalFrames)

            // Scoped so the part is closed and fully written before its size is checked
            do {
                let part = try AVAudioFile(
                    forWriting: partURL, settings: source.fileFormat.settings,
                    commonFormat: format.commonFormat, interleaved: format.isInterleaved)
                while source.framePosition < partEnd {
                    let count = AVAudioFrameCount(min(AVAudioFramePosition(chunk), partEnd - source.framePosition))
                    try source.read(into: buffer, frameCount: count)
                    guard buffer.frameLength > 0 else { break }
                    try part.write(from: buffer)
                }
            }
            progress(Double(index + 1) / Double(parts.count))
        }
    }
}

enum FileSplitterError: LocalizedError {
    case cannotExport
    case partsTooLarge

    var errorDescription: String? {
        switch self {
        case .cannotExport: "The recording could not be cut into parts."
        case .partsTooLarge: "The parts did not fit the size limit."
        }
    }
}

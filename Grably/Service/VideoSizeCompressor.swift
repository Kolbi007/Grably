//
//  VideoSizeCompressor.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AVFoundation
import Foundation

/// Re-encodes a video recording so the file stays under a size limit, losing as little
/// quality as possible.
///
/// AAC audio is copied untouched and only the video is re-encoded, as HEVC at the highest
/// average bitrate that fits. Resolution is kept unless that bitrate would be too thin for it,
/// which only happens for long recordings.
nonisolated enum VideoSizeCompressor {

    /// The share of the original video bitrate below which the video is scaled down rather
    /// than starved at full resolution.
    private static let minimumBitRateShare = 0.4

    /// The smallest width the video is scaled down to.
    private static let minimumWidth = 1280.0

    /// - Returns: Whether the result fits the limit.
    @concurrent
    @discardableResult
    /// - Parameter progress: Called with the fraction done of the current pass, and the pass number.
    static func compress(
        from source: URL,
        to destination: URL,
        maxBytes: Int,
        progress: @escaping @Sendable (Double, Int) -> Void = { _, _ in }
    ) async throws -> Bool {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0,
            let videoTrack = try await asset.loadTracks(withMediaType: .video).first
        else {
            throw VideoSizeCompressorError.noVideo
        }

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        var audioBitsPerSecond = 0.0
        var passthroughAudio = true
        for track in audioTracks {
            audioBitsPerSecond += Double(try await track.load(.estimatedDataRate))
            let formats = try await track.load(.formatDescriptions)
            if formats.contains(where: { $0.mediaSubType != .mpeg4AAC }) {
                passthroughAudio = false
            }
        }
        if !passthroughAudio {
            // PCM cannot go into MP4; such tracks are encoded as AAC instead
            audioBitsPerSecond = Double(audioTracks.count) * Double(Self.fallbackAudioBitRate)
        }

        let budget = Double(maxBytes) * 8 * 0.94 / duration
        if passthroughAudio, budget - audioBitsPerSecond < minimumVideoBitRate {
            // Audio is kept untouched for as long as the video still gets a usable bitrate;
            // only past that point is it re-encoded smaller as well
            passthroughAudio = false
            audioBitsPerSecond = Double(audioTracks.count) * Double(Self.fallbackAudioBitRate)
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let sourceBitRate = Double(try await videoTrack.load(.estimatedDataRate))
        let frameRate = Double(try await videoTrack.load(.nominalFrameRate))
        let fps = frameRate > 0 ? frameRate : 30

        // Leave headroom for container overhead and encoder rate variance. Re-encoding above
        // the original bitrate cannot add quality, so that is the ceiling.
        var videoBitRate = budget - audioBitsPerSecond
        if sourceBitRate > 0 {
            videoBitRate = min(videoBitRate, sourceBitRate)
        }
        guard videoBitRate > 100_000 else {
            throw VideoSizeCompressorError.tooLong
        }

        // The encoder can overshoot its average bitrate on busy content; each retry lowers the
        // bitrate by how far off the last pass landed. It also undershoots on calm screen
        // content, but that is the content needing fewer bits, so a higher target would only
        // cost another pass without improving the result.
        let candidate = destination.deletingLastPathComponent()
            .appending(path: ".\(UUID().uuidString).\(destination.pathExtension)")
        defer { try? FileManager.default.removeItem(at: candidate) }
        var bestSize = 0

        for pass in 1...3 {
            let size = outputSize(for: naturalSize, bitRate: videoBitRate, sourceBitRate: sourceBitRate)
            try await encode(
                asset: asset, videoTrack: videoTrack, audioTracks: audioTracks,
                passthroughAudio: passthroughAudio, size: size, videoBitRate: Int(videoBitRate),
                fps: fps, duration: duration, to: candidate,
                progress: { progress($0, pass) })

            let written = try candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if written <= maxBytes {
                if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: candidate, to: destination)
                bestSize = written
                break
            }

            videoBitRate *= Double(maxBytes) * 0.95 / Double(written)
        }
        return bestSize > 0
    }

    private static let fallbackAudioBitRate = 160_000

    /// Below this video bitrate the audio is re-encoded too, rather than starving the video.
    private static let minimumVideoBitRate = 500_000.0

    /// The output dimensions: the original size, unless the bitrate is too low for it.
    private static func outputSize(for size: CGSize, bitRate: Double, sourceBitRate: Double) -> CGSize {
        let share = sourceBitRate > 0 ? bitRate / sourceBitRate : 1
        guard share < minimumBitRateShare, size.width > minimumWidth else {
            return size
        }

        // Pixel count scales with the bitrate, so each side scales with its square root
        let scale = max((share / minimumBitRateShare).squareRoot(), minimumWidth / size.width)
        // Even dimensions for the encoder
        return CGSize(
            width: (size.width * scale / 2).rounded() * 2,
            height: (size.height * scale / 2).rounded() * 2)
    }

    private static func encode(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        audioTracks: [AVAssetTrack],
        passthroughAudio: Bool,
        size: CGSize,
        videoBitRate: Int,
        fps: Double,
        duration: Double,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: destination)
        }

        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ])
        videoOutput.alwaysCopiesSampleData = false
        reader.add(videoOutput)

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: videoBitRate,
                AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
                AVVideoMaxKeyFrameIntervalDurationKey: 2
            ]
        ])
        videoInput.transform = try await videoTrack.load(.preferredTransform)
        writer.add(videoInput)

        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOutput, videoInput)]

        for track in audioTracks {
            let output: AVAssetReaderTrackOutput
            let input: AVAssetWriterInput
            if passthroughAudio {
                output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
                let format = try await track.load(.formatDescriptions).first
                input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
            } else {
                output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 48000,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: fallbackAudioBitRate
                ])
            }
            output.alwaysCopiesSampleData = false
            reader.add(output)
            writer.add(input)
            pairs.append((output, input))
        }

        guard reader.startReading() else {
            throw VideoSizeCompressorError.failed(reader.error)
        }
        guard writer.startWriting() else {
            throw VideoSizeCompressorError.failed(writer.error)
        }
        writer.startSession(atSourceTime: .zero)

        // Each track is pumped on its own queue as its input asks for data. A single loop
        // over all tracks would deadlock: the writer holds one track back until the others
        // catch up, to interleave them.
        await withTaskGroup(of: Void.self) { group in
            for (index, (output, input)) in pairs.enumerated() {
                // The video track is the slow one, so it drives the progress
                let reporter = index == 0 ? ProgressReporter(duration: duration, report: progress) : nil
                let pump = TrackPump(output: output, input: input, reader: reader, reporter: reporter)
                group.addTask { await pump.run(label: "compress.track\(index)") }
            }
        }

        if reader.status == .failed {
            writer.cancelWriting()
            throw VideoSizeCompressorError.failed(reader.error)
        }

        await writer.finishWriting()
        if writer.status != .completed {
            throw VideoSizeCompressorError.failed(writer.error)
        }
    }
}

/// Copies one track's samples from a reader output to a writer input.
nonisolated private final class TrackPump: @unchecked Sendable {
    private let output: AVAssetReaderOutput
    private let input: AVAssetWriterInput
    private let reader: AVAssetReader

    /// Only touched on the serial queue the input requests data on
    private var finished = false
    private var reporter: ProgressReporter?

    init(output: AVAssetReaderOutput, input: AVAssetWriterInput, reader: AVAssetReader, reporter: ProgressReporter?) {
        self.output = output
        self.input = input
        self.reader = reader
        self.reporter = reporter
    }

    func run(label: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            input.requestMediaDataWhenReady(on: DispatchQueue(label: label)) { [self] in
                guard !finished else { return }
                while input.isReadyForMoreMediaData {
                    guard reader.status == .reading, let sample = output.copyNextSampleBuffer() else {
                        finished = true
                        input.markAsFinished()
                        continuation.resume()
                        return
                    }
                    if !input.append(sample) {
                        finished = true
                        continuation.resume()
                        return
                    }
                    reporter?.update(at: CMSampleBufferGetPresentationTimeStamp(sample))
                }
            }
        }
    }
}

nonisolated enum VideoSizeCompressorError: LocalizedError {
    case noVideo
    case tooLong
    case failed(Error?)

    var errorDescription: String? {
        switch self {
        case .noVideo:
            return "The recording has no video to compress."
        case .tooLong:
            return "The recording is too long to fit the size limit."
        case .failed(let error):
            return "Compressing the recording failed: \(error?.localizedDescription ?? "unknown error")"
        }
    }
}

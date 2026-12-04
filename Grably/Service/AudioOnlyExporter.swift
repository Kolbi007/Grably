//
//  AudioOnlyExporter.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AVFoundation
import Foundation

/// Turns the lossless intermediate file of an audio-only recording into its final format.
///
/// System audio and microphone are recorded as separate tracks. They are mixed into a single
/// stereo track here, so the result opens as one ordinary audio file in any player,
/// transcription tool or AI assistant.
nonisolated enum AudioOnlyExporter {

    @concurrent
    static func export(
        from source: URL,
        to destination: URL,
        format: AudioOnlyFormat,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws {
        try await write(from: source, to: destination, fileSettings: fileSettings(for: format), progress: progress)
    }

    /// Encodes the recording as AAC at the best quality whose file stays under `maxBytes`.
    ///
    /// Steps down a ladder of bitrates, dropping to mono and lower sample rates for long
    /// recordings. Speech stays clear down to the lowest steps.
    /// - Returns: Whether the file fits. At the lowest step a very long recording may not.
    @concurrent
    @discardableResult
    /// - Parameter progress: Called with the fraction done of the current pass, and the pass number.
    static func exportCompact(
        from source: URL,
        to destination: URL,
        maxBytes: Int,
        progress: @escaping @Sendable (Double, Int) -> Void = { _, _ in }
    ) async throws -> Bool {
        let duration = try await AVURLAsset(url: source).load(.duration).seconds
        guard duration > 0 else {
            throw AudioOnlyExportError.noAudioTracks
        }

        // Leave headroom for container overhead (AVAudioFile reserves padding in M4A files)
        // and encoder bitrate variance
        let budget = Double(max(maxBytes - 200_000, maxBytes / 2)) * 8 * 0.95 / duration
        var index = compactLadder.firstIndex { Double($0.bitRate) <= budget } ?? compactLadder.count - 1
        var pass = 1

        while true {
            let step = compactLadder[index]
            let currentPass = pass
            try await write(from: source, to: destination, fileSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: step.sampleRate,
                AVNumberOfChannelsKey: step.channels,
                AVEncoderBitRateKey: step.bitRate
            ], progress: { progress($0, currentPass) })

            let size = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if size <= maxBytes {
                return true
            }
            guard index < compactLadder.count - 1 else {
                return false
            }
            index += 1
            pass += 1
        }
    }

    /// AAC settings from best to smallest. Every combination is one the system encoder accepts.
    private static let compactLadder: [(bitRate: Int, sampleRate: Double, channels: Int)] = [
        (256_000, 48000, 2),
        (192_000, 48000, 2),
        (128_000, 48000, 2),
        (96_000, 48000, 2),
        (64_000, 48000, 1),
        (48_000, 32000, 1),
        (32_000, 24000, 1),
        (24_000, 24000, 1),
        (16_000, 16000, 1),
        (12_000, 16000, 1)
    ]

    /// Mixes every audio track of `source` and writes it to `destination` with `fileSettings`,
    /// resampling and downmixing to the file's sample rate and channel count.
    private static func write(
        from source: URL,
        to destination: URL,
        fileSettings: [String: Any],
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration).seconds
        var reporter = ProgressReporter(duration: duration, report: progress)
        guard !tracks.isEmpty else {
            throw AudioOnlyExportError.noAudioTracks
        }

        if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: destination)
        }

        let file = try AVAudioFile(
            forWriting: destination,
            settings: fileSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let processingFormat = file.processingFormat

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: processingFormat.sampleRate,
            AVNumberOfChannelsKey: processingFormat.channelCount,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: true
        ])
        guard reader.canAdd(output) else {
            throw AudioOnlyExportError.readFailed(reader.error)
        }
        reader.add(output)

        guard reader.startReading() else {
            throw AudioOnlyExportError.readFailed(reader.error)
        }

        while let sampleBuffer = output.copyNextSampleBuffer() {
            let frameCount = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
            guard frameCount > 0,
                let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: frameCount)
            else { continue }

            buffer.frameLength = frameCount
            let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
                sampleBuffer,
                at: 0,
                frameCount: Int32(frameCount),
                into: buffer.mutableAudioBufferList
            )
            guard status == noErr else {
                throw AudioOnlyExportError.readFailed(NSError(domain: NSOSStatusErrorDomain, code: Int(status)))
            }

            try file.write(from: buffer)
            reporter.update(at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        }

        if reader.status == .failed {
            throw AudioOnlyExportError.readFailed(reader.error)
        }
    }

    private static func fileSettings(for format: AudioOnlyFormat) -> [String: Any] {
        switch format {
        case .flac:
            return [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitDepthHintKey: 24
            ]
        case .wav:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 24,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
        case .m4a:
            return [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 256000
            ]
        }
    }
}

nonisolated enum AudioOnlyExportError: LocalizedError {
    case noAudioTracks
    case readFailed(Error?)

    var errorDescription: String? {
        switch self {
        case .noAudioTracks:
            return "The recording contains no audio."
        case .readFailed(let error):
            return "Could not convert the audio recording: \(error?.localizedDescription ?? "unknown error")"
        }
    }
}

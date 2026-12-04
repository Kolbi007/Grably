//
//  SpeechTranscription.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AVFoundation
import SoundAnalysis
import Speech

/// Writes what is said in a recording to text, on this Mac. Recordings without speech, such
/// as music, are recognized first and left alone.
nonisolated enum SpeechTranscription {

    /// One stretch of speech and when it starts, in seconds
    struct Segment: Sendable {
        let start: Double
        let text: String
    }

    // MARK: - Speech Detection

    /// How much of the recording is speech, measured with Apple's built-in sound classifier,
    /// which tells speech apart from music and singing.
    /// - Returns: Seconds of speech and the recording's length.
    @concurrent
    static func speechDuration(in url: URL) async throws -> (speech: Double, total: Double) {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        let analyzer = try SNAudioFileAnalyzer(url: url)
        let counter = SpeechCounter(hop: request.windowDuration.seconds * (1 - request.overlapFactor))
        try analyzer.add(request, withObserver: counter)
        await analyzer.analyze()

        let total = try await AVURLAsset(url: url).load(.duration).seconds
        return (counter.speechSeconds, total)
    }

    /// Whether there is enough speech to be worth writing down: a few seconds at least, and
    /// either a tenth of the recording or a full minute. A song with a spoken intro is not.
    static func hasEnoughSpeech(speech: Double, total: Double) -> Bool {
        speech >= 5 && (speech >= total * 0.1 || speech >= 60)
    }

    // MARK: - Transcription

    /// The language to transcribe in: the first of the user's languages that Apple's
    /// on-device dictation supports, else English.
    @available(macOS 26, *)
    static func locale() async -> Locale {
        for identifier in Locale.preferredLanguages {
            if let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: identifier)) {
                return locale
            }
        }
        return Locale(identifier: "en-US")
    }

    /// Transcribes the speech in an audio file with Apple's on-device dictation, downloading
    /// the language model first if it is not on this Mac yet.
    @available(macOS 26, *)
    @concurrent
    static func transcribe(
        _ url: URL, locale: Locale, duration: Double,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> [Segment] {
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await installation.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collecting = Task {
            var segments: [Segment] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    segments.append(Segment(start: result.range.start.seconds, text: text))
                }
                if duration > 0 {
                    progress(min(result.range.end.seconds / duration, 1))
                }
            }
            return segments
        }

        let file = try AVAudioFile(forReading: url)
        try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
        return try await collecting.value
    }

    /// The transcript as text, with the time each part starts, like "[01:23] Hello there."
    static func text(for segments: [Segment], title: String) -> String {
        let lines = segments.map { segment in
            let seconds = Int(segment.start)
            let time = seconds >= 3600
                ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                : String(format: "%02d:%02d", seconds / 60, seconds % 60)
            return "[\(time)] \(segment.text)"
        }
        return "Transcript of \(title)\n\n" + lines.joined(separator: "\n") + "\n"
    }
}

/// Adds up the classifier's windows where speech is the likely sound
private nonisolated final class SpeechCounter: NSObject, SNResultsObserving, @unchecked Sendable {
    private let hop: Double
    private(set) var speechSeconds = 0.0

    init(hop: Double) {
        self.hop = hop
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult,
              let speech = result.classification(forIdentifier: "speech")?.confidence
        else { return }
        if speech >= 0.5 {
            speechSeconds += hop
        }
    }
}

//
//  TextRecognitionService.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import CoreGraphics
import Vision

/// Reads the text in an image, on device, with Vision.
nonisolated enum TextRecognitionService {

    /// - Returns: The recognized lines in reading order, joined by newlines. Empty when the
    ///   image holds no text.
    @concurrent
    static func recognizeText(in image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        // Automatic detection can settle on the wrong language for a whole line, such as
        // Turkish for Norwegian or English text, which turns every "i" into a dotless "ı".
        // Reading in the user's own languages plus English rules that out.
        let languages = preferredLanguages(supported: request.supportedRecognitionLanguages)
        if languages.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            request.automaticallyDetectsLanguage = false
            request.recognitionLanguages = languages
        }

        let observations = try await request.perform(on: image)
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }

    /// The user's system languages that Vision can read, in order, followed by English.
    private static func preferredLanguages(supported: [Locale.Language]) -> [Locale.Language] {
        let wanted = Locale.preferredLanguages.map(Locale.Language.init(identifier:)) + [Locale.Language(identifier: "en")]
        var languages: [Locale.Language] = []
        for language in wanted {
            guard let match = supported.first(where: { $0.languageCode == language.languageCode }),
                !languages.contains(match)
            else { continue }
            languages.append(match)
        }
        return languages
    }
}

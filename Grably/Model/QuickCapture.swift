//
//  QuickCapture.swift
//  Grably
//

/// What a quick capture from the menu makes
enum QuickCapture: CaseIterable {
    case screenshot
    case video
    case videoWithAudio
    case gif

    var label: String {
        switch self {
        case .screenshot: "Screenshot"
        case .video: "Video"
        case .videoWithAudio: "Video + Audio"
        case .gif: "GIF"
        }
    }

    /// The symbol for the kind. A GIF has none and shows its name instead.
    var icon: String? {
        switch self {
        case .screenshot: "camera"
        case .video: "video"
        case .videoWithAudio: "video.badge.waveform"
        case .gif: nil
        }
    }

    /// Whether the recording keeps the audio sources chosen in settings
    var recordsAudio: Bool { self == .videoWithAudio }
}

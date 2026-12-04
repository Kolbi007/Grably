//
//  KeyboardShortcutNames.swift
//  Grably
//
//  Created by Joshua Sattler on 28.03.26.
//

import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleRecording = Self("toggleRecording")
    static let togglePause = Self("togglePause")
    static let selectContent = Self("selectContent")
    static let selectArea = Self("selectArea")
    static let takeScreenshot = Self("takeScreenshot", default: .init(.one, modifiers: [.command, .shift]))
    static let screenshotArea = Self("screenshotArea", default: .init(.two, modifiers: [.command, .shift]))
    static let recognizeText = Self("recognizeText", default: .init(.seven, modifiers: [.command, .shift]))
    static let toggleAudioRecording = Self("toggleAudioRecording", default: .init(.eight, modifiers: [.command, .shift]))
    static let scrollingScreenshot = Self("scrollingScreenshot", default: .init(.nine, modifiers: [.command, .shift]))
}

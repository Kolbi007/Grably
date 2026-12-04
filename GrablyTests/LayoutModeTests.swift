//
//  LayoutModeTests.swift
//  GrablyTests
//

import Testing
import Foundation
@testable import Grably

@MainActor
struct LayoutModeTests {

    private func makeStore() -> SettingsStore {
        let suiteName = "io.github.kolbi007.GrablyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return SettingsStore(defaults: defaults)
    }

    @Test func defaultLayoutIsComfortable() {
        #expect(makeStore().layoutMode == .comfortable)
    }

    @Test func layoutModePersists() {
        let suiteName = "io.github.kolbi007.GrablyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!

        SettingsStore(defaults: defaults).layoutMode = .compact

        #expect(SettingsStore(defaults: defaults).layoutMode == .compact)
    }
}

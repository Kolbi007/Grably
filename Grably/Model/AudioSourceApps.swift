//
//  AudioSourceApps.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit

/// The choices for which app's sound is recorded as system audio
enum AudioSourceApps {

    /// "All Apps", then the running apps by name. `selected` is listed even when it is not
    /// running, so the picker still shows what was chosen.
    @MainActor
    static func options(including selected: String) -> [(value: String, label: String)] {
        var apps: [(value: String, label: String)] = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app in
                guard let id = app.bundleIdentifier else { return nil }
                return (value: id, label: app.localizedName ?? id)
            }

        if !selected.isEmpty, !apps.contains(where: { $0.value == selected }) {
            apps.append((value: selected, label: "\(name(of: selected)) (not running)"))
        }

        apps.sort { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        return [(value: "", label: "All Apps")] + apps
    }

    static func name(of bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return url.deletingPathExtension().lastPathComponent
    }
}

//
//  ImageEditorWindow.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import AppKit
import SwiftUI

/// Opens screenshots in the editor window. Closing the window without choosing an action
/// discards the edits.
@MainActor
final class ImageEditorCoordinator: NSObject, NSWindowDelegate {

    private var window: NSWindow?

    /// - Parameter onFinish: Called with the action chosen and the marked-up image
    func open(_ image: CGImage, onFinish: @escaping (ScreenshotAction, CGImage) -> Void) {
        window?.close()

        let model = ImageEditorModel(image: image)
        let view = ImageEditorView(model: model) { [weak self] action in
            model.commitText()
            let edited = model.rendered
            self?.window?.close()
            onFinish(action, edited)
        }

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let scale = screen?.backingScaleFactor ?? 2
        let size = CGSize(
            width: min(max(Double(image.width) / scale + 32, 720), visible.width * 0.85),
            height: min(max(Double(image.height) / scale + 90, 420), visible.height * 0.85))

        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Edit Screenshot"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(size)
        window.center()
        window.delegate = self
        self.window = window

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === window {
            window = nil
        }
    }
}

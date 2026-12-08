//
//  RecorderViewModel.swift
//  Grably
//
//  Created by Joshua Sattler on 29.01.26.
//

import Foundation
import ScreenCaptureKit
import AppKit
import OSLog
import CoreMedia

/// The main view model managing recording state and coordination between services
@MainActor
@Observable
final class RecorderViewModel {

    // MARK: - Recording State

    enum RecordingState {
        case idle
        case recording
        case paused
        case stopping
    }

    // MARK: - Published Properties

    private(set) var state: RecordingState = .idle
    private(set) var recordingDuration: TimeInterval = 0
    private(set) var lastError: Error?
    private(set) var selectedContentFilter: SCContentFilter?

    /// The source rectangle for area selection (in display points, top-left origin)
    private(set) var selectedSourceRect: CGRect?

    /// The selected area in screen coordinates (bottom-left origin), used for the border frame overlay
    private var selectedScreenRect: CGRect?

    /// The screen on which the area selection was made
    private var selectedScreen: NSScreen?

    /// Whether the current selection is an area selection (as opposed to a picker selection)
    var isAreaSelection: Bool {
        selectedSourceRect != nil
    }

    var isRecording: Bool {
        state == .recording || state == .paused
    }

    var isPaused: Bool {
        state == .paused
    }

    var canStartRecording: Bool {
        state == .idle && (settings.isAudioOnly || selectedContentFilter != nil)
    }

    var hasContentSelected: Bool {
        selectedContentFilter != nil
    }

    var formattedDuration: String {
        let hours = Int(recordingDuration) / 3600
        let minutes = (Int(recordingDuration) % 3600) / 60
        let seconds = Int(recordingDuration) % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    /// Where and in which format the current audio-only recording is saved. Set when the
    /// recording starts, so changing settings mid-recording cannot change how it is stopped.
    private var audioOnlyDestination: (url: URL, format: AudioOnlyFormat, sizeLimitMB: Int?)?

    /// Whether Presenter Overlay is currently active (camera composited into stream)
    private(set) var isPresenterOverlayActive = false

    // MARK: - Dependencies

    let settings: SettingsStore
    let audioDeviceService: AudioDeviceService
    let cameraDeviceService: CameraDeviceService
    let previewService: PreviewService
    let notificationService: NotificationService
    let permissionService: PermissionService
    let backgroundTaskIndicator = BackgroundTaskIndicator()
    private let screenshotService = ScreenshotService()
    private let screenshotQuickMenu = ScreenshotQuickMenuCoordinator()
    private let captureChooser = CaptureChooserCoordinator()
    private let toast = ToastCoordinator()
    private let areaRecordingControls = AreaRecordingControlsCoordinator()
    private let keystrokeOverlay = KeystrokeOverlayCoordinator()
    private let pinnedImages = PinnedImageCoordinator()
    private let imageEditor = ImageEditorCoordinator()
    private let scrollingCapture = ScrollingCaptureControlsCoordinator()

    /// Set when a screenshot was asked for before any content was selected, so it is taken
    /// as soon as the picker delivers a selection.
    private var isScreenshotPendingSelection = false
    /// Set while the window picker is open for a quick capture, so the picked window
    /// gets the capture chooser instead of the recording overlay
    private var isQuickCapturePending = false
    /// Whether the current recording is turned into a GIF when it stops
    private var recordsGIF = false
    private let captureEngine: CaptureEngine
    private let assetWriter: AssetWriter
    private let cameraSession = CameraSession()

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Grably", category: "RecorderViewModel")

    // MARK: - Private Properties

    private var recordingTimer: Timer?
    private var recordingClock: RecordingClock?
    private var videoSize: CGSize = .zero
    private let areaSelectionOverlay = AreaSelectionOverlay()
    private let selectionBorderFrame = SelectionBorderFrame()
    private let recordingOverlay = RecordingOverlayCoordinator()

    // MARK: - Initialization

    init() {
        self.settings = SettingsStore()
        self.audioDeviceService = AudioDeviceService()
        self.cameraDeviceService = CameraDeviceService()
        self.previewService = PreviewService()
        self.notificationService = NotificationService(settings: settings)
        self.permissionService = PermissionService()
        self.captureEngine = CaptureEngine()
        self.assetWriter = AssetWriter()

        captureEngine.delegate = self
        captureEngine.sampleBufferDelegate = assetWriter
        previewService.delegate = self
    }

    // MARK: - Permission Methods

    /// Requests required permissions on app launch
    /// Only requests microphone permission if microphone capture is enabled
    func requestPermissionsOnLaunch() async {
        await permissionService.requestPermissions(
            includeMicrophone: settings.captureMicrophone,
            includeCamera: settings.presenterOverlayEnabled
        )
    }

    /// Refreshes the current permission states
    func refreshPermissions() {
        permissionService.updatePermissionStates()
    }

    // MARK: - Public Methods

    /// Toggles the recording state. If no content is selected, triggers the appropriate
    /// selection flow based on the user's content selection mode preference.
    func toggleRecording() async {
        if isRecording {
            await stopRecording()
        } else if settings.isAudioOnly || hasContentSelected {
            await startRecording()
        } else {
            // No content selected — trigger selection based on the user's preferred mode
            switch ContentSelectionMode.current {
            case .pickContent:
                presentPicker()
            case .selectArea:
                await presentAreaSelection()
            }
        }
    }

    /// Starts an audio-only recording, or stops whatever is being recorded
    func toggleAudioRecording() async {
        if isRecording {
            await stopRecording()
        } else {
            settings.recordingMode = .audioOnly
            await startRecording()
        }
    }

    /// Pauses or resumes the active recording without stopping the capture stream.
    func togglePause() {
        switch state {
        case .recording:
            pauseRecording()
        case .paused:
            resumeRecording()
        case .idle, .stopping:
            return
        }
    }

    private func pauseRecording() {
        guard state == .recording else { return }
        recordingClock?.pause()
        assetWriter.pause()
        state = .paused
        updateRecordingDuration()
    }

    private func resumeRecording() {
        guard state == .paused else { return }
        recordingClock?.resume()
        assetWriter.resume()
        state = .recording
        updateRecordingDuration()
    }

    /// Presents the system content sharing picker
    func presentPicker() {
        captureEngine.presentPicker()
    }

    /// Presents the area selection overlay on the display under the cursor
    /// - Parameter style: How the selection is finished, see ``AreaSelectionStyle``. Only the
    ///   confirm style shows the recording overlay afterwards; the others act right away.
    /// - Returns: What the user chose, or nil if the selection was cancelled or failed.
    @discardableResult
    func presentAreaSelection(style: AreaSelectionStyle = .confirm) async -> AreaSelectionChoice? {
        let actsImmediately = style != .confirm

        // Dismiss any existing border frame so it doesn't overlap the selection overlay
        selectionBorderFrame.dismiss()

        guard let result = await areaSelectionOverlay.present(style: style) else {
            logger.info("Area selection cancelled")
            return nil
        }

        // Show the border frame immediately so the user sees the selection outline. An
        // instant capture is taken right away, so it needs no outline.
        if !actsImmediately {
            selectionBorderFrame.show(screenRect: result.screenRect)
        }

        // Find the corresponding SCDisplay for the selected screen
        do {
            let content = try await SCShareableContent.current
            let screenNumber = result.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID

            guard let display = content.displays.first(where: { $0.displayID == screenNumber }) else {
                logger.error("Could not find SCDisplay for selected screen")
                return nil
            }

            // Create a content filter for the full display
            let filter = SCContentFilter(display: display, excludingWindows: [])

            // Convert screen rect (NSScreen coordinates, bottom-left origin) to
            // sourceRect (display coordinates, top-left origin)
            let displayHeight = CGFloat(display.height)
            let screenOrigin = result.screen.frame.origin

            let localX = result.screenRect.origin.x - screenOrigin.x
            let localY = result.screenRect.origin.y - screenOrigin.y

            // Flip Y: NSScreen has origin at bottom-left, sourceRect uses top-left
            let flippedY = displayHeight - localY - result.screenRect.height

            // Snap dimensions to even pixel counts for codec compatibility
            let scale = result.screen.backingScaleFactor
            let pixelWidth = result.screenRect.width * scale
            let pixelHeight = result.screenRect.height * scale
            let evenPixelWidth = ceil(pixelWidth / 2) * 2
            let evenPixelHeight = ceil(pixelHeight / 2) * 2

            let sourceRect = CGRect(
                x: localX,
                y: flippedY,
                width: evenPixelWidth / scale,
                height: evenPixelHeight / scale
            )

            // Clear any existing picker selection (mutually exclusive)
            captureEngine.clearSelection()

            // Store the area selection and set the filter on the capture engine
            selectedSourceRect = sourceRect
            selectedScreenRect = result.screenRect
            selectedScreen = result.screen
            selectedContentFilter = filter
            try await captureEngine.updateFilter(filter)

            logger.info("Area selected: sourceRect=\(sourceRect.debugDescription), display=\(display.displayID)")

            // Update preview with the display filter and source rect
            if !actsImmediately {
                await previewService.setContentFilter(filter, sourceRect: sourceRect)
            }

            // Show the recording overlay on the screen where the area was selected
            if !actsImmediately {
                recordingOverlay.show(viewModel: self, screen: selectedScreen)
            }
            return result.choice

        } catch {
            selectionBorderFrame.dismiss()
            logger.error("Failed to get shareable content for area selection: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Quick Capture

    /// Selects an area, a window or the screen under the cursor, then asks what to make of it
    func quickCapture(of target: QuickTarget) async {
        guard !isRecording else { return }
        switch target {
        case .area:
            await screenshotArea()
        case .window:
            isQuickCapturePending = true
            captureEngine.presentPicker(using: .window)
        case .screen:
            guard await selectScreenUnderCursor() else { return }
            chooseQuickCapture()
        }
    }

    /// Shows the capture chooser in the middle of the screen for the current selection
    private func chooseQuickCapture() {
        captureChooser.show(on: selectedScreen) { [weak self] kind in
            guard let self else { return }
            Task {
                if let kind {
                    await self.runQuickCapture(kind)
                } else {
                    await self.resetSelection()
                }
            }
        }
    }

    private func runQuickCapture(_ kind: QuickCapture) async {
        switch kind {
        case .screenshot:
            await captureScreenshot()
        case .gif, .video, .videoWithAudio:
            settings.recordingMode = .screenAndAudio
            recordsGIF = kind == .gif
            if kind.recordsAudio {
                await startRecording()
            } else {
                await startRecordingWithoutAudio()
            }
            if !isRecording {
                recordsGIF = false
            }
        }
    }

    /// Starts a recording with the audio sources off. They are read when the recording
    /// starts, so the user's audio settings are put back right after.
    private func startRecordingWithoutAudio() async {
        let systemAudio = settings.captureSystemAudio
        let microphone = settings.captureMicrophone
        settings.captureSystemAudio = false
        settings.captureMicrophone = false
        defer {
            settings.captureSystemAudio = systemAudio
            settings.captureMicrophone = microphone
        }
        await startRecording()
    }

    /// Selects the whole display the mouse is on
    private func selectScreenUnderCursor() async -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return false }

        do {
            let content = try await SCShareableContent.current
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return false }
            let filter = SCContentFilter(display: display, excludingWindows: [])

            recordingOverlay.dismiss()
            selectionBorderFrame.dismiss()
            captureEngine.clearSelection()
            selectedSourceRect = nil
            selectedScreenRect = nil
            selectedScreen = screen
            selectedContentFilter = filter
            try await captureEngine.updateFilter(filter)
            return true
        } catch {
            logger.error("Failed to select screen: \(error.localizedDescription)")
            return false
        }
    }

    /// Converts a finished recording to a GIF and removes the video. Keeps the video if
    /// the conversion fails.
    private func exportGIF(from videoURL: URL) async -> URL {
        let gifURL = videoURL.deletingPathExtension().appendingPathExtension("gif")
        let indicator = backgroundTaskIndicator
        indicator.begin("Making GIF", fileName: gifURL.lastPathComponent)
        defer { indicator.end() }

        do {
            try await GIFExporter.export(from: videoURL, to: gifURL) { indicator.update(fraction: $0) }
            try? FileManager.default.removeItem(at: videoURL)
            return gifURL
        } catch {
            try? FileManager.default.removeItem(at: gifURL)
            logger.error("GIF export failed: \(error.localizedDescription)")
            return videoURL
        }
    }

    // MARK: - Screenshots

    /// Takes a screenshot of the current selection. Without one, it opens the selection flow
    /// first (picker or area, by the user's content selection mode) and takes the screenshot
    /// once something is selected.
    func takeScreenshot() async {
        guard !hasContentSelected else {
            await captureScreenshot()
            return
        }

        switch ContentSelectionMode.current {
        case .pickContent:
            isScreenshotPendingSelection = true
            presentPicker()
        case .selectArea:
            await screenshotArea()
        }
    }

    /// Lets the user drag out an area, then takes a screenshot of it right away.
    ///
    /// A button (or R) in the selection records a video of the area instead.
    func screenshotArea() async {
        let choice = await presentAreaSelection(style: .screenshotOrVideo)
        guard isAreaSelection, let choice else { return }

        switch choice {
        case .confirm:
            await captureScreenshot()
        case .capture(let kind):
            await runQuickCapture(kind)
        }
    }

    /// Lets the user drag out an area, reads the text in it and copies that to the clipboard.
    func recognizeTextInArea() async {
        await presentAreaSelection(style: .instant)
        guard isAreaSelection, let filter = selectedContentFilter else { return }

        recordingOverlay.dismiss()
        selectionBorderFrame.dismiss()

        do {
            let image = try await screenshotService.captureImage(
                filter, sourceRect: selectedSourceRect, settings: settings)
            showCaptureEffect()
            copyRecognizedText(try await TextRecognitionService.recognizeText(in: image))
        } catch {
            lastError = error
            notificationService.sendScreenshotFailedNotification(error: error)
            logger.error("Failed to recognize text: \(error.localizedDescription)")
        }
    }

    /// Lets the user select an area, then captures it repeatedly while they scroll and joins
    /// the frames into one tall screenshot.
    func scrollingScreenshot() async {
        guard !isRecording else { return }
        await presentAreaSelection(style: .instant)
        guard isAreaSelection, let filter = selectedContentFilter,
              let screenRect = selectedScreenRect, let screen = selectedScreen else { return }

        recordingOverlay.dismiss()
        selectionBorderFrame.show(screenRect: screenRect)

        let state = ScrollingCaptureState()
        scrollingCapture.show(around: screenRect, on: screen, state: state)
        defer {
            scrollingCapture.dismiss()
            selectionBorderFrame.dismiss()
        }

        var stitcher = ScrollStitcher()
        while state.result == nil {
            do {
                let frame = try await screenshotService.captureImage(
                    filter, sourceRect: selectedSourceRect, settings: settings)
                switch stitcher.add(frame) {
                case .started, .added:
                    state.isLost = false
                case .lost:
                    state.isLost = true
                case .full:
                    state.isFull = true
                case .unchanged:
                    break
                }
                state.height = stitcher.height
            } catch {
                notificationService.sendScreenshotFailedNotification(error: error)
                logger.error("Scrolling capture failed: \(error.localizedDescription)")
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
        }

        guard state.result == .done, let image = stitcher.image() else { return }
        backgroundTaskIndicator.snap()
        screenshotQuickMenu.show(image: image) { [weak self] action in
            Task { await self?.handleScreenshotAction(action, image: image) }
        }
    }

    private func captureScreenshot() async {
        guard let filter = selectedContentFilter else { return }

        // Keep Grably's own selection chrome out of the image
        recordingOverlay.dismiss()
        selectionBorderFrame.dismiss()

        do {
            let image = try await screenshotService.captureImage(
                filter, sourceRect: selectedSourceRect, settings: settings)
            showCaptureEffect()
            screenshotQuickMenu.show(image: image) { [weak self] action in
                Task { await self?.handleScreenshotAction(action, image: image) }
            }
        } catch {
            lastError = error
            notificationService.sendScreenshotFailedNotification(error: error)
            logger.error("Failed to take screenshot: \(error.localizedDescription)")
        }
    }

    /// Shows that an image was just taken: a flash over the captured area and a shutter in
    /// the menu bar icon. Called after the capture, so neither ends up in the image.
    private func showCaptureEffect() {
        backgroundTaskIndicator.snap()

        let rect = selectedScreenRect
            ?? selectedScreen?.frame
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.frame
        if let rect {
            CaptureFlash.show(over: rect)
        }
    }

    /// Carries out the action chosen in the screenshot quick menu
    private func handleScreenshotAction(_ action: ScreenshotAction, image: CGImage) async {
        switch action {
        case .copy:
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([NSImage(cgImage: image, size: .zero)])
            toast.show(.init(
                style: .success,
                title: "Image copied", detail: "\(image.width) × \(image.height)"))
            backgroundTaskIndicator.complete("Image copied")

        case .save:
            if let url = saveScreenshot(image) {
                notificationService.sendScreenshotSavedNotification(fileURL: url)
                backgroundTaskIndicator.complete("Saved: \(url.lastPathComponent)", fileURL: url)
            }

        case .edit:
            // The editor hands back the marked-up image with the action to finish with
            imageEditor.open(image) { [weak self] action, edited in
                Task { await self?.handleScreenshotAction(action, image: edited) }
            }

        case .copyText:
            do {
                copyRecognizedText(try await TextRecognitionService.recognizeText(in: image))
            } catch {
                notificationService.sendScreenshotFailedNotification(error: error)
            }

        case .pin:
            pinnedImages.pin(image)

        case .discard:
            break
        }
    }

    /// Puts recognized text on the clipboard and confirms it on screen, or says none was found
    private func copyRecognizedText(_ text: String) {
        logger.info("Recognized \(text.count) characters of text")

        guard !text.isEmpty else {
            toast.show(.init(
                style: .warning,
                title: "No text found", detail: "Nothing was copied"))
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let lineCount = text.split(separator: "\n").count
        toast.show(.init(
            style: .success,
            title: "Text copied · \(lineCount) \(lineCount == 1 ? "line" : "lines")",
            detail: text.replacing("\n", with: " ")))
        backgroundTaskIndicator.complete("Text copied")
    }

    /// Saves a screenshot as a PNG in the output folder
    /// - Returns: The saved file, or nil if saving failed (the user is notified).
    private func saveScreenshot(_ image: CGImage) -> URL? {
        _ = settings.startAccessingOutputDirectory()
        defer { settings.stopAccessingOutputDirectory() }

        let url = SettingsStore.availableURL(
            for: settings.generateOutputURL().deletingPathExtension().appendingPathExtension("png"))
        do {
            try screenshotService.save(image, to: url)
            logger.info("Screenshot saved to: \(url.lastPathComponent)")
            return url
        } catch {
            notificationService.sendScreenshotFailedNotification(error: error)
            logger.error("Failed to save screenshot: \(error.localizedDescription)")
            return nil
        }
    }

    /// Starts a new recording session
    func startRecording() async {
        guard canStartRecording else {
            logger.warning("Cannot start recording: no content selected or already recording")
            return
        }

        // Dismiss the recording overlay if it's still visible
        recordingOverlay.dismiss()

        if settings.isAudioOnly {
            await startAudioOnlyRecording()
            return
        }

        do {
            state = .recording
            audioOnlyDestination = nil
            lastError = nil

            logger.info("Starting recording sequence...")

            // Stop any active live preview before starting recording
            logger.info("Stopping any active live preview...")
            await previewService.stopPreview()
            logger.info("Live preview stopped")

            // Determine video size from filter
            if let filter = selectedContentFilter {
                videoSize = await getContentSize(from: filter)
            }
            logger.info("Video size: \(self.videoSize.width)x\(self.videoSize.height)")

            // Access security-scoped output directory before writing
            _ = settings.startAccessingOutputDirectory()

            // Setup asset writer
            let outputURL = settings.generateOutputURL()
            try assetWriter.setup(url: outputURL, settings: settings, videoSize: videoSize)
            try assetWriter.startWriting()
            logger.info("AssetWriter ready")

            // Start camera for Presenter Overlay before capture so the system detects it.
            // The camera has to be running before the SCStream starts, which is earlier than
            // the engine's own permission checks, so camera access is verified here instead.
            if settings.presenterOverlayEnabled {
                guard await permissionService.requestCameraPermission() else {
                    throw CaptureError.cameraPermissionDenied
                }

                await cameraSession.start(deviceID: settings.selectedCameraID)
            }

            // Start capture with the calculated video size
            logger.info("Starting capture engine...")
            // Show the area's controls before capture starts: Grably's windows are left
            // out of the recording from the window list taken at the start, so the bar must
            // already exist in case it has to sit inside the recorded area
            if isAreaSelection, let screenRect = selectedScreenRect, let screen = selectedScreen {
                areaRecordingControls.show(around: screenRect, on: screen, viewModel: self)
            }

            try await captureEngine.startCapture(with: settings, videoSize: videoSize, sourceRect: selectedSourceRect)

            // Re-show the area selection border now that capture has started
            if isAreaSelection, let screenRect = selectedScreenRect {
                selectionBorderFrame.show(screenRect: screenRect)
            }

            // Created after capture started, so it is not in the list of Grably windows
            // left out of the recording
            if settings.showKeystrokes, let screen = selectedScreen ?? NSScreen.main,
               !keystrokeOverlay.start(on: screen) {
                toast.show(.init(
                    style: .warning, title: "Keystrokes need Accessibility access",
                    detail: "Allow Grably in System Settings, then record again"))
            }

            // Start timer
            startTimer()

            logger.info("Recording started")

        } catch {
            state = .idle
            lastError = error
            cameraSession.stop()
            selectionBorderFrame.dismiss()
            areaRecordingControls.dismiss()

            // The writer may already be set up and holding an empty output file. Cancel it
            // before releasing the output directory, since that is where the file lives.
            assetWriter.cancel()
            settings.stopAccessingOutputDirectory()

            // lastError has no UI representation, so every start failure has to be surfaced
            // as a notification - otherwise the record button silently does nothing.
            notificationService.sendRecordingStartFailedNotification(error: error)

            // The selection points at a display that is gone, so drop it. The next recording
            // attempt then opens the picker instead of failing the same way again.
            if error as? CaptureError == .selectedDisplayDisconnected {
                await resetSelection()
            }

            logger.error("Failed to start recording: \(error.localizedDescription)")
        }
    }

    /// Starts recording system audio and/or microphone without any video
    private func startAudioOnlyRecording() async {
        do {
            state = .recording
            lastError = nil

            await previewService.stopPreview()

            _ = settings.startAccessingOutputDirectory()

            // Record losslessly to a temporary movie, then mix and encode it to the
            // chosen format when the recording stops.
            audioOnlyDestination = (
                settings.generateOutputURL(audioOnly: true),
                settings.audioOnlyFormat,
                settings.limitFileSize ? settings.fileSizeLimitMB : nil
            )
            let intermediateURL = FileManager.default.temporaryDirectory
                .appending(path: "Grably-\(UUID().uuidString).mov")
            try assetWriter.setup(url: intermediateURL, settings: settings, videoSize: .zero, includesVideo: false)
            try assetWriter.startWriting()

            try await captureEngine.startAudioOnlyCapture(with: settings)

            startTimer()
            logger.info("Audio-only recording started")
        } catch {
            state = .idle
            audioOnlyDestination = nil
            lastError = error
            assetWriter.cancel()
            settings.stopAccessingOutputDirectory()
            notificationService.sendRecordingStartFailedNotification(error: error)
            logger.error("Failed to start audio-only recording: \(error.localizedDescription)")
        }
    }

    /// Stops the current recording session
    func stopRecording(copyToClipboard: Bool = false) async {
        guard isRecording else { return }

        state = .stopping
        stopTimer()
        selectionBorderFrame.dismiss()
        areaRecordingControls.dismiss()
        keystrokeOverlay.stop()

        do {
            // Stop capture and camera session
            try await captureEngine.stopCapture()
            cameraSession.stop()
            isPresenterOverlayActive = false

            // Finalize file
            var (outputURL, videoFrameCount) = try await assetWriter.finishWriting()

            let wasAudioOnly = audioOnlyDestination != nil
            // The recording before any compact copy or split, which is what gets transcribed
            var fullQualityURL: URL? = wasAudioOnly ? nil : outputURL
            if let destination = audioOnlyDestination {
                audioOnlyDestination = nil
                outputURL = await exportAudioOnlyRecording(
                    from: outputURL,
                    to: destination.url,
                    format: destination.format,
                    sizeLimitMB: destination.sizeLimitMB
                )
                // Transcribe the full-quality file, not a compact copy
                if FileManager.default.fileExists(atPath: destination.url.path(percentEncoded: false)) {
                    fullQualityURL = destination.url
                }
            }

            state = .idle
            recordingDuration = 0

            let wasGIF = recordsGIF && !wasAudioOnly
            recordsGIF = false
            if wasGIF, videoFrameCount > 0 {
                outputURL = await exportGIF(from: outputURL)
            }

            if !wasAudioOnly, !wasGIF, videoFrameCount > 0, settings.limitFileSize {
                outputURL = settings.sizeLimitStrategy == .split
                    ? await splitIfNeeded(outputURL, sizeLimitMB: settings.fileSizeLimitMB)
                    : await compactVideoCopyIfNeeded(of: outputURL, sizeLimitMB: settings.fileSizeLimitMB)
            }

            logger.info("Recording stopped and saved to: \(outputURL.lastPathComponent)")

            // Brief delay to ensure screen sharing mode has fully stopped before sending notification
            try? await Task.sleep(for: .milliseconds(100))

            // Send notification. The file is kept either way - an audio-only recording is
            // still worth more than a deleted one - but the user has to be told about it.
            if videoFrameCount == 0 && !wasAudioOnly {
                logger.error("Recording contains no video frames: \(outputURL.lastPathComponent)")
                notificationService.sendRecordingMissingVideoNotification(fileURL: outputURL)
            } else {
                notificationService.sendRecordingSavedNotification(fileURL: outputURL)
            }
            backgroundTaskIndicator.complete("Saved: \(outputURL.lastPathComponent)", fileURL: outputURL)

            if copyToClipboard {
                copyFileToClipboard(outputURL)
            }

            if !wasGIF {
                await transcribeIfSpeech(fullQualityURL ?? outputURL)
            }

            settings.stopAccessingOutputDirectory()

        } catch {
            state = .idle
            audioOnlyDestination = nil
            recordsGIF = false
            lastError = error
            assetWriter.cancel()
            settings.stopAccessingOutputDirectory()
            notificationService.sendRecordingFailedNotification(error: error)
            logger.error("Failed to stop recording: \(error.localizedDescription)")
        }
    }

    /// Writes a transcript beside a recording that has speech in it. Recordings without
    /// speech, such as music, are checked first and skipped.
    private func transcribeIfSpeech(_ url: URL) async {
        guard settings.transcribeSpeech else { return }
        guard #available(macOS 26, *) else { return }

        let indicator = backgroundTaskIndicator
        indicator.begin("Checking for speech", fileName: url.lastPathComponent)
        defer { indicator.end() }

        do {
            let (speech, total) = try await SpeechTranscription.speechDuration(in: url)
            guard SpeechTranscription.hasEnoughSpeech(speech: speech, total: total) else {
                logger.info("Not transcribing \(url.lastPathComponent): \(Int(speech)) s of speech in \(Int(total)) s")
                return
            }

            indicator.begin("Transcribing", fileName: url.lastPathComponent)
            let segments = try await SpeechTranscription.transcribe(
                url, locale: await SpeechTranscription.locale(), duration: total
            ) { fraction in
                Task { @MainActor in indicator.update(fraction: fraction) }
            }
            guard !segments.isEmpty else { return }

            let transcriptURL = SettingsStore.availableURL(for: url.deletingPathExtension().appendingPathExtension("txt"))
            try SpeechTranscription.text(for: segments, title: url.lastPathComponent)
                .write(to: transcriptURL, atomically: true, encoding: .utf8)
            logger.info("Saved transcript: \(transcriptURL.lastPathComponent)")
            toast.show(.init(style: .success, title: "Transcript saved", detail: transcriptURL.lastPathComponent))
        } catch {
            logger.error("Failed to transcribe \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// Converts the lossless intermediate file to the chosen format and returns the file to
    /// hand to the user.
    ///
    /// With a size limit, a recording over it also gets a compact AAC copy that fits, and
    /// that copy is returned; the full-quality file is kept beside it. If conversion fails,
    /// the intermediate recording is moved to the output folder as-is instead, so a failed
    /// conversion never loses the recording.
    private func exportAudioOnlyRecording(
        from intermediateURL: URL,
        to destinationURL: URL,
        format: AudioOnlyFormat,
        sizeLimitMB: Int?
    ) async -> URL {
        do {
            let indicator = backgroundTaskIndicator
            indicator.begin("Saving audio as \(format.fileExtension.uppercased())", fileName: destinationURL.lastPathComponent)
            defer { indicator.end() }
            try await AudioOnlyExporter.export(from: intermediateURL, to: destinationURL, format: format) { fraction in
                Task { @MainActor in indicator.update(fraction: fraction) }
            }

            var resultURL = destinationURL
            if let sizeLimitMB, settings.sizeLimitStrategy == .split {
                resultURL = await splitIfNeeded(destinationURL, sizeLimitMB: sizeLimitMB)
            } else if let sizeLimitMB {
                resultURL = await compactCopyIfNeeded(
                    of: destinationURL, from: intermediateURL, sizeLimitMB: sizeLimitMB)
            }

            try? FileManager.default.removeItem(at: intermediateURL)
            return resultURL
        } catch {
            logger.error("Audio conversion failed, keeping lossless original: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: destinationURL)
            let fallbackURL = SettingsStore.availableURL(
                for: destinationURL.deletingPathExtension().appendingPathExtension("mov"))
            do {
                try FileManager.default.moveItem(at: intermediateURL, to: fallbackURL)
                return fallbackURL
            } catch {
                logger.error("Could not move audio recording to output folder: \(error.localizedDescription)")
                return intermediateURL
            }
        }
    }

    /// Makes a compact copy of an audio recording that is over the size limit.
    /// - Returns: The compact copy, or the original if it already fits or compression failed.
    private func compactCopyIfNeeded(of fileURL: URL, from intermediateURL: URL, sizeLimitMB: Int) async -> URL {
        let maxBytes = sizeLimitMB * 1_000_000
        let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > maxBytes else { return fileURL }

        let baseName = fileURL.deletingPathExtension().lastPathComponent
        let compactURL = SettingsStore.availableURL(
            for: fileURL.deletingLastPathComponent().appending(path: "\(baseName) (under \(sizeLimitMB) MB).m4a"))

        do {
            let indicator = backgroundTaskIndicator
            indicator.begin("Compressing to under \(sizeLimitMB) MB", fileName: compactURL.lastPathComponent)
            defer { indicator.end() }
            let fits = try await AudioOnlyExporter.exportCompact(
                from: intermediateURL, to: compactURL, maxBytes: maxBytes
            ) { fraction, pass in
                Task { @MainActor in indicator.update(fraction: fraction, pass: pass) }
            }
            if !fits {
                logger.warning("Recording is too long to fit \(sizeLimitMB) MB even at the lowest quality")
            }
            return compactURL
        } catch {
            logger.error("Failed to create compact copy: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: compactURL)
            return fileURL
        }
    }

    /// Splits a recording that is over the size limit into full-quality parts beside it. The
    /// original is kept.
    /// - Returns: The first part, or the original if it already fits or splitting failed.
    private func splitIfNeeded(_ fileURL: URL, sizeLimitMB: Int) async -> URL {
        let indicator = backgroundTaskIndicator
        indicator.begin("Splitting into parts under \(sizeLimitMB) MB", fileName: fileURL.lastPathComponent)
        defer { indicator.end() }
        do {
            let parts = try await FileSplitter.split(fileURL, maxBytes: sizeLimitMB * 1_000_000) { fraction in
                Task { @MainActor in indicator.update(fraction: fraction) }
            }
            if !parts.isEmpty {
                logger.info("Split recording into \(parts.count) parts")
            }
            return parts.first ?? fileURL
        } catch {
            logger.error("Failed to split recording: \(error.localizedDescription)")
            return fileURL
        }
    }

    /// Makes a compact MP4 copy of a video recording that is over the size limit. The
    /// original is kept; audio is copied untouched and only the video is re-encoded.
    /// - Returns: The compact copy, or the original if it already fits or compression failed.
    private func compactVideoCopyIfNeeded(of fileURL: URL, sizeLimitMB: Int) async -> URL {
        let maxBytes = sizeLimitMB * 1_000_000
        let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > maxBytes else { return fileURL }

        let baseName = fileURL.deletingPathExtension().lastPathComponent
        let compactURL = SettingsStore.availableURL(
            for: fileURL.deletingLastPathComponent().appending(path: "\(baseName) (under \(sizeLimitMB) MB).mp4"))

        do {
            let indicator = backgroundTaskIndicator
            indicator.begin("Compressing to under \(sizeLimitMB) MB", fileName: compactURL.lastPathComponent)
            defer { indicator.end() }
            let fits = try await VideoSizeCompressor.compress(
                from: fileURL, to: compactURL, maxBytes: maxBytes
            ) { fraction, pass in
                Task { @MainActor in indicator.update(fraction: fraction, pass: pass) }
            }
            guard fits else {
                logger.warning("Could not fit recording under \(sizeLimitMB) MB")
                return fileURL
            }
            return compactURL
        } catch {
            logger.error("Failed to create compact video copy: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: compactURL)
            return fileURL
        }
    }

    /// Resets the capture selection, removing the border frame and clearing state
    ///
    /// Covers both area and picker selections, so the capture engine's filter is cleared
    /// alongside the view model's - otherwise the engine keeps a filter the UI no longer shows.
    func resetSelection() async {
        selectedSourceRect = nil
        selectedScreenRect = nil
        selectedScreen = nil
        selectedContentFilter = nil
        captureEngine.clearSelection()
        selectionBorderFrame.dismiss()
        recordingOverlay.dismiss()
        await previewService.stopPreview()
        previewService.clearPreview()
    }

    /// Starts the live preview stream (call when menu bar window opens)
    func startPreview() async {
        guard !isRecording else { return }
        await previewService.startPreview()
    }

    /// Stops the live preview stream (call when menu bar window closes)
    func stopPreview() async {
        await previewService.stopPreview()
    }

    // MARK: - Timer Management

    private func startTimer() {
        recordingClock = RecordingClock()
        recordingDuration = 0

        recordingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateRecordingDuration()
            }
        }
    }

    private func updateRecordingDuration() {
        guard let recordingClock else { return }
        recordingDuration = recordingClock.elapsed()
    }

    private func stopTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordingClock = nil
    }

    // MARK: - Helper Methods

    private func copyFileToClipboard(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
    }

    private func getContentSize(from filter: SCContentFilter) async -> CGSize {
        // The sourceRect is already snapped to even pixel counts in presentAreaSelection().
        CaptureSizeCalculator.videoSize(
            for: filter,
            sourceRect: selectedSourceRect,
            useNativeResolution: settings.captureNativeResolution
        )
    }
}

// MARK: - CaptureEngineDelegate

extension RecorderViewModel: CaptureEngineDelegate {

    func captureEngine(_ engine: CaptureEngine, didUpdateFilter filter: SCContentFilter) {
        // Clear any area selection (picker and area selections are mutually exclusive)
        selectedSourceRect = nil
        selectedScreenRect = nil
        selectedScreen = nil
        selectionBorderFrame.dismiss()

        selectedContentFilter = filter
        logger.info("Content filter updated")

        // Capture a static thumbnail for the preview
        Task {
            await previewService.setContentFilter(filter)
        }

        if isScreenshotPendingSelection {
            isScreenshotPendingSelection = false
            Task {
                await captureScreenshot()
            }
            return
        }

        if isQuickCapturePending {
            isQuickCapturePending = false
            chooseQuickCapture()
            return
        }

        // Show the recording overlay. For picker selections there is no stored screen
        // (selectedScreen is nil), so the overlay positions itself below the status item.
        recordingOverlay.show(viewModel: self, screen: selectedScreen)
    }

    func captureEngine(_ engine: CaptureEngine, didStopWithError error: Error?) {
        // Check if user clicked "Stop Sharing" in the menu bar
        let isUserStopped = (error as? SCStreamError)?.code == .userStopped

        if let error, !isUserStopped {
            lastError = error
            logger.error("Capture stopped with error: \(error.localizedDescription)")
        }

        // Clean up if we were recording
        if isRecording {
            if isUserStopped {
                // User clicked "Stop Sharing" - gracefully save the recording
                logger.info("User stopped sharing via system UI, saving recording...")
                Task {
                    await stopRecording()
                }
            } else {
                // Stream error during recording - try to save what we have
                logger.warning("Stream stopped unexpectedly, attempting to save recording...")
                Task {
                    await stopRecording()
                }
            }
        }
    }

    func captureEngine(_ engine: CaptureEngine, systemAudioDidFailWith error: Error?) {
        // The video recording keeps running; only system audio is missing from the output
        logger.error("System audio capture failed: \(error?.localizedDescription ?? "unknown error")")
        notificationService.sendSystemAudioFailedNotification(error: error)
    }

    func captureEngine(_ engine: CaptureEngine, presenterOverlayDidChange isActive: Bool) {
        isPresenterOverlayActive = isActive
        logger.info("Presenter Overlay \(isActive ? "activated" : "deactivated")")
    }

    func captureEngineDidCancelPicker(_ engine: CaptureEngine) {
        logger.info("Picker was cancelled, clearing selection and preview")

        // Clear the selected content filter
        selectedContentFilter = nil
        isScreenshotPendingSelection = false
        isQuickCapturePending = false

        // Dismiss the overlay if it was shown after a previous selection
        recordingOverlay.dismiss()

        // Stop and clear the preview
        Task {
            await previewService.stopPreview()
            previewService.clearPreview()
        }
    }
}

// MARK: - PreviewServiceDelegate

extension RecorderViewModel: PreviewServiceDelegate {

    func previewServiceDidStopByUser(_ service: PreviewService) {
        logger.info("User stopped sharing via system UI, clearing selection")

        // Clear the selection
        selectedContentFilter = nil

        // Clear the content filter in capture engine and deactivate picker
        captureEngine.clearSelection()
        captureEngine.deactivatePicker()
    }
}

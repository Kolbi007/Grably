//
//  MenuBarView.swift
//  Grably
//
//  Created by Joshua Sattler on 29.01.26.
//

import SwiftUI
import ScreenCaptureKit

/// The main menu bar interface for Grably
struct MenuBarView: View {
    @Bindable var viewModel: RecorderViewModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var currentPreview: NSImage?

    private var isRecording: Bool { viewModel.isRecording }
    private var isAudioOnly: Bool { viewModel.settings.isAudioOnly }
    private var recentPreview: CapturePreview? { viewModel.backgroundTaskIndicator.recentPreview }

    var body: some View {
        VStack(spacing: 0) {
            // Permission status banner (only when idle)
            if !isRecording,
               viewModel.permissionService.screenRecordingState != .granted ||
                (viewModel.settings.captureMicrophone && viewModel.permissionService.microphoneState != .granted) ||
                (!isAudioOnly && viewModel.settings.presenterOverlayEnabled && viewModel.permissionService.cameraState != .granted) {
                PermissionStatusBanner(
                    permissionService: viewModel.permissionService,
                    showMicrophonePermission: viewModel.settings.captureMicrophone,
                    showCameraPermission: !isAudioOnly && viewModel.settings.presenterOverlayEnabled
                )
                MenuBarDivider()
            }

            // Right after something was saved, offer to show it before anything else
            if let recentFile = viewModel.backgroundTaskIndicator.recentlySavedFile {
                RecentFileButton(fileURL: recentFile) {
                    NSWorkspace.shared.activateFileViewerSelecting([recentFile])
                    dismiss()
                }
            }

            if isRecording {
                RecordingButton(
                    duration: viewModel.formattedDuration,
                    isPaused: viewModel.isPaused,
                    pauseAction: { viewModel.togglePause() },
                    action: {
                        Task {
                            await viewModel.stopRecording()
                        }
                    }
                )
                .padding(.top, 8)
            } else {
                // Pick what to capture; what to make of it is asked on screen
                QuickTargetButtons { target in
                    afterDismiss { await viewModel.quickCapture(of: target) }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 4)

                VStack(spacing: 2) {
                    MenuBarActionButton(title: "Scrolling Screenshot", systemImage: "arrow.down.doc") {
                        afterDismiss { await viewModel.scrollingScreenshot() }
                    }

                    MenuBarActionButton(title: "Copy Text", systemImage: "text.viewfinder") {
                        afterDismiss { await viewModel.recognizeTextInArea() }
                    }

                    MenuBarDivider()

                    MenuBarActionButton(title: "Record Audio Only", systemImage: "waveform.circle", accentColor: .green) {
                        dismiss()
                        Task {
                            await viewModel.toggleAudioRecording()
                        }
                    }
                }
            }

            if let activity = viewModel.backgroundTaskIndicator.activity {
                BackgroundTaskRow(
                    title: activity.title,
                    fraction: activity.fraction,
                    detail: viewModel.backgroundTaskIndicator.progressText
                )
            }

            // The latest capture, when there is one
            if let recentPreview, let recentFile = viewModel.backgroundTaskIndicator.recentlySavedFile {
                MenuBarDivider()
                RecentCapturePreviewView(preview: recentPreview, fileURL: recentFile) {
                    NSWorkspace.shared.open(recentFile)
                    dismiss()
                }
            }

            MenuBarDivider()

            // Everything else stays folded away until asked for
            MenuBarExpandableSection(title: "More") {
                moreOptions
            }

            MenuBarDivider()

            // Bottom Actions
            HStack(spacing: 4) {
                MenuBarIconButton(title: "Open Output Folder", systemImage: "folder") {
                    let settings = viewModel.settings
                    let didStart = settings.startAccessingOutputDirectory()
                    defer {
                        if didStart {
                            settings.stopAccessingOutputDirectory()
                        }
                    }
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: settings.outputDirectory.path)
                }

                MenuBarIconButton(title: "Settings", systemImage: "gear") {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    openWindow(id: SettingsView.windowID)
                }

                Spacer()

                MenuBarIconButton(title: "Quit Grably", systemImage: "power") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .frame(width: 320)
        .background(.ultraThinMaterial)
        .onAppear {
            // Right after saving, a click on the icon shows the file instead of the menu
            if viewModel.backgroundTaskIndicator.revealRecentFile() {
                dismiss()
            }
        }
    }
}

extension MenuBarView {
    /// Closes the menu first, so it is not in the capture
    /// Closes the menu, then runs the capture once the menu is gone from the screen
    private func afterDismiss(_ capture: @escaping @MainActor () async -> Void) {
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            await capture()
        }
    }

    @ViewBuilder
    private var moreOptions: some View {
        // Recording mode for the record shortcut and the settings shown below
        Picker("Recording Mode", selection: Bindable(viewModel.settings).recordingMode) {
            ForEach(RecordingMode.allCases) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .disabled(isRecording)

        if !isAudioOnly {
            ContentSelectionButton(viewModel: viewModel) { dismiss() }
                .disabled(isRecording)

            if viewModel.hasContentSelected {
                PreviewThumbnailView(
                    previewImage: currentPreview,
                    isLivePreviewActive: viewModel.previewService.isCapturing,
                    onStartLivePreview: {
                        Task {
                            await viewModel.startPreview()
                        }
                    },
                    onStopLivePreview: {
                        Task {
                            await viewModel.stopPreview()
                        }
                    }
                )
                .onChange(of: viewModel.previewService.previewImage) { _, newImage in
                    currentPreview = newImage
                }
                .onAppear {
                    currentPreview = viewModel.previewService.previewImage
                }

                Button {
                    Task {
                        await viewModel.resetSelection()
                    }
                } label: {
                    Text("Reset Selection")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(.gray.opacity(0.15), in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .disabled(isRecording)
            }
        }

        Group {
            if !isAudioOnly {
                VideoSettingsSection(settings: viewModel.settings)

                PresenterOverlaySettingsSection(
                    settings: viewModel.settings,
                    cameraDeviceService: viewModel.cameraDeviceService,
                    permissionService: viewModel.permissionService
                )
            }

            AudioSettingsSection(
                settings: viewModel.settings,
                audioDeviceService: viewModel.audioDeviceService
            )
        }
        .disabled(isRecording)
    }
}

// MARK: - Menu Bar Icon Button

/// A compact icon-only button for the bottom row of the menu
struct MenuBarIconButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 24)
                .background(.gray.opacity(isHovered ? 0.2 : 0), in: .rect(cornerRadius: 5))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Menu Bar Action Button

/// A styled action button for menu bar window with hover effect
struct MenuBarActionButton: View {
    let title: String
    var systemImage: String?
    var accentColor: Color = .primary
    var isDisabled: Bool = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let systemImage {
                    ZStack {
                        Circle()
                            .fill(.gray.opacity(0.2))
                            .frame(width: 24, height: 24)

                        Image(systemName: systemImage)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(isDisabled ? Color.gray.opacity(0.3) : accentColor.opacity(0.8))
                    }
                }
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isDisabled ? Color.gray.opacity(0.5) : Color.primary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isHovered && !isDisabled ? accentColor.opacity(0.1) : .clear)
                .padding(.horizontal, 4)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Content Selection Button

/// A split button that triggers the active content selection mode, with a dropdown chevron to switch modes.
/// The left portion triggers the action; the right chevron opens a dropdown to change the mode.
/// Styled consistently with other menu bar rows.
struct ContentSelectionButton: View {
    let viewModel: RecorderViewModel
    var onDismissPanel: (() -> Void)?
    @AppStorage(ContentSelectionMode.storageKey) private var mode: ContentSelectionMode = .pickContent
    @State private var isDropdownExpanded = false
    @State private var isMainHovered = false
    @State private var isChevronHovered = false

    /// Whether content has been selected via the currently active mode
    private var hasActiveSelection: Bool {
        switch mode {
        case .pickContent:
            viewModel.hasContentSelected && !viewModel.isAreaSelection
        case .selectArea:
            viewModel.isAreaSelection
        }
    }

    private var buttonLabel: String {
        hasActiveSelection ? "Change \(mode.label.split(separator: " ").last, default: "Content")..." : "\(mode.label)..."
    }

    var body: some View {
        VStack(spacing: 0) {
            // Main button row
            HStack(spacing: 0) {
                // Left: action button
                Button {
                    triggerAction()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(hasActiveSelection ? .blue.opacity(0.8) : .gray.opacity(0.2))
                                .frame(width: 24, height: 24)

                            Image(systemName: mode.icon)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(hasActiveSelection ? .white : .primary)
                        }

                        Text(buttonLabel)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)

                        Spacer()
                    }
                    .padding(.leading, 12)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isMainHovered = hovering
                }

                // Right: chevron dropdown toggle
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isDropdownExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isDropdownExpanded ? 90 : 0))
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 12)
                .onHover { hovering in
                    isChevronHovered = hovering
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill((isMainHovered || isChevronHovered) ? .gray.opacity(0.1) : .clear)
                    .padding(.horizontal, 4)
            )

            // Dropdown options
            if isDropdownExpanded {
                VStack(spacing: 0) {
                    DeviceRow(
                        name: ContentSelectionMode.pickContent.label,
                        icon: ContentSelectionMode.pickContent.icon,
                        isSelected: mode == .pickContent
                    ) {
                        mode = .pickContent
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isDropdownExpanded = false
                        }
                    }

                    DeviceRow(
                        name: ContentSelectionMode.selectArea.label,
                        icon: ContentSelectionMode.selectArea.icon,
                        isSelected: mode == .selectArea
                    ) {
                        mode = .selectArea
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isDropdownExpanded = false
                        }
                    }
                }
                .padding(.leading, 12)
                .background(.quaternary.opacity(0.3))
            }
        }
    }

    private func triggerAction() {
        switch mode {
        case .pickContent:
            viewModel.presentPicker()
        case .selectArea:
            onDismissPanel?()
            Task {
                await viewModel.presentAreaSelection()
            }
        }
    }
}

// MARK: - Permission Status Banner

/// A banner showing missing permissions with buttons to open System Settings
struct PermissionStatusBanner: View {
    let permissionService: PermissionService
    let showMicrophonePermission: Bool
    let showCameraPermission: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Permissions Required")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            if permissionService.screenRecordingState != .granted {
                PermissionRow(
                    title: "Screen Recording",
                    isGranted: false
                ) {
                    permissionService.openScreenRecordingSettings()
                }
            }

            if showMicrophonePermission && permissionService.microphoneState != .granted {
                PermissionRow(
                    title: "Microphone",
                    isGranted: false
                ) {
                    permissionService.openMicrophoneSettings()
                }
            }

            if showCameraPermission && permissionService.cameraState != .granted {
                PermissionRow(
                    title: "Camera",
                    isGranted: false
                ) {
                    permissionService.openCameraSettings()
                }
            }
        }
        .padding(.bottom, 8)
    }
}

/// A single permission row with status and action button
struct PermissionRow: View {
    let title: String
    let isGranted: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isGranted ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(isGranted ? .green : .red)
                    .font(.system(size: 12))

                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)

                Spacer()

                if !isGranted {
                    Text("Open Settings")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isHovered ? .gray.opacity(0.1) : .clear)
                .padding(.horizontal, 4)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Preview

#Preview {
    MenuBarView(viewModel: RecorderViewModel())
}

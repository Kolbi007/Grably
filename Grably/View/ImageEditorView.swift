//
//  ImageEditorView.swift
//  Grably
//
//  Copyright 2026 Kolbi007. Licensed under FSL-1.1-MIT, see LICENSE.md.
//

import SwiftUI

/// The screenshot editor: tools along the top, the image below to draw on
struct ImageEditorView: View {
    let model: ImageEditorModel
    let onFinish: (ScreenshotAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ImageEditorToolbar(model: model, onFinish: onFinish)
            Divider()
            ImageEditorCanvas(model: model)
                .padding()
                .background(.black.opacity(0.25))
        }
        .frame(minWidth: 640, minHeight: 360)
    }
}

private struct ImageEditorToolbar: View {
    @Bindable var model: ImageEditorModel
    let onFinish: (ScreenshotAction) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Picker("Tool", selection: $model.tool) {
                ForEach(AnnotationTool.allCases) { tool in
                    Label(tool.label, systemImage: tool.systemImage)
                        .help(tool.label)
                        .tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            HStack(spacing: 4) {
                ForEach(AnnotationColor.allCases) { color in
                    Button(color.rawValue.capitalized) {
                        model.color = color
                    }
                    .buttonStyle(ColorSwatchStyle(color: Color(nsColor: color.nsColor), isSelected: model.color == color))
                    .help(color.rawValue.capitalized)
                }
            }
            .opacity(model.tool == .redact ? 0.3 : 1)
            .disabled(model.tool == .redact)

            Button("Undo", systemImage: "arrow.uturn.backward", action: model.undo)
                .keyboardShortcut("z")
                .disabled(!model.canUndo)

            Spacer()

            Button("Pin", systemImage: "pin") { onFinish(.pin) }
                .keyboardShortcut("p")
            Button("Copy", systemImage: "doc.on.doc") { onFinish(.copy) }
                .keyboardShortcut("c")
            Button("Save", systemImage: "square.and.arrow.down") { onFinish(.save) }
                .keyboardShortcut("s")
                .buttonStyle(.borderedProminent)
        }
        .padding(10)
    }
}

private struct ColorSwatchStyle: ButtonStyle {
    let color: Color
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        Circle()
            .fill(color)
            .frame(width: 18, height: 18)
            .overlay {
                Circle().strokeBorder(.primary.opacity(isSelected ? 0.9 : 0.2), lineWidth: isSelected ? 2 : 1)
            }
            .padding(2)
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
    }
}

/// The image, fitted to the window, with the mark being dragged out drawn over it
private struct ImageEditorCanvas: View {
    @Bindable var model: ImageEditorModel
    @State private var dragStart: CGPoint?
    @State private var dragEnd: CGPoint?
    @FocusState private var isTypingText: Bool

    var body: some View {
        GeometryReader { proxy in
            let layout = FitLayout(imageSize: model.imageSize, in: proxy.size)

            ZStack(alignment: .topLeading) {
                Image(decorative: model.rendered, scale: 1)
                    .resizable()
                    .frame(width: layout.rect.width, height: layout.rect.height)
                    .offset(x: layout.rect.minX, y: layout.rect.minY)

                // The mark being dragged out, until it is let go and drawn into the image
                Canvas { context, _ in
                    guard let dragStart, let dragEnd,
                          let kind = model.annotationKind(from: dragStart, to: dragEnd) else { return }
                    drawDraft(kind, in: &context, layout: layout)
                }
                .allowsHitTesting(false)

                if let point = model.pendingTextPoint {
                    let viewPoint = layout.viewPoint(point)
                    TextField("Text", text: $model.pendingText)
                        .textFieldStyle(.plain)
                        .font(.system(size: AnnotationRenderer.fontSize(for: model.imageSize) * layout.scale, weight: .bold))
                        .foregroundStyle(Color(nsColor: model.color.nsColor))
                        .frame(minWidth: 120)
                        .fixedSize()
                        .padding(2)
                        .background(.black.opacity(0.15))
                        .offset(x: viewPoint.x, y: viewPoint.y)
                        .focused($isTypingText)
                        .onSubmit(model.commitText)
                        .onExitCommand { model.pendingTextPoint = nil; model.pendingText = "" }
                        .onAppear { isTypingText = true }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragStart == nil {
                            model.commitText()
                            dragStart = layout.imagePoint(value.startLocation)
                        }
                        dragEnd = layout.imagePoint(value.location)
                    }
                    .onEnded { value in
                        let start = layout.imagePoint(value.startLocation)
                        let end = layout.imagePoint(value.location)
                        if model.tool == .text {
                            model.pendingTextPoint = start
                        } else if let kind = model.annotationKind(from: start, to: end) {
                            model.add(kind)
                        }
                        dragStart = nil
                        dragEnd = nil
                    }
            )
        }
    }

    private func drawDraft(_ kind: Annotation.Kind, in context: inout GraphicsContext, layout: FitLayout) {
        let color = Color(nsColor: model.color.nsColor)
        let lineWidth = AnnotationRenderer.lineWidth(for: model.imageSize) * layout.scale

        switch kind {
        case let .arrow(from, to):
            var path = Path()
            path.move(to: layout.viewPoint(from))
            path.addLine(to: layout.viewPoint(to))
            context.stroke(path, with: .color(color), style: .init(lineWidth: lineWidth, lineCap: .round))
        case let .rectangle(rect):
            context.stroke(Path(roundedRect: layout.viewRect(rect), cornerRadius: lineWidth), with: .color(color), lineWidth: lineWidth)
        case let .highlight(rect):
            context.fill(Path(layout.viewRect(rect)), with: .color(color.opacity(0.4)))
        case let .redact(rect):
            context.fill(Path(layout.viewRect(rect)), with: .color(.gray.opacity(0.6)))
            context.stroke(Path(layout.viewRect(rect)), with: .color(.white), style: .init(lineWidth: 1, dash: [4, 3]))
        case .text:
            break
        }
    }
}

/// Where the fitted image sits in the canvas, and conversions between its pixels and the view
private struct FitLayout {
    let rect: CGRect
    /// View points per image pixel
    let scale: Double

    init(imageSize: CGSize, in container: CGSize) {
        // Never enlarge past the image's pixels
        scale = min(container.width / imageSize.width, container.height / imageSize.height, 1)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        rect = CGRect(
            x: (container.width - size.width) / 2, y: (container.height - size.height) / 2,
            width: size.width, height: size.height)
    }

    func imagePoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - rect.minX) / scale, y: (point.y - rect.minY) / scale)
    }

    func viewPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: rect.minX + point.x * scale, y: rect.minY + point.y * scale)
    }

    func viewRect(_ rect: CGRect) -> CGRect {
        CGRect(origin: viewPoint(rect.origin), size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }
}

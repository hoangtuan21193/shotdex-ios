import CoreImage
import ShotDexKit
import SwiftUI

/// The watermark's words, written here (Mac has no signature editor yet):
/// one text layer, its name the text itself.
struct MacExportWatermarkEditor: View {
    let store: SignaturePresetStore
    @Binding var presetID: UUID?
    /// Saving words turns the stamp on: that is why they were written.
    @Binding var isEnabled: Bool
    @Binding var isPresented: Bool
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Watermark Text", comment: "Mac export: the watermark editor's title").font(.system(size: 13, weight: .semibold))
            TextField(String(localized: "© 2026 Your Name", comment: "Mac export: watermark text placeholder"), text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .accessibilityIdentifier("export.watermarkField")
                .onSubmit(save)
            Text("Tokens like {camera} or {date} are filled in for each photo.", comment: "Mac export: the watermark text takes tokens")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(String(localized: "Save", comment: "Mac export: keep the watermark text"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("export.watermarkSave")
            }
        }
        .padding(16)
        .onAppear {
            text = store.presets.first { $0.id == presetID }?.layers.first { $0.kind == .text }?.text ?? ""
        }
    }

    private func save() {
        let words = text.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return }
        // Settings may have changed the presets since this sheet read them.
        store.reload()
        if var preset = store.presets.first(where: { $0.id == presetID }),
           let index = preset.layers.firstIndex(where: { $0.kind == .text }) {
            preset.layers[index].text = words
            if preset.layers.count == 1 { preset.name = words }
            store.upsert(preset)
        } else {
            var layer = PhotoOverlay(kind: .text)
            layer.text = words
            let preset = SignaturePreset(name: words, createdAt: Date(), layers: [layer])
            store.upsert(preset)
            presetID = preset.id
        }
        isEnabled = true
        isPresented = false
    }
}

/// The token chips: as many to a line as fit.
struct MacExportChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 260
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return CGSize(width: min(width, widest), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

struct MacExportChipStyle: ButtonStyle {
    /// The board's token pill.
    static let radius: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12))
            .foregroundStyle(MacTheme.Editor.label)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(configuration.isPressed ? MacTheme.Editor.pressed : MacTheme.Editor.fill,
                        in: RoundedRectangle(cornerRadius: Self.radius))
            .contentShape(RoundedRectangle(cornerRadius: Self.radius))
    }
}

enum MacExportWords {
    #if DEBUG
    /// `-ShotDexExportTest` cleared the remembered choices this launch.
    @MainActor static var testWasReset = false
    #endif

    static func anchor(_ anchor: WatermarkAnchor) -> String {
        switch anchor {
        case .topLeft: String(localized: "Top Left", comment: "Watermark placement")
        case .top: String(localized: "Top", comment: "Watermark placement")
        case .topRight: String(localized: "Top Right", comment: "Watermark placement")
        case .left: String(localized: "Left", comment: "Watermark placement")
        case .center: String(localized: "Center", comment: "Watermark placement")
        case .right: String(localized: "Right", comment: "Watermark placement")
        case .bottomLeft: String(localized: "Bottom Left", comment: "Watermark placement")
        case .bottom: String(localized: "Bottom", comment: "Watermark placement")
        case .bottomRight: String(localized: "Bottom Right", comment: "Watermark placement")
        }
    }

    /// The watermark card's picture: the editor's frame, small, stamped.
    nonisolated static func card(_ preview: CGImage?, stamp: WatermarkStamp?) -> CGImage? {
        guard let preview else { return nil }
        var image = CIImage(cgImage: preview)
        let scale = min(1, 240 / max(image.extent.width, image.extent.height))
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        if let stamp { image = PhotoRenderService.applyWatermark(stamp, to: image) }
        return CIContext().createCGImage(image, from: image.extent.integral)
    }
}

/// One row of a section card (board: 30pt, label 13pt). A row with no title
/// gives its whole width to the control — a checkbox under the labels.
struct MacExportRow<Content: View>: View {
    let title: String
    let content: Content
    @Environment(\.macExportLabelWidth) private var labelWidth

    var body: some View {
        HStack(spacing: 8) {
            if !title.isEmpty {
                Text(title).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    .frame(width: labelWidth, alignment: .leading)
            }
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
    }
}

extension EnvironmentValues {
    /// The label column of the export sheet's rows: 100 left, 72 right.
    @Entry var macExportLabelWidth: CGFloat = 100
}

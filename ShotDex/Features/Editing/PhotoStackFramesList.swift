import SwiftUI

/// The Frames list of a combine screen (FS-01.09 §3b): every selected photo,
/// what became of it, and a tap to take it out or put it back. One view on
/// every device — collapsed in the iPhone panel, a column on the iPad and
/// the Duo.
struct PhotoStackFramesList: View {
    @Environment(\.theme) private var theme
    @Environment(AppDependencies.self) private var dependencies
    let model: PhotoStackModel
    /// Nil where the list is always open (a column); otherwise the header
    /// opens and closes it.
    var isExpanded: Binding<Bool>?
    /// Rows shown before the list scrolls, in a collapsible panel section.
    var visibleRowLimit: Int?

    /// Board `PH_StackExposures`: 48pt rows, five before the list scrolls.
    static let rowHeight: CGFloat = 48
    static let visibleRows = 5
    static let statusColumnWidth: CGFloat = 28
    static let thumbnailSize = CGSize(width: 48, height: 34)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if isExpanded?.wrappedValue ?? true {
                if let visibleRowLimit {
                    ScrollView {
                        rows
                    }
                    .frame(height: CGFloat(min(visibleRowLimit, model.frameRows.count)) * Self.rowHeight)
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    rows
                }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            if let isExpanded {
                Button {
                    withAnimation(AppTheme.Motion.standard) { isExpanded.wrappedValue.toggle() }
                } label: {
                    headerLabel
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(isExpanded.wrappedValue ? String(localized: "Expanded") : String(localized: "Collapsed"))
                .accessibilityHint(String(localized: "Shows or hides the list of frames", comment: "Frames list header: VoiceOver hint"))
            } else {
                // Always open (a column): a title, not a control — a
                // disabled button would draw it dimmed.
                headerLabel
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
            }

            if model.missingFrameCount > 0 {
                Button("Retry") { model.retryMissingFrames() }
                    .font(EditorTheme.rowLabel.weight(.semibold))
                    .foregroundStyle(model.isWorking ? theme.tools.dimText : .white)
                    .disabled(model.isWorking)
                    .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                    .accessibilityHint(String(localized: "Loads the frames that couldn't be downloaded again",
                                              comment: "Frames list: VoiceOver hint of Retry"))
            }
        }
    }

    private var headerLabel: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Text("Frames")
                .font(EditorTheme.rowLabel.weight(.semibold))
                .foregroundStyle(.white)
            Text(usedText)
                .font(EditorTheme.maskSubtitle)
                .foregroundStyle(theme.tools.secondaryText)
                .monospacedDigit()
            Spacer(minLength: 0)
            if let isExpanded {
                DisclosureChevron(.tool)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
            }
        }
        .frame(minHeight: AppTheme.Size.minTouch)
        .contentShape(Rectangle())
    }

    /// "6 of 8 used".
    private var usedText: String {
        String(localized: "\(model.usedFrameCount) of \(model.photos.count) used",
               comment: "Frames list header: frames going into the picture, of all selected photos")
    }

    // MARK: Rows

    private var rows: some View {
        LazyVStack(spacing: 0) {
            ForEach(model.frameRows) { row in
                rowView(row)
            }
        }
    }

    private func rowView(_ row: StackFrameRow) -> some View {
        let canToggle = model.canToggleFrame(row.id)
        return Button {
            model.toggleFrame(row.id)
        } label: {
            HStack(spacing: AppTheme.Spacing.md) {
                EditorFilmstripThumbnail(photo: row.photo, photoLibrary: dependencies.photoLibrary)
                    .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
                    .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.name)
                        .font(EditorTheme.rowLabel)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    // A frame with no exposure and nothing wrong has one
                    // line, centred on the thumbnail.
                    if let second = statusText(row.status) ?? row.exposure {
                        Text(second)
                            .font(EditorTheme.maskSubtitle)
                            .foregroundStyle(theme.tools.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                statusGlyph(row.status)
                    .font(EditorTheme.font(.headline))
                    .frame(width: Self.statusColumnWidth)
            }
            // At least a row; taller at large text sizes rather than clipped.
            .frame(minHeight: Self.rowHeight)
            .opacity(row.status == .leftOut ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canToggle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(row.name))
        // Used reads as selected; the value says only what the trait cannot.
        .accessibilityAddTraits(row.status == .used ? .isSelected : [])
        .accessibilityValue(Text([row.exposure, row.status == .used ? nil : statusText(row.status) ?? statusLabel(row.status)]
            .compactMap { $0 }.joined(separator: ", ")))
        .accessibilityHint(accessibilityHint(row, canToggle: canToggle))
    }

    @ViewBuilder
    private func statusGlyph(_ status: StackFrameRow.Status) -> some View {
        switch status {
        case .loading:
            ProgressView().tint(theme.tools.secondaryText).controlSize(.small)
        case .waiting:
            Image(systemName: "clock").foregroundStyle(theme.tools.dimText)
        case .used:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.success)
        case .leftOut:
            Image(systemName: "circle").foregroundStyle(theme.tools.secondaryText)
        case .missing:
            Image(systemName: "icloud.slash").foregroundStyle(theme.warning)
        case .differentShape:
            Image(systemName: "aspectratio").foregroundStyle(theme.tools.dimText)
        case .notLinedUp:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.warning)
        }
    }

    private func accessibilityHint(_ row: StackFrameRow, canToggle: Bool) -> String {
        if canToggle {
            return row.status == .leftOut
                ? String(localized: "Puts this frame back in the picture", comment: "Frames list: VoiceOver hint of a left-out row")
                : String(localized: "Leaves this frame out of the picture", comment: "Frames list: VoiceOver hint of a used row")
        }
        // The last two frames stay in; say why the row does nothing.
        if row.status == .used, model.blockingStep == nil {
            return String(localized: "At least two frames are needed", comment: "Frames list: VoiceOver hint of a row that cannot be left out")
        }
        return ""
    }

    /// The second line where the exposure is unknown or the frame is out
    /// for a reason the user did not choose.
    private func statusText(_ status: StackFrameRow.Status) -> String? {
        switch status {
        case .missing: String(localized: "Couldn't download", comment: "Frames list row: the original could not be read")
        case .differentShape: String(localized: "Different shape", comment: "Frames list row: aspect ratio unlike the other frames, left out")
        case .notLinedUp: String(localized: "Couldn't line up", comment: "Frames list row: alignment failed, left out")
        default: nil
        }
    }

    private func statusLabel(_ status: StackFrameRow.Status) -> String {
        switch status {
        case .waiting: String(localized: "Waiting", comment: "Frames list row, VoiceOver: not loaded yet")
        case .loading: String(localized: "Loading", comment: "Frames list row, VoiceOver: loading now")
        case .used: String(localized: "Used", comment: "Frames list row, VoiceOver: in the picture")
        case .leftOut: String(localized: "Left out", comment: "Frames list row, VoiceOver: taken out by the user")
        case .missing, .differentShape, .notLinedUp: statusText(status) ?? ""
        }
    }
}

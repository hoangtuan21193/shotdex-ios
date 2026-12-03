import Photos
import SwiftUI

/// A 32pt thumbnail of a kind's first keeper, or a Quick clean row's keeper.
private struct DuplicatesKindThumbnail: View {
    @Environment(PhotoLibraryService.self) private var photoLibrary
    let asset: PHAsset?
    @State private var image: UIImage?
    @State private var requestId: PHImageRequestID?

    var body: some View {
        RoundedRectangle.app(AppTheme.Radius.sm)
            .fill(Color(.tertiarySystemFill))
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
            .accessibilityHidden(true)
            .onAppear {
                guard let asset, image == nil else { return }
                let pixels = 32 * ActiveDisplay.scale
                requestId = photoLibrary.requestThumbnail(
                    for: asset, targetSize: CGSize(width: pixels, height: pixels), allowNetwork: false
                ) { result in
                    if let result { image = result }
                }
            }
            .onDisappear {
                if let requestId { photoLibrary.cancelThumbnailRequest(requestId) }
                requestId = nil
            }
    }
}

/// "Step 1 of 3 · Reading" · "1,200 of 38,000 photos" with Cancel (A4).
struct DuplicatesCheckProgress: View {
    /// The band's status slot: two lines, the 44pt Cancel row and the bar.
    static let height: CGFloat = 54

    /// Regular width: the hero card — the step as a `.title3` headline,
    /// a bar the width of the card, one detail line and a labelled Stop
    /// Checking. Every step fills the same single-line slots, so a step
    /// change never moves the list under it.
    static let cardWidth: CGFloat = 420
    static let cardHeight: CGFloat = 156

    let step: DuplicatesCheckStep
    let cancel: () -> Void
    var isCard = false

    var body: some View {
        if isCard { card } else { band }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            Text(Self.title(step))
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if let fraction = Self.fraction(step) {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            .padding(.vertical, AppTheme.Spacing.xs)
            Text(Self.detail(step))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            // Accent, not red (Q8). Stopping keeps what was read, so no
            // confirm. Grouping cannot stop: the button stays, disabled,
            // so the card keeps its shape.
            Button(action: cancel) {
                Text(String(localized: "Stop Checking", comment: "Duplicates wide screens: stop the check in progress"))
                    .frame(minHeight: AppTheme.Size.minTouch - 14)
            }
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)
                .disabled(step == .grouping)
        }
        .padding(AppTheme.Spacing.lg)
        .frame(maxWidth: Self.cardWidth, alignment: .leading)
        .frame(minHeight: Self.cardHeight, alignment: .top)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle.app(AppTheme.Radius.lg))
        .accessibilityElement(children: .contain)
    }

    private var band: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            HStack(spacing: AppTheme.Spacing.sm) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.title(step))
                        .font(.footnote.weight(.semibold))
                    Text(Self.detail(step))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .lineLimit(1)
                Spacer(minLength: 0)
                // Accent, not red: on this screen red only ever means
                // "this photo goes" (Q8). Cancelling keeps what was read.
                if step != .grouping {
                    Button(String(localized: "Cancel", comment: "Duplicates: stop the check in progress"), action: cancel)
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
            if let fraction = Self.fraction(step) {
                ProgressView(value: fraction)
            } else {
                ProgressView().progressViewStyle(.linear)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func fraction(_ step: DuplicatesCheckStep) -> Double? {
        switch step {
        case .reading(let scan): scan.total > 0 ? scan.fraction : nil
        case .grouping: nil
        case .comparing(let progress): progress.total > 0 ? Double(progress.processed) / Double(progress.total) : nil
        }
    }

    static func title(_ step: DuplicatesCheckStep) -> String {
        switch step {
        case .reading: String(localized: "Step 1 of 3 · Reading", comment: "Duplicates header: first step of the check, reading each photo")
        case .grouping: String(localized: "Step 2 of 3 · Grouping", comment: "Duplicates header: second step of the check")
        case .comparing: String(localized: "Step 3 of 3 · Comparing matches", comment: "Duplicates header: third step, Vision confirms each group")
        }
    }

    static func detail(_ step: DuplicatesCheckStep) -> String {
        switch step {
        case .reading(let scan):
            guard scan.total > 0 else {
                return String(localized: "Getting ready…", comment: "Duplicates header: before the first batch of the check")
            }
            return String(localized: "\(scan.processed.formatted()) of \(scan.total.formatted()) photos",
                          comment: "Duplicates header: check progress")
        case .grouping:
            return String(localized: "Finding photos that look alike…", comment: "Duplicates header: grouping step")
        case .comparing(let progress):
            return String(localized: "\(progress.processed.formatted()) of \(progress.total.formatted()) photos · list updates when done",
                          comment: "Duplicates header: comparing step progress")
        }
    }
}

/// Wide screens (FS-06.06 §7.3, Duo row D2): the running check as one line
/// in the bar, right of the filter — a small ring and "Comparing · 72 of
/// 21,096". Stop Checking is the ✕ that takes Check Again's place. Replaces
/// the card that sat on top of the list and pushed it down whenever a pass
/// started (user, Duo 2026-12-01: "banner hiện progress vô duyên").
struct DuplicatesToolbarProgress: View {
    static let ringSide: CGFloat = 16
    static let ringLine: CGFloat = 2.5

    let step: DuplicatesCheckStep
    /// False when the bar is short of room (Source popup on the Duo): the
    /// ring alone, the words still read by VoiceOver.
    var showsText = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Accessibility sizes: the ring alone beside the fixed 340pt filter,
        // or the words push Sort and Stop out of the bar (D5 a11y).
        let drawsText = showsText && !dynamicTypeSize.isAccessibilitySize
        // One element for VoiceOver, carried by whichever part is drawn: a
        // toolbar item read the bare words of a combined stack (Duo dump).
        HStack(spacing: AppTheme.Spacing.sm) {
            if drawsText {
                ring.accessibilityHidden(true)
                Text(Self.text(step))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .modifier(SpokenProgress(step: step))
            } else {
                ring.modifier(SpokenProgress(step: step))
            }
        }
    }

    /// "Step 3 of 3 · Comparing matches", "72 of 21,096 photos · list updates when done".
    private struct SpokenProgress: ViewModifier {
        let step: DuplicatesCheckStep
        func body(content: Content) -> some View {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DuplicatesCheckProgress.title(step))
                .accessibilityValue(DuplicatesCheckProgress.detail(step))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    @ViewBuilder
    private var ring: some View {
        if let fraction = DuplicatesCheckProgress.fraction(step) {
            ZStack {
                Circle()
                    .stroke(Color(.tertiarySystemFill), lineWidth: Self.ringLine)
                Circle()
                    .trim(from: 0, to: max(0.03, min(1, fraction)))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: Self.ringLine, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: Self.ringSide, height: Self.ringSide)
            .animation(AppTheme.Motion.standard, value: fraction)
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(width: Self.ringSide, height: Self.ringSide)
        }
    }

    /// The step and its count in a few words.
    static func text(_ step: DuplicatesCheckStep) -> String {
        switch step {
        case .reading(let scan):
            guard scan.total > 0 else {
                return String(localized: "Getting ready…", comment: "Duplicates header: before the first batch of the check")
            }
            return String(localized: "Reading · \(scan.processed.formatted()) of \(scan.total.formatted())",
                          comment: "Duplicates wide bar: check step 1 of 3, photos read so far of all photos")
        case .grouping:
            return String(localized: "Grouping…", comment: "Duplicates wide bar: check step 2 of 3, finding photos that look alike")
        case .comparing(let progress):
            return String(localized: "Comparing · \(progress.processed.formatted()) of \(progress.total.formatted())",
                          comment: "Duplicates wide bar: check step 3 of 3, photos compared so far of all photos to compare; the list updates when done")
        }
    }
}

/// A check the user stopped, in the running check's place (Duo row D7): the
/// ring frozen where it stopped, in grey, and "Stopped · 72 of 21,096" —
/// until the next check or the screen closes. Before, the words vanished and
/// nothing said the comparison was incomplete.
struct DuplicatesToolbarStopped: View {
    let stopped: DuplicatesStoppedCheck
    var showsText = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            ring
            if showsText, !dynamicTypeSize.isAccessibilitySize {
                // Short on screen: with the step named it ran into Sort on the
                // iPad 13 (ended at x1274, Sort at 1270). The step is spoken.
                Text(String(localized: "Stopped · \(stopped.processed.formatted()) of \(stopped.total.formatted())",
                            comment: "Duplicates wide bar: the check the user stopped; photos done of all photos. Stays until the next check"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Check stopped", comment: "VoiceOver: Duplicates wide bar, the check the user stopped before it finished"))
        .accessibilityValue(text)
    }

    /// Spoken: "Stopped reading · 72 of 21,096" / "Stopped comparing · …" —
    /// reading leaves photos unchecked, comparing leaves picks unconfirmed.
    private var text: String {
        let processed = stopped.processed.formatted(), total = stopped.total.formatted()
        return switch stopped.stage {
        case .reading:
            String(localized: "Stopped reading · \(processed) of \(total)",
                   comment: "Duplicates wide bar: the user stopped the check while it read photos; photos read of all photos. Stays until the next check")
        case .comparing:
            String(localized: "Stopped comparing · \(processed) of \(total)",
                   comment: "Duplicates wide bar: the user stopped the check while it compared matches; photos compared of all photos. Stays until the next check")
        }
    }

    private var ring: some View {
        let fraction = Double(stopped.processed) / Double(stopped.total)
        return ZStack {
            Circle()
                .stroke(Color(.tertiarySystemFill), lineWidth: DuplicatesToolbarProgress.ringLine)
            Circle()
                .trim(from: 0, to: max(0.03, min(1, fraction)))
                .stroke(Color.secondary, style: StrokeStyle(lineWidth: DuplicatesToolbarProgress.ringLine, lineCap: .round))
                .rotationEffect(.degrees(-90))
            // Pause bars: with no words (under 860pt) a frozen grey ring read
            // the same as a running one at a few percent (D5 duo-ux-review).
            HStack(spacing: 2) {
                Capsule().frame(width: 2, height: 6)
                Capsule().frame(width: 2, height: 6)
            }
            .foregroundStyle(.secondary)
        }
        .frame(width: DuplicatesToolbarProgress.ringSide, height: DuplicatesToolbarProgress.ringSide)
    }
}

/// The Quick clean preview (§7.2): each copies group with what it keeps and
/// what it would mark, a tick per row, and one button that marks — nothing
/// is deleted here.
struct DuplicatesQuickCleanSheet: View {
    let model: DuplicatesModel
    var cleanup: DuplicatesCleanup = .quickClean
    @Environment(\.dismiss) private var dismiss
    @State private var items: [QuickCleanItem]?
    @State private var unticked: Set<String> = []

    private var selectedCount: Int {
        (items ?? []).filter { !unticked.contains($0.groupId) }.reduce(0) { $0 + $1.removal.remove.count }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let items, items.isEmpty {
                    ContentUnavailableView(
                        cleanup == .suggestedPicks
                            ? String(localized: "No Clear Picks", comment: "Duplicates Suggested picks sheet: no group has a clearly better photo")
                            : String(localized: "Nothing to Clean", comment: "Duplicates Quick clean sheet: no copies left to mark"),
                        systemImage: "checkmark.circle",
                        description: Text(cleanup == .suggestedPicks
                            ? String(localized: "Groups with a close call are left for you to decide.", comment: "Duplicates Suggested picks sheet: why it is empty")
                            : String(localized: "Every copy is decided or protected.", comment: "Duplicates Quick clean sheet: why it is empty"))
                    )
                } else if let items {
                    List(items) { item in
                        row(item)
                    }
                    .listStyle(.insetGrouped)
                    .safeAreaInset(edge: .bottom) { footer }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(cleanup.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton(String(localized: "Cancel", comment: "Duplicates Quick clean: close without marking")) { dismiss() }
                }
                .prefersVerticalBar()
            }
        }
        .task {
            items = await model.cleanupItems(cleanup)
        }
    }

    private func row(_ item: QuickCleanItem) -> some View {
        let isTicked = !unticked.contains(item.groupId)
        return Button {
            if isTicked { unticked.insert(item.groupId) } else { unticked.remove(item.groupId) }
        } label: {
            HStack(spacing: AppTheme.Spacing.md) {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isTicked ? Color.accentColor : Color.secondary)
                DuplicatesKindThumbnail(asset: model.assetsById[item.keeperId])
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Remove \(item.removal.remove.count) · \(DuplicatesScreen.byteFormatter.string(fromByteCount: Int64(item.removal.removeBytes)))",
                                comment: "Duplicates Quick clean row: copies it would mark and their size"))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                    // Why this photo stays — Suggested picks only: a copy
                    // is a copy, a look-alike is a choice (§14.5).
                    if cleanup == .suggestedPicks, let reason = model.keeperReason(ofGroup: item.groupId) {
                        Text(String(localized: "Keeps the one marked \(reason)", comment: "Duplicates Suggested picks row: why the kept photo was chosen, e.g. Sharpest"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let kept = DuplicateProtection.keptLine(item.removal.kept, namingAlbums: true) {
                        Text(kept)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isTicked ? .isSelected : [])
    }

    private var footer: some View {
        Button {
            model.applyQuickClean(items ?? [], excluding: unticked)
            dismiss()
        } label: {
            Text(selectedCount == 1
                 ? String(localized: "Select 1 photo", comment: "Duplicates Quick clean: mark the ticked copies")
                 : String(localized: "Select \(selectedCount.formatted()) photos", comment: "Duplicates Quick clean: mark the ticked copies"))
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: AppTheme.Radius.md))
        .controlSize(.large)
        .disabled(selectedCount == 0)
        .padding(.horizontal, AppTheme.Size.screenMargin)
        .padding(.vertical, AppTheme.Spacing.sm)
        .background(.bar)
    }
}

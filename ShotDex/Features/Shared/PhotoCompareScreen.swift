import Photos
import SwiftUI
import UniformTypeIdentifiers

/// What a comparison shows and what it does with a choice. Two sources: a
/// Duplicates group (`DuplicateCompareSource`) and a selection from a grid
/// (`SelectionCompareModel`); both delete their marked photos from here.
@MainActor
protocol PhotoCompareSource {
    /// "Similar · 4 photos".
    var title: String { get }
    /// Every photo of the comparison, in order. Fewer than two closes it.
    var ids: [String] { get }
    /// The photo pane A opens on; nil = the first.
    var preferredA: String? { get }
    func asset(for id: String) -> PHAsset?
    /// Width / height from the index, for a photo PhotoKit has no size for.
    func storedAspect(of id: String) -> CGFloat?
    /// Chips on pane B: how `id` differs from `other`.
    func differences(of id: String, comparedWith other: String) -> [String]
    func isMarked(_ id: String) -> Bool
    func setMarked(_ marked: Bool, _ id: String)
    /// The top bar's Delete, when the deletion happens here.
    var deletion: PhotoCompareDeletion? { get }
    /// Reads the facts *What differs* sets side by side (FS-06.06 §14.7);
    /// nil hides it.
    var factsLoader: PhotoFactsLoader? { get }
}

extension PhotoCompareSource {
    var factsLoader: PhotoFactsLoader? { nil }
}

/// Delete N on the top bar (FS-01.08 §4).
struct PhotoCompareDeletion {
    /// "Delete 2", or "Delete" with nothing marked.
    let title: String
    let isEnabled: Bool
    let run: @MainActor () async -> Void
}

/// The photos of one comparison, two at a time (FS-06.06 §7.6, FS-01.08,
/// with synchronized zoom. Duplicates puts navigation and decisions below
/// each image. Library selections retain their overlay and drag controls.
struct PhotoCompareScreen: View {
    let source: any PhotoCompareSource
    private var isDuplicates: Bool { source is DuplicateCompareSource }
    /// The photo the comparison was opened from: pane B, unless it is A.
    let startId: String
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    /// Compare A/B on the external screen (FS-26 §4 Compare row, AC-7).
    @Environment(ExternalDisplayModel.self) private var externalDisplay
    /// Opened over private photos (Hidden): nothing goes to the external screen.
    @Environment(\.isExternalProjectionPrivate) private var isExternalProjectionPrivate
    /// The Duo's inner display, whose top corners the close button has to
    /// clear — see `CompareLayout.duoInnerTopInset`.
    @Environment(\.isDuoInner) private var isDuoInner
    @State private var synchronizer = CompareScrollSynchronizer()
    /// What each pane shows once the user has changed it; nil = its default.
    @State private var chosen: [String?] = [nil, nil]
    /// The pane being held, which shows the other pane's photo meanwhile.
    @State private var heldPane: Int?
    @State private var dropTargeted = false
    @State private var selection = DuplicatePaneSelection()
    @State private var steppedPhoto: String?
    @State private var isDeleting = false
    /// What *What differs* compares, read once per set of photos.
    @State private var facts: [String: PhotoFacts] = [:]
    @State private var showsDifferences = false
    /// The filmstrip's visible width: a strip shorter than it sits centred
    /// under the panes (board `IP_Compare`), a longer one scrolls.
    @State private var filmstripWidth: CGFloat = 0
    @State private var differencesExpanded = false

    private var isGone: Bool { source.ids.count < CompareSession.minimumCount }

    /// A = the preferred photo (the group's keeper), B = the photo the
    /// comparison was opened from (or the next one, when that is A).
    private func shown(_ ids: [String]) -> [String] {
        let a = chosen[0].flatMap { ids.contains($0) ? $0 : nil }
            ?? source.preferredA.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0]
        let fallbackB = startId != a && ids.contains(startId) ? startId : (ids.first { $0 != a } ?? a)
        var b = chosen[1].flatMap { ids.contains($0) ? $0 : nil } ?? fallbackB
        if b == a { b = ids.first { $0 != a } ?? a }
        return [a, b]
    }

    var body: some View {
        ZStack {
            theme.tools.background.ignoresSafeArea()
            if !isGone {
                GeometryReader { proxy in
                    let isWide = proxy.size.width >= 700
                    let all = source.ids
                    let ids = shown(all)
                    let isDuplicatePair = isDuplicates && all.count == 2
                    VStack(spacing: AppTheme.Spacing.sm) {
                        topBar(all)
                        panes(all, ids: ids)
                        if !isDuplicatePair {
                            filmstrip(all, ids: ids, side: isWide ? 64 : 56)
                        }
                        if isDuplicates && all.count > 2 {
                            Text("Tap a thumbnail to change \(Self.paneLetter(selection.target))")
                                .font(.caption)
                                .foregroundStyle(theme.tools.secondaryText)
                                .padding(.bottom, AppTheme.Spacing.xs)
                        }
                        // Only once both photos' facts are read: "no rows"
                        // must mean "nothing differs", never "not known yet".
                        if !isDuplicates, let rows = differenceRows(ids) {
                            // iPad has height to spare: the table stays open.
                            // iPhone and the Duo (669pt tall) open it on demand.
                            Group {
                                if isWide && !isDuoInner {
                                    differencesTable(rows, all: all, ids: ids, columns: 2)
                                        .padding(.horizontal, AppTheme.Spacing.lg)
                                } else {
                                    differencesButton(count: rows.count)
                                }
                            }
                            .transition(.opacity)
                        }
                        if !isDuplicates {
                            Text(String(localized: "Tap a photo for B, drag it onto A · swipe a photo to step",
                                        comment: "Duplicates compare: how to put photos into the two panes"))
                                .font(.caption)
                                .foregroundStyle(theme.tools.secondaryText)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, AppTheme.Spacing.lg)
                                .padding(.bottom, AppTheme.Spacing.xs)
                        }
                    }
                }
            }
        }
        .toolsColorScheme()
        // The iPad frame's menu bar steps aside while this covers it (FS-21.01 §7).
        .focusedSceneValue(\.shellIsCovered, true)
        .onChange(of: isGone) { _, gone in if gone { dismiss() } }
        // The pair on the panes goes to the external screen, A left and B
        // right — never a held pane's swap, never a Keep/Delete mark — and
        // stays there after Compare closes (Q2).
        .onChange(of: isGone ? nil : shown(source.ids), initial: true) { _, pair in
            guard let pair, pair.count == 2 else { return }
            // Changing the keeper must never move the next tap to a different photo.
            if isDuplicates, chosen != pair.map(Optional.some) { chosen = pair.map(Optional.some) }
            guard !isExternalProjectionPrivate else { return }
            externalDisplay.show(.compare(a: pair[0], b: pair[1]))
        }
        // FS-26 §6: unplugged during Compare — nothing on the device changes.
        .externalDisplayDisconnectToast(top: 64, dark: true)
        #if DEBUG
        // `-ShotDexFakeExternalDisplay pip`: this cover hides the app-level corner.
        .overlay(alignment: .bottomTrailing) {
            if ExternalScreenPreview.showsPictureInPicture {
                ExternalScreenPictureInPicture().ignoresSafeArea()
            }
        }
        #endif
        .task(id: source.ids) {
            guard let loader = source.factsLoader else { return }
            let loaded = await loader.load(ids: source.ids)
            withAnimation(AppTheme.Motion.standard) { facts = loaded }
        }
        .background { if !isGone { compareKeys } }
        .overlay(alignment: .bottom) {
            if showsDifferences, !isGone {
                differencesPanel
                    .transition(.move(edge: .bottom))
            }
        }
        .animation(AppTheme.Motion.standard, value: showsDifferences)
    }

    // MARK: Keyboard (FS-06.06 §14.8)

    /// ←/→ step pane B, K keeps it, ⌫ marks it, Esc closes (or closes
    /// What differs first).
    private var compareKeys: some View {
        // Read A/B when the key is pressed, not when the button was built.
        func panes() -> [String]? {
            let all = source.ids
            return all.count < CompareSession.minimumCount ? nil : shown(all)
        }
        func stepB(_ delta: Int) {
            guard let ids = panes() else { return }
            step(1, in: source.ids, ids: ids, by: delta)
        }
        return Group {
            Button(String(localized: "Next Photo in B", comment: "Compare keyboard shortcut")) { stepB(1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button(String(localized: "Previous Photo in B", comment: "Compare keyboard shortcut")) { stepB(-1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button(String(localized: "Keep Photo B", comment: "Compare keyboard shortcut: keep the photo in pane B")) {
                guard let ids = panes() else { return }
                withAnimation(AppTheme.Motion.standard) { source.setMarked(false, ids[1]) }
            }
            .keyboardShortcut("k", modifiers: [])
            Button(String(localized: "Mark Photo B for Deletion", comment: "Compare keyboard shortcut: mark the photo in pane B; nothing is deleted yet")) {
                guard let ids = panes() else { return }
                withAnimation(AppTheme.Motion.standard) { source.setMarked(true, ids[1]) }
            }
            .keyboardShortcut(.delete, modifiers: [])
            Button(String(localized: "Close Compare", comment: "Compare keyboard shortcut: close What differs, else the comparison")) {
                if showsDifferences { showsDifferences = false } else { dismiss() }
            }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    // MARK: What differs (FS-06.06 §14.7)

    /// Nil until both photos' facts are read.
    private func differenceRows(_ ids: [String]) -> [PhotoDifference.Row]? {
        guard ids.count == 2, let a = facts[ids[0]], let b = facts[ids[1]] else { return nil }
        return PhotoDifference.rows(a, b)
    }

    @ScaledMetric(relativeTo: .footnote) private var labelColumn: CGFloat = 110

    private func differencesButton(count: Int) -> some View {
        Button {
            differencesExpanded = false
            showsDifferences = true
        } label: {
            Label {
                Text(count == 0
                     ? String(localized: "Same photo info", comment: "Compare: A and B differ in no listed field; opens the list")
                     : String(localized: "What differs · \(count)", comment: "Compare: opens the list of fields that differ between A and B, with how many"))
            } icon: {
                Image(systemName: "info.circle")
            }
            .labelStyle(SpacedLabelStyle(spacing: 6))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, AppTheme.Spacing.lg)
            .frame(minWidth: 160, minHeight: 36)
            .editorGlass(Capsule())
        }
        .buttonStyle(.plain)
        .minimumHitTarget(drawnHeight: 36)
    }

    /// iPhone and Duo: the list rises from the bottom over the lower pane —
    /// an in-screen panel like every tier-D panel (DESIGN.md §2), not a
    /// system sheet. Drag down or tap the dim to close.
    private var differencesPanel: some View {
        let all = source.ids
        let ids = shown(all)
        return ZStack(alignment: .bottom) {
            theme.scrim
                .ignoresSafeArea()
                .onTapGesture { showsDifferences = false }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                Capsule()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 36, height: 5)
                    .padding(.top, AppTheme.Spacing.xs)
                    .padding(.bottom, AppTheme.Spacing.sm)
                    .accessibilityHidden(true)
                ScrollView {
                    differencesTable(differenceRows(ids) ?? [], all: all, ids: ids, columns: 1)
                        .padding(.horizontal, AppTheme.Spacing.lg)
                        .padding(.bottom, AppTheme.Spacing.lg)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity)
            .frame(height: isDuoInner ? 300 : 404)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: AppTheme.Radius.lg, topTrailingRadius: AppTheme.Radius.lg, style: .continuous)
                    .fill(theme.tools.panelSolid)
                    .ignoresSafeArea(edges: .bottom)
            )
            // Simultaneous: the rows scroll, and a pull down still closes.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { value in
                if value.translation.height > 60 { showsDifferences = false }
            })
            .accessibilityAction(.escape) { showsDifferences = false }
            .accessibilityAddTraits(.isModal)
        }
    }

    /// The table: title, how many fields differ, the A/B header, the rows —
    /// in one column on a phone, split into two side by side on iPad.
    private func differencesTable(_ rows: [PhotoDifference.Row], all: [String], ids: [String], columns: Int) -> some View {
        let shownRows = PhotoDifference.visible(rows, expanded: differencesExpanded)
        let hidden = PhotoDifference.hiddenCount(rows)
        let split = columns > 1 ? (shownRows.count + 1) / 2 : shownRows.count
        let parts = [Array(shownRows.prefix(split)), Array(shownRows.dropFirst(split))].filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "What differs", comment: "Compare: title of the list of fields that differ between A and B"))
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
            Text(rows.isEmpty
                 ? String(localized: "Same photo info", comment: "Compare: A and B differ in no listed field")
                 : String(localized: "\(rows.count) of \(PhotoDifference.Field.allCases.count) fields differ",
                          comment: "Compare: how many of the listed fields differ between A and B"))
                .font(.footnote)
                .foregroundStyle(theme.tools.secondaryText)
                .padding(.bottom, AppTheme.Spacing.md)
            if !rows.isEmpty {
                HStack(alignment: .top, spacing: AppTheme.Spacing.xl) {
                    ForEach(parts.indices, id: \.self) { index in
                        VStack(spacing: 0) {
                            differenceHeader(all: all, ids: ids)
                            ForEach(parts[index]) { row in
                                differenceRow(label: row.field.title, a: row.a, b: row.b)
                            }
                        }
                    }
                }
                if hidden > 0 {
                    Button {
                        withAnimation(AppTheme.Motion.standard) { differencesExpanded.toggle() }
                    } label: {
                        Label(
                            differencesExpanded
                                ? String(localized: "Show less", comment: "Compare: fold the list of fields that differ back to five")
                                : String(localized: "Show \(hidden) more", comment: "Compare: unfold the fields that differ beyond the first five"),
                            systemImage: differencesExpanded ? "chevron.up" : "chevron.down"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: AppTheme.Size.minTouch)
                }
            }
        }
        .padding(columns > 1 ? AppTheme.Spacing.lg : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if columns > 1 {
                RoundedRectangle(cornerRadius: AppTheme.Radius.lg, style: .continuous).fill(theme.tools.panelSolid)
            }
        }
    }

    /// "Ⓐ 1 of 5 · keep" | "Ⓑ 3 of 5 · delete" — the panes' own A/B discs.
    private func differenceHeader(all: [String], ids: [String]) -> some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            Color.clear.frame(width: labelColumn, height: 1)
            ForEach(0..<2, id: \.self) { slot in
                let id = ids[slot]
                let position = (all.firstIndex(of: id) ?? 0) + 1
                let marked = source.isMarked(id)
                HStack(spacing: 6) {
                    Text(Self.paneLetter(slot))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(.white))
                    Text(marked
                         ? String(localized: "\(position) of \(all.count) · delete", comment: "Compare: What differs column header, the photo's place in the group and that it is marked for deletion")
                         : String(localized: "\(position) of \(all.count) · keep", comment: "Compare: What differs column header, the photo's place in the group and that it is kept"))
                        .foregroundStyle(marked ? theme.danger : .white)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .font(.footnote.weight(.semibold))
        .frame(minHeight: 32)
        .overlay(alignment: .bottom) { Hairline(.panelDivider) }
    }

    private func differenceRow(label: String, a: String, b: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.sm) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(theme.tools.secondaryText)
                .frame(width: labelColumn, alignment: .leading)
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(.white)
        .lineLimit(3)
        .frame(minHeight: 36)
        .padding(.vertical, AppTheme.Spacing.xs)
        .overlay(alignment: .bottom) { Hairline(.panelDivider) }
        .accessibilityElement(children: .combine)
    }

    // MARK: Top bar

    private func topBar(_ all: [String]) -> some View {
        let deleting = all.filter(source.isMarked).count
        return HStack(spacing: AppTheme.Spacing.md) {
            GlassIconButton(systemImage: "xmark", accessibilityLabel: String(localized: "Close")) { dismiss() }
            VStack(spacing: 2) {
                Text(source.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                (Text(String(localized: "Keeping \(all.count - deleting)", comment: "Duplicates compare: photos of the group that stay"))
                    .foregroundStyle(theme.tools.secondaryText)
                 + Text(" · ").foregroundStyle(theme.tools.secondaryText)
                 + Text(String(localized: "deleting \(deleting)", comment: "Duplicates compare: photos of the group marked for deletion"))
                    .foregroundStyle(deleting > 0 ? theme.danger : theme.tools.secondaryText))
                    .font(.footnote)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            if isDuplicates {
                GlassIconButton(systemImage: "info.circle", accessibilityLabel: String(localized: "What differs")) {
                    differencesExpanded = false
                    showsDifferences = true
                }
                .disabled(differenceRows(shown(all)) == nil)
            }
            if let deletion = source.deletion, !isDuplicates || deleting > 0 {
                deleteButton(deletion)
            } else if !isDuplicates {
                // Balances the close button so the title stays centred.
                Color.clear.frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
            }
        }
        .padding(.horizontal, CullLayout.edgeInset)
        .padding(.top, isDuoInner ? CompareLayout.duoInnerTopInset : AppTheme.Spacing.sm)
    }

    private func deleteButton(_ deletion: PhotoCompareDeletion) -> some View {
        Button(role: .destructive) {
            isDeleting = true
            Task {
                await deletion.run()
                isDeleting = false
            }
        } label: {
            Label(deletion.title, systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(minHeight: AppTheme.Size.minTouch)
                .background(Capsule().fill(deletion.isEnabled ? theme.danger : Color.white.opacity(0.15)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!deletion.isEnabled || isDeleting)
        .opacity(deletion.isEnabled ? 1 : 0.5)
        .keyboardShortcut(.delete, modifiers: .command)
    }

    // MARK: Panes

    private func panes(_ all: [String], ids: [String]) -> some View {
        GeometryReader { proxy in
            let isSideBySide = Self.placesSideBySide(
                in: proxy.size, aspects: all.map(displayAspect(id:)),
                sideSpacing: AppTheme.Spacing.sm, stackSpacing: Self.stackSpacing,
                controlsHeight: isDuplicates ? AppTheme.Size.minTouch + AppTheme.Spacing.md : 0
            )
            let layout = isSideBySide
                ? AnyLayout(HStackLayout(spacing: AppTheme.Spacing.sm))
                : AnyLayout(VStackLayout(spacing: Self.stackSpacing))
            layout {
                pane(all, ids: ids, slot: 0)
                pane(all, ids: ids, slot: 1)
            }
        }
        .padding(.horizontal, AppTheme.Spacing.sm)
    }

    private static let stackSpacing: CGFloat = 6

    /// Side by side or stacked: whichever draws the group's photos bigger in
    /// the room the panes have (FS-06 §7.6). Portrait photos sit side by side
    /// on a Duo held upright (669pt wide) and landscape ones stack on a phone;
    /// the whole group decides, so stepping a pane never flips the layout.
    static func placesSideBySide(in size: CGSize, aspects: [CGFloat],
                                 sideSpacing: CGFloat, stackSpacing: CGFloat, controlsHeight: CGFloat = 0) -> Bool {
        guard size.width > 0, size.height > 0, !aspects.isEmpty else { return size.width > size.height }
        let side = CGSize(width: max(0, (size.width - sideSpacing) / 2), height: max(0, size.height - controlsHeight))
        let stack = CGSize(width: size.width, height: max(0, (size.height - stackSpacing) / 2 - controlsHeight))
        func area(_ slot: CGSize) -> CGFloat {
            aspects.reduce(0) { sum, aspect in
                let fit = fitted(slot, aspect: aspect)
                return sum + fit.width * fit.height
            }
        }
        return area(side) > area(stack)
    }

    @ViewBuilder
    private func pane(_ all: [String], ids: [String], slot: Int) -> some View {
        let id = ids[slot]
        let other = ids[1 - slot]
        let isMarked = source.isMarked(id)
        let image = BurstBigFrame(
            asset: source.asset(for: id),
            photoLibrary: photoLibrary,
            synchronizer: synchronizer,
            paneIndex: slot,
            onSwipe: { swipe in
                switch swipe {
                case .left: step(slot, in: all, ids: ids, by: 1)
                case .right: step(slot, in: all, ids: ids, by: -1)
                case .down: dismiss()
                case .up: break
                }
            },
            onTap: isDuplicates && all.count > 2 ? { selection.target = slot } : nil,
            onHoldChange: isDuplicates ? nil : { holding in heldPane = holding ? slot : nil }
        )
        // A new scroll view per photo: the synchronizer replays the zoom
        // onto it, so the incoming photo opens at the same spot.
        .id(id)
        .overlay {
            // Hold = the other pane's photo, at the same zoom, laid over
            // this one so the hold recognizer underneath keeps running.
            if heldPane == slot {
                BurstBigFrame(asset: source.asset(for: other), photoLibrary: photoLibrary,
                              synchronizer: synchronizer, paneIndex: 2 + slot, onSwipe: { _ in })
                    .id("held-\(other)")
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.md, style: .continuous))

        if isDuplicates {
            VStack(spacing: AppTheme.Spacing.xs) {
                image
                paneControls(all, ids: ids, slot: slot, isMarked: isMarked)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .sensoryFeedback(.selection, trigger: isMarked)
        } else {
            image
                .overlay {
                    // The labels and the choice sit on the photo, not on the
                    // letterbox around it.
                    GeometryReader { geo in
                        let fit = Self.fitted(geo.size, aspect: displayAspect(id: id))
                        paneOverlay(all, id: id, otherId: other, slot: slot, isMarked: isMarked)
                            .frame(width: fit.width, height: fit.height)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                }
                .selectionRing(slot == 0 && dropTargeted, radius: AppTheme.Radius.md)
                .dropDestination(for: String.self) { items, _ in
                    guard slot == 0, let dropped = items.first, all.contains(dropped) else { return false }
                    show(dropped, in: 0, ids: ids)
                    return true
                } isTargeted: { targeted in
                    if slot == 0 { dropTargeted = targeted }
                }
                .sensoryFeedback(.selection, trigger: isMarked)
        }
    }

    private func paneControls(_ all: [String], ids: [String], slot: Int, isMarked: Bool) -> some View {
        let id = ids[slot]
        let position = (all.firstIndex(of: id) ?? 0) + 1
        let letter = Self.paneLetter(slot)
        let canStep = all.count > 2
        let navigation = HStack(spacing: 0) {
            if canStep { arrow(-1, slot: slot, all: all, ids: ids) }
            Button { selection.target = slot } label: {
                HStack(spacing: AppTheme.Spacing.xs) {
                    Text(letter).font(.subheadline.bold())
                    if canStep {
                        Text("\(position)/\(all.count)").font(.caption.monospacedDigit())
                    }
                }
                .foregroundStyle(canStep && selection.target == slot ? theme.accent : Color.white)
                .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(canStep)
            .accessibilityRemoveTraits(canStep ? [] : .isButton)
            .accessibilityLabel("Photo \(letter), \(position) of \(all.count)")
            .accessibilityAddTraits(canStep && selection.target == slot ? .isSelected : [])
            if canStep { arrow(1, slot: slot, all: all, ids: ids) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: AppTheme.Spacing.xs) {
                navigation
                Spacer(minLength: 0)
                decisionPill(id: id, isMarked: isMarked, showsTitles: true)
            }
            HStack(spacing: AppTheme.Spacing.xs) {
                navigation
                Spacer(minLength: 0)
                decisionPill(id: id, isMarked: isMarked, showsTitles: false)
            }
            VStack(spacing: 0) {
                navigation
                decision(id: id, isMarked: isMarked)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Photo \(letter)")
    }

    private func arrow(_ delta: Int, slot: Int, all: [String], ids: [String]) -> some View {
        Button {
            step(slot, in: all, ids: ids, by: delta)
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.weight(.semibold))
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta < 0 ? String(localized: "Previous photo in \(Self.paneLetter(slot))")
                                       : String(localized: "Next photo in \(Self.paneLetter(slot))"))
    }

    private func paneOverlay(_ all: [String], id: String, otherId: String, slot: Int, isMarked: Bool) -> some View {
        let position = (all.firstIndex(of: id) ?? 0) + 1
        let differences = slot == 1 ? source.differences(of: id, comparedWith: otherId) : []
        return Color.clear
            .overlay(alignment: .topTrailing) {
                // The bin without the scrim: a pane is for judging the photo,
                // so it stays bright (Darkroom 18i, D5).
                if isMarked {
                    TrashBadge(size: 28)
                        .padding(AppTheme.Spacing.sm)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                HStack(spacing: AppTheme.Spacing.xs) {
                    Text(Self.paneLetter(slot))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(.white))
                    Text(String(localized: "\(position) of \(all.count)", comment: "Duplicates compare: which photo of the group a pane shows"))
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .monospacedDigit()
                .padding(.leading, AppTheme.Spacing.xs)
                .padding(.trailing, AppTheme.Spacing.sm)
                .frame(height: PhotoOverlayPillMetrics.regularHeight)
                .background(theme.overlayPill, in: Capsule())
                .padding(AppTheme.Spacing.sm)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
            }
            .overlay {
                if all.count > 2 {
                    HStack {
                        Image(systemName: "chevron.left")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .shadow(color: .black.opacity(0.4), radius: 2)
                    .padding(.horizontal, AppTheme.Spacing.sm)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !differences.isEmpty {
                    HStack(spacing: AppTheme.Spacing.xs) {
                        ForEach(differences, id: \.self) { PhotoOverlayPill($0) }
                    }
                    .padding(AppTheme.Spacing.sm)
                    .padding(.bottom, 52)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                decision(id: id, isMarked: isMarked)
                    .padding(AppTheme.Spacing.sm)
            }
    }

    /// Keep | Delete for this one photo. Every photo may take Delete, the
    /// last one too.
    private func decision(id: String, isMarked: Bool) -> some View {
        // A narrow photo (portrait on a phone) drops the words before a word
        // breaks across two lines.
        ViewThatFits(in: .horizontal) {
            decisionPill(id: id, isMarked: isMarked, showsTitles: true)
            decisionPill(id: id, isMarked: isMarked, showsTitles: false)
        }
    }

    private func decisionPill(id: String, isMarked: Bool, showsTitles: Bool) -> some View {
        HStack(spacing: 0) {
            option(String(localized: "Keep", comment: "Duplicates compare: keep this photo"),
                   systemImage: "checkmark", isOn: !isMarked, onColor: .white.opacity(0.3), showsTitle: showsTitles) {
                if isMarked { setMarked(false, id) }
            }
            option(isDuplicates ? String(localized: "Trash") : String(localized: "Delete"),
                   systemImage: "trash", isOn: isMarked, onColor: theme.danger, showsTitle: showsTitles) {
                if !isMarked { setMarked(true, id) }
            }
        }
        .padding(AppTheme.Spacing.xs)
        .background {
            if isDuplicates {
                Color.clear.editorGlass(Capsule())
            } else {
                Capsule().fill(theme.overlayPill)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Keep or delete this photo", comment: "VoiceOver: the compare pane's Keep | Delete choice"))
    }

    private func option(_ title: String, systemImage: String, isOn: Bool, onColor: Color, showsTitle: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(TitleOrIconLabelStyle(showsTitle: showsTitle))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, AppTheme.Spacing.md)
                .frame(minWidth: showsTitle ? 84 : 44, minHeight: 36)
                .background(Capsule().fill(isOn ? onColor : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: AppTheme.Size.minTouch)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func setMarked(_ marked: Bool, _ id: String) {
        guard source.isMarked(id) != marked else { return }
        withAnimation(AppTheme.Motion.standard) { source.setMarked(marked, id) }
    }

    // MARK: Filmstrip

    private func filmstrip(_ all: [String], ids: [String], side: CGFloat) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppTheme.Spacing.sm) {
                    ForEach(all, id: \.self) { id in
                        thumbnail(id, all: all, ids: ids, side: side)
                            .id(id)
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.lg)
                .padding(.vertical, 4)
                .frame(minWidth: filmstripWidth)
            }
            .measureWidth(into: $filmstripWidth)
            .scrollClipDisabled()
            .frame(height: side + 8)
            .onAppear { reader.scrollTo(ids[isDuplicates ? selection.target : 1], anchor: .center) }
            // Keep the strip still for consecutive taps. Follow only swipes and arrows.
            .onChange(of: steppedPhoto) { _, id in
                guard let id else { return }
                withAnimation(AppTheme.Motion.standard) { reader.scrollTo(id, anchor: .center) }
                steppedPhoto = nil
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ id: String, all: [String], ids: [String], side: CGFloat) -> some View {
        let isMarked = source.isMarked(id)
        let pane = ids.firstIndex(of: id)
        let position = (all.firstIndex(of: id) ?? 0) + 1
        let tile = CullThumbnail(asset: source.asset(for: id), photoLibrary: photoLibrary, side: side)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
            .deleteMark(isMarked, radius: AppTheme.Radius.sm)
            .overlay(alignment: .topTrailing) {
                if !isMarked && !isDuplicates {
                    Circle().fill(.white)
                        .overlay(Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.black))
                        .frame(width: 18, height: 18)
                        .padding(3)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let pane {
                    Text(Self.paneLetter(pane))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(.white))
                        .padding(3)
                }
            }
            .selectionRing(pane != nil, radius: AppTheme.Radius.sm, outset: AppTheme.Size.selectionRingGap)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.thumbnailLabel(position: position, count: all.count, isMarked: isMarked, pane: pane))
            .accessibilityAddTraits(.isButton)
        if isDuplicates {
            Button {
                let next = selection.pick(id, in: ids)
                chosen = next.map(Optional.some)
            } label: { tile }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.thumbnailLabel(position: position, count: all.count, isMarked: isMarked, pane: pane))
            .accessibilityHint("Change photo \(Self.paneLetter(pane ?? selection.target))")
        } else {
            tile
                .onTapGesture { show(id, in: 1, ids: ids) }
                .draggable(id) {
                    CullThumbnail(asset: source.asset(for: id), photoLibrary: photoLibrary, side: side)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
                }
                .accessibilityAction(named: String(localized: "Show in A")) {
                    show(id, in: 0, ids: ids)
                }
        }
    }

    private static func thumbnailLabel(position: Int, count: Int, isMarked: Bool, pane: Int?) -> String {
        let fate = isMarked
            ? String(localized: "delete", comment: "VoiceOver: compare filmstrip photo is marked for deletion")
            : String(localized: "keep", comment: "VoiceOver: compare filmstrip photo stays")
        let base = String(localized: "Photo \(position) of \(count), \(fate)", comment: "VoiceOver: a compare filmstrip photo")
        guard let pane else { return base }
        return base + ", " + String(localized: "in pane \(paneLetter(pane))", comment: "VoiceOver: which compare pane shows this photo")
    }

    private static func paneLetter(_ slot: Int) -> String { slot == 0 ? "A" : "B" }

    // MARK: Changing what a pane shows

    /// Puts `id` in `slot`; when it is already in the other pane the two swap.
    private func show(_ id: String, in slot: Int, ids: [String]) {
        var next = ids
        if next[1 - slot] == id { next[1 - slot] = next[slot] }
        next[slot] = id
        withAnimation(AppTheme.Motion.standard) { chosen = next.map(Optional.some) }
    }

    /// Puts the next (or previous) photo into `slot`, skipping the one the
    /// other pane shows. Nothing to step to in a pair.
    private func step(_ slot: Int, in all: [String], ids: [String], by delta: Int) {
        guard let next = DuplicatePaneSelection.neighbor(in: all, pair: ids, slot: slot, delta: delta) else { return }
        if isDuplicates {
            selection.target = slot
            steppedPhoto = next
        }
        show(next, in: slot, ids: ids)
    }

    // MARK: Geometry

    /// The aspect-fit size of a photo of `aspect` (width / height) in `size`.
    static func fitted(_ size: CGSize, aspect: CGFloat) -> CGSize {
        guard aspect > 0, size.height > 0 else { return size }
        return size.width / size.height > aspect
            ? CGSize(width: size.height * aspect, height: size.height)
            : CGSize(width: size.width, height: size.width / aspect)
    }

    /// The shape the photo is drawn in. PhotoKit's pixel size is already
    /// turned upright; the indexed width and height can be missing (then a
    /// panorama got a square red frame) or still sideways from EXIF.
    private func displayAspect(id: String) -> CGFloat {
        if let asset = source.asset(for: id), asset.pixelWidth > 0, asset.pixelHeight > 0 {
            return CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)
        }
        return source.storedAspect(of: id) ?? 1
    }

}

/// One Duplicates group as a comparison. Every pane's Keep | Delete is the
/// list's own mark; the top bar's Delete N deletes this group's marked photos
/// right here, through the same path as the list (FS-06 §7.6).
struct DuplicateCompareSource: PhotoCompareSource {
    let model: DuplicatesModel
    let startId: String
    /// The group's photos when Compare opened. The group is found again by
    /// any of them, so deleting the photo Compare was opened from (or any
    /// other) leaves it on the rest.
    /// The group's id at open; it changes once its smallest member goes.
    let groupId: String
    let openedWith: Set<String>
    let kind: DuplicateKind

    /// The group opened, or — once a delete changed its id — the group of
    /// `kind` that shares the most photos with it.
    private var group: DuplicateGroup? {
        if let same = model.groups.first(where: { $0.id == groupId }) { return same }
        var best: (group: DuplicateGroup, overlap: Int)?
        for group in model.groups where group.kind == kind {
            let overlap = group.members.reduce(0) { $0 + (openedWith.contains($1.assetId) ? 1 : 0) }
            if overlap > (best?.overlap ?? 0) { best = (group, overlap) }
        }
        return best?.group
    }

    private func member(_ id: String) -> HashedPhoto? {
        group?.members.first { $0.assetId == id }
    }

    var title: String {
        guard let group else { return "" }
        return String(localized: "\(group.kind.title) · \(group.count) photos",
                      comment: "Duplicates compare title: kind and how many photos the group has")
    }

    var ids: [String] { group?.members.map(\.assetId) ?? [] }
    var preferredA: String? { group.flatMap { model.keeper(of: $0)?.assetId } }
    func asset(for id: String) -> PHAsset? { model.assetsById[id] }

    func storedAspect(of id: String) -> CGFloat? {
        guard let member = member(id), let width = member.width, let height = member.height, height > 0 else { return nil }
        return CGFloat(width) / CGFloat(height)
    }

    func differences(of id: String, comparedWith other: String) -> [String] {
        guard let group, let member = member(id), let otherMember = self.member(other) else { return [] }
        return model.caption(of: member, comparedWith: otherMember, in: group)
    }

    func isMarked(_ id: String) -> Bool { model.isMarked(id) }

    func setMarked(_ marked: Bool, _ id: String) {
        guard let group, model.isMarked(id) != marked else { return }
        model.toggleMark(id, in: group)
    }

    var deletion: PhotoCompareDeletion? {
        guard let group else { return nil }
        // Photos only: Compare opens on Photos groups, and a file or server
        // copy goes through the list's own confirmation (FS-19.04 §2).
        let marked = Set(group.memberIds.filter { model.isMarked($0) && model.assetsById[$0] != nil })
        return PhotoCompareDeletion(
            title: marked.isEmpty
                ? String(localized: "Delete", comment: "Compare: delete, nothing marked yet")
                : String(localized: "Delete \(marked.count)", comment: "Compare: delete the photos marked Delete"),
            isEnabled: !marked.isEmpty && !model.isDeleting,
            run: { [model] in _ = await model.delete(ids: marked) }
        )
    }
    var factsLoader: PhotoFactsLoader? { model.factsLoader }
}

/// The whole label, or its icon alone where the words do not fit.
private struct TitleOrIconLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        if showsTitle {
            Label(configuration)
        } else {
            configuration.icon
        }
    }
}

/// A Label with a set gap between icon and title (the board's 6pt).
private struct SpacedLabelStyle: LabelStyle {
    let spacing: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon
            configuration.title
        }
    }
}

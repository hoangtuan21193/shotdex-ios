import SwiftUI

/// The iOS app's `SourceDeletionContext`, read from the environment, plus
/// the copy checklist a request with `copies` asks first (FS-19.04 §1,
/// board `PH_DeleteCopies`).
private struct AppSourceDeletion: ViewModifier {
    @Binding var request: DeletionTargetQueries.Request?
    var onCancelled: (() -> Void)? = nil
    let onFinished: (_ removed: Set<String>, DeletionService.Summary) -> Void
    @Environment(AppDependencies.self) private var dependencies
    /// Picked in the checklist; handed to the flow once the sheet has gone,
    /// so the red no-Trash dialog and the system's Photos dialog are never
    /// presented over a closing sheet.
    @State private var confirmed: DeletionTargetQueries.Request?

    func body(content: Content) -> some View {
        content
            .sourceDeletion($request, context: dependencies.sourceDeletion, onCancelled: onCancelled, onFinished: onFinished)
            .sheet(item: checklist, onDismiss: {
                if let confirmed {
                    self.confirmed = nil
                    request = confirmed
                } else {
                    onCancelled?()
                }
            }) { pending in
                DeleteCopiesSheet(request: pending, cancel: { request = nil }, confirm: { picked in
                    confirmed = picked
                    request = nil
                })
            }
    }

    /// The request while it waits on the checklist.
    private var checklist: Binding<DeletionTargetQueries.Request?> {
        Binding(get: { request.flatMap { $0.copies != nil && !$0.isConfirmed ? $0 : nil } },
                set: { if $0 == nil, request?.copies != nil { request = nil } })
    }
}

extension AppDependencies {
    /// The deletion through the sources as this app runs it — the same for
    /// every screen, and for Duplicates' model (FS-19.04 §2).
    var sourceDeletion: SourceDeletionContext {
        let database = database
        let roots = folderRoots
        let banner = banner
        return SourceDeletionContext(
            makeService: { self.makeDeletionService() },
            makeQueries: { DeletionTargetQueries(database: database, hasTrash: { roots.hasTrash($0) }) },
            showBanner: { banner.show($0) }
        )
    }

    /// What a Delete outside one source starts with (FS-19.04 §1–§2).
    enum SourceDeletionStart {
        /// The ShotDex confirmation — the copy checklist first when a photo
        /// has more than one copy.
        case confirm(DeletionTargetQueries.Request)
        /// Only Photos items go: the system's dialog is the whole confirmation.
        case photosOnly
        /// The copies could not be read: nothing runs. PhotoKit alone would
        /// drop folder and server photos and report success.
        case failed
    }

    func startSourceDeletion(photoIds: [String], selection: MixedDeletionPlan.Selection) -> SourceDeletionStart {
        let roots = folderRoots
        do {
            guard let request = try DeletionTargetQueries(database: database, hasTrash: { roots.hasTrash($0) })
                .request(photoIds: photoIds, selection: selection, offersCopies: true) else { return .photosOnly }
            return .confirm(request)
        } catch {
            banner.show(String(localized: "Couldn't read where these photos are stored. Nothing was deleted. Try again.",
                               comment: "Delete: the photos' copies could not be read, so nothing ran"))
            return .failed
        }
    }
}

extension View {
    /// Presents `request`'s confirmation and runs it through the sources.
    func sourceDeletion(_ request: Binding<DeletionTargetQueries.Request?>,
                        onCancelled: (() -> Void)? = nil,
                        onFinished: @escaping (_ removed: Set<String>, DeletionService.Summary) -> Void) -> some View {
        modifier(AppSourceDeletion(request: request, onCancelled: onCancelled, onFinished: onFinished))
    }
}

/// Delete from All Photos, an album, the viewer or an unfiltered Cull when a
/// photo has more than one copy (FS-19.04 §1, boards `PH_DeleteCopies`,
/// `IP_DeleteCopies`, `DI_DeleteCopies`): every copy with a checkbox, only
/// the one the photo opens from checked. One photo lists each copy; several
/// list one row per source. Tier A.
struct DeleteCopiesSheet: View {
    let request: DeletionTargetQueries.Request
    let cancel: () -> Void
    let confirm: (DeletionTargetQueries.Request) -> Void

    @State private var checklist: CopyChecklist?

    init(request: DeletionTargetQueries.Request, cancel: @escaping () -> Void,
         confirm: @escaping (DeletionTargetQueries.Request) -> Void) {
        self.request = request
        self.cancel = cancel
        self.confirm = confirm
        _checklist = State(initialValue: CopyChecklist(copies: request.copies ?? [], photosOnly: request.photosOnly))
    }

    var body: some View {
        let plan = checklist?.plan(selection: request.plan.selection)
        let hasPick = (checklist?.chosen.isEmpty == false)
        return NavigationStack {
            List {
                Section {
                    ForEach(checklist?.rows ?? []) { row in
                        rowView(row)
                    }
                } header: {
                    Text(lead)
                        .font(.subheadline)
                        // Explicit: `.secondary` inside a header style is a step lighter (board label2).
                        .foregroundStyle(Color(.secondaryLabel))
                        .textCase(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, AppTheme.Spacing.xs)
                } footer: {
                    Text(MixedDeletionPlan.footnote)
                        .foregroundStyle(Color(.secondaryLabel))
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .padding(.top, AppTheme.Spacing.xs)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(hasPick ? (plan?.title ?? "") : String(localized: "Choose Copies to Remove", comment: "Mac delete copies: title with nothing checked"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton("Cancel") { cancel() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Destructive, so red text on a fill — never a red fill (DESIGN.md).
                Button(role: .destructive) {
                    guard let checklist else { return }
                    confirm(request.confirming(checklist))
                } label: {
                    Text(hasPick ? (plan?.confirmTitle ?? "") : request.plan.confirmTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: AppTheme.Size.primaryActionHeight)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(.red)
                .disabled(!hasPick)
                .padding(.horizontal, AppTheme.Size.screenMargin)
                .padding(.vertical, AppTheme.Spacing.sm)
            }
        }
        .presentationDetents([.height(Self.height(rows: checklist?.rows.count ?? 0)), .large])
        .presentationDragIndicator(.visible)
        // Solid like the board: the lead and the rows stay legible over a busy grid.
        .presentationBackground(Color(.systemGroupedBackground))
    }

    /// Room for the title, the lead, every row, the footnote and the button
    /// (board: 4 rows in a 574pt sheet); larger text drags it to large.
    private static func height(rows: Int) -> CGFloat {
        CGFloat(min(rows, 6)) * (rowHeight + AppTheme.Spacing.lg) + 380
    }

    /// The board's row (`PH_DeleteCopies`): three lines of text and a checkbox.
    private static let rowHeight: CGFloat = 60

    // MARK: Rows

    private func rowView(_ row: CopyChecklist.Row) -> some View {
        let state = checklist?.state(row) ?? .off
        return Button {
            checklist?.toggle(row)
        } label: {
            HStack(spacing: AppTheme.Spacing.md) {
                checkbox(state)
                Image(systemName: Self.symbol(row.sourceKind))
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.name)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let place = place(row) {
                        Text(place)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text(destination(row.destination))
                        .font(.footnote)
                        .foregroundStyle(isPermanent(row.destination) ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, AppTheme.Spacing.sm)
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(state == .on ? .isSelected : [])
        .accessibilityValue(state == .mixed ? String(localized: "Some copies checked", comment: "Delete copies: VoiceOver value of a source row where only some photos' copies are checked") : "")
    }

    @ViewBuilder private func checkbox(_ state: CopyChecklist.State) -> some View {
        Group {
            switch state {
            case .on:
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .tint)
            case .mixed:
                Image(systemName: "minus.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .tint)
            case .off:
                Image(systemName: "circle")
                    .foregroundStyle(Color(.tertiaryLabel))
            }
        }
        .font(.system(size: 22))
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    // MARK: Words

    /// "DSC04512.ARW has 4 copies. Choose the ones to remove; …"
    private var lead: String {
        let copies = request.copies ?? []
        if request.photoIds.count == 1, copies.count == 1, let only = copies.first {
            let name = only.compactMap(\.relativePath).first.map { ($0 as NSString).lastPathComponent }
                ?? String(localized: "This photo", comment: "Mac delete copies: a photo with no file name")
            return String(localized: "\(name) has \(only.count) copies.", comment: "Mac delete copies: how many copies one photo has (plural)")
                + " " + String(localized: "Choose the ones to remove; the photo stays in ShotDex with the copies you keep.",
                               comment: "Mac delete copies: how the checklist works, one photo")
        }
        return String(localized: "Some of these \(request.photoIds.count) photos have copies in more than one place. Choose where to remove them; a photo stays in ShotDex while it has a copy left.",
                      comment: "Mac delete copies: how the checklist works, several photos")
    }

    /// The row's second line: the folder and whether the photo opens from
    /// it (one photo); how many photos and how many open from here (several).
    private func place(_ row: CopyChecklist.Row) -> String? {
        if request.photoIds.count == 1, (request.copies ?? []).count == 1 {
            switch (row.folder, row.openingCount > 0) {
            case (let folder?, true):
                return String(localized: "\(folder) · opened from here", comment: "Delete copies: the copy's folder, and the photo opens from this copy")
            case (let folder?, false):
                return folder
            case (nil, true):
                return String(localized: "Opened from here", comment: "Delete copies: the photo opens from this copy")
            case (nil, false):
                return nil
            }
        }
        let photos = String(AttributedString(localized: "^[\(row.count) photo](inflect: true)",
                                             comment: "Mac delete copies: how many photos have a copy in this source").characters)
        guard row.openingCount > 0 else { return photos }
        return photos + " · " + String(localized: "\(row.openingCount) opened from here",
                                       comment: "Delete copies, several photos: how many of them open from this source")
    }

    private func destination(_ destination: DeletionDestination) -> String {
        switch destination {
        case .trash:
            String(localized: "To Recently Deleted in Files", comment: "Delete copies: a file copy goes to Files' Recently Deleted")
        case .recentlyDeleted:
            String(localized: "To Recently Deleted in Photos", comment: "Delete copies: a Photos copy goes to Recently Deleted")
        case .permanent:
            String(localized: "No Trash: deleted immediately", comment: "Delete copies: a copy on a volume with no Trash")
        case .hide:
            String(localized: "Hidden in ShotDex; the file stays", comment: "Delete copies: a server copy is only hidden")
        }
    }

    private func isPermanent(_ destination: DeletionDestination) -> Bool {
        if case .permanent = destination { true } else { false }
    }

    private static func symbol(_ sourceKind: String) -> String {
        switch sourceKind {
        case "photos": "photo.on.rectangle"
        case "drive": "externaldrive"
        case "server": "server.rack"
        default: "folder"
        }
    }
}

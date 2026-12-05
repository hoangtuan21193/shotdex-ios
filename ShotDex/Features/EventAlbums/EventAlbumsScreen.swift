import MapKit
import Photos
import SwiftUI

struct EventAlbumsDestination: Hashable {}

/// Event Albums (FS-25.03): settings, preview, writing, done. Compact width
/// pushes the preview as its own screen; regular width (iPad, the Duo's inner
/// screen) puts settings and preview side by side, Create under the list.
struct EventAlbumsScreen: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(PhotoLibraryService.self) private var photoLibrary
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The frame's flag, not `\.shellContext`: a pushed Event Albums gets
    /// only the flag (`CollectionsDestinations.framed`), and its content
    /// already lays out the frame's way by it (row 22c5 review).
    @Environment(\.isInShellFrame) private var isInShellFrame
    @State private var model: EventAlbumsModel?
    /// The window's width: regular width alone also covers the Duo's inner
    /// display held upright (669pt), where the 420pt settings column left
    /// the preview 249pt. Narrow until measured, like the other
    /// `WideLayout` screens.
    @State private var width: CGFloat = 0

    private var isWide: Bool {
        sizeClass == .regular && width >= WideLayout.minimumWidth
    }

    var body: some View {
        Group {
            if let model {
                EventAlbumsContent(model: model, isWide: isWide)
            } else {
                ProgressView()
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        // The iPad frame titles a row's page on the left, as the Library
        // does (board `IP_EventAlbums`); as a sidebar row it has no Back,
        // pushed it sits after Back as Backup's does.
        .navigationTitle(!isInShellFrame ? Text("Event Albums", comment: "Event Albums screen title (FS-25)") : Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isInShellFrame {
                ToolbarItem(placement: .topBarLeading) {
                    ShellToolbarTitle(title: String(localized: "Event Albums", comment: "Event Albums screen title (FS-25)"), subtitle: "")
                        .padding(.horizontal, AppTheme.Spacing.sm)
                }
            }
        }
        .task {
            #if DEBUG && os(iOS)
            // `-ShotDexDemoEvents`: an in-memory library and Photos (no PhotoKit writes).
            if model == nil, let demo = await EventAlbumsDemo.model() { model = demo }
            #endif
            if model == nil {
                let library = photoLibrary
                model = EventAlbumsModel(database: dependencies.database,
                                         photos: LiveEventAlbumPhotos(writes: dependencies.photoLibraryWrites),
                                         canWrite: { library.authorizationState == .authorized })
            }
            await model?.load()
        }
    }
}

private struct EventAlbumsContent: View {
    @Environment(\.theme) private var theme
    @Bindable var model: EventAlbumsModel
    let isWide: Bool
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.isInShellFrame) private var isInShellFrame
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsPreview = false
    @State private var addingPlace = false
    @State private var confirmsRemove = false

    var body: some View {
        content
            // Outside the phase switch, so it survives the switch to writing
            // and can be popped: once Create starts, the writing and done
            // states belong to the screen underneath.
            .navigationDestination(isPresented: $showsPreview) {
                // The pushed preview follows the phase too: after Create it
                // shows the writing and done states in place, so it never
                // sits on screen as an emptied list.
                Group {
                    if model.phase == .ready {
                        EventAlbumsPreviewList(model: model)
                            .navigationTitle(Text("\(model.newEvents.count) Albums", comment: "Event Albums preview title: how many albums would be made"))
                            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(create: true) }
                    } else {
                        content
                            .navigationTitle(Text("Event Albums", comment: "Event Albums screen title (FS-25)"))
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
            }
            // Here, not on the settings list: rotating the Duo across
            // `WideLayout.minimumWidth` swaps the list between the frame
            // column and the single column, and a presentation attached to
            // the swapped subtree would be dropped mid-way.
            .sheet(isPresented: $addingPlace) {
                AddEventPlaceSheet { name, coordinate in
                    model.addPlace(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
                }
            }
            .confirmationDialog(
                Text("Remove \(model.madeAlbumCount) albums ShotDex made? Your photos stay in your library.",
                     comment: "Event Albums: confirm removing every album ShotDex made"),
                isPresented: $confirmsRemove, titleVisibility: .visible
            ) {
                Button(String(localized: "Remove Albums", comment: "Event Albums: confirm removal"), role: .destructive) {
                    Task { await model.removeAll() }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView()
        case .needsFullAccess:
            ThemeEmptyState {
                Label(String(localized: "Event Albums needs Full Photos Access.", comment: "Event Albums: limited or denied access"), systemImage: "photo.on.rectangle.angled")
            } actions: {
                Button(String(localized: "Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        case .writing(let progress):
            if isFrame {
                // IP_EventAlbumsWriting: the settings stay, locked, beside the progress.
                frameColumns(locked: true) {
                    EventAlbumsFrameWritingPane(progress: progress, keepsUnprocessed: model.settings.keepsUnprocessed)
                        .safeAreaInset(edge: .bottom, spacing: 0) { frameStopBar }
                }
            } else {
                // A phone-width column on wide screens, not a 1,300pt bar (wide-screen rule).
                EventAlbumsWritingView(progress: progress, stop: model.stop)
                    .frame(maxWidth: 560)
            }
        case .done(let albums, let eventPhotos, let unprocessed):
            if isFrame {
                // IP_EventAlbumsDone: the result in the preview's place.
                frameColumns(locked: false) {
                    EventAlbumsDoneView(model: model, albums: albums, eventPhotos: eventPhotos, unprocessed: unprocessed,
                                        confirmsRemove: $confirmsRemove, isFrame: true)
                }
            } else {
                EventAlbumsDoneView(model: model, albums: albums, eventPhotos: eventPhotos, unprocessed: unprocessed,
                                    confirmsRemove: $confirmsRemove)
                    .frame(maxWidth: 560)
            }
        case .ready:
            ready
        }
    }

    @ViewBuilder
    private var ready: some View {
        if isWide {
            frameColumns(locked: false) {
                // No pushed screen to title it here, so the list heads itself (IP_/DI_EventAlbums).
                EventAlbumsPreviewList(model: model, showsHeading: true)
                    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(create: true) }
            }
        } else {
            settingsList
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(create: false) }
        }
    }

    /// The iPad frame (FS-21 AC-67): settings and the right pane stay side
    /// by side through writing and done, as the `IP_EventAlbums*` boards draw
    /// them. The Duo's inner display keeps its own writing and done screens.
    private var isFrame: Bool { isWide && isInShellFrame }

    private func frameColumns(locked: Bool, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 0) {
            // FS-25.03 §6: 420 on the iPad, 360 on the Duo's 951pt inner display.
            settingsList
                .frame(width: isDuoInner ? 360 : 420)
                // Nothing in it may change while Photos is being written.
                .disabled(locked)
                .opacity(locked ? 0.5 : 1)
                // VoiceOver goes straight to the progress, not through dimmed rows.
                .accessibilityHidden(locked)
            Hairline()
            trailing()
        }
    }

    /// Under the progress (IP_EventAlbumsWriting): why the settings are
    /// greyed out, and Stop at Create's place.
    private var frameStopBar: some View {
        // Stacked at accessibility sizes, as the Create bar does.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppTheme.Spacing.sm))
            : AnyLayout(HStackLayout(spacing: AppTheme.Spacing.md))
        return ThemeActionBar { layout {
            Text("Writing to Photos · settings are locked until it finishes",
                 comment: "Event Albums iPad: status line beside Stop while albums are written")
                .font(.footnote)
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(String(localized: "Stop", comment: "Event Albums: stop writing"), action: model.stop)
                // Grey, as the board draws it: Stop is not the accent action.
                .buttonStyle(.primaryAction(.secondary))
                .fixedSize()
        } }
    }

    private var settingsList: some View {
        List {
            if !model.isFirstRun {
                Section {
                    Label {
                        VStack(alignment: .leading) {
                            Text("\(model.madeAlbumCount) Albums", comment: "Event Albums: albums already made")
                            Text("\(model.madePhotoCount) photos · ShotDex Events", comment: "Event Albums: photos in made albums and the folder name")
                                .font(.subheadline).foregroundStyle(theme.textSecondary)
                        }
                    } icon: { Image(systemName: "mappin.and.ellipse").foregroundStyle(theme.textSecondary) }
                    Toggle(isOn: Binding(get: { model.settings.keepsUnprocessed }, set: model.setKeepsUnprocessed)) {
                        Text("Unprocessed Album", comment: "Event Albums toggle: keep an album of every photo not in an event")
                    }
                    Button(String(localized: "Remove These Albums…", comment: "Event Albums: delete every album ShotDex made"), role: .destructive) {
                        confirmsRemove = true
                    }
                } header: {
                    ListSectionHeader(Text("In Photos Now", comment: "Event Albums section: what is already in Photos"))
                }
            } else {
                Section {
                    Text("Finds the days you took lots of photos away from home and makes an album for each one in Photos.",
                         comment: "Event Albums intro")
                        .font(.subheadline).foregroundStyle(theme.textSecondary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.lg, bottom: 0, trailing: AppTheme.Spacing.lg))
                }
            }
            Section {
                ForEach(model.places) { place in
                    Toggle(isOn: Binding(get: { place.isEnabled }, set: { model.setPlace(place.id, enabled: $0) })) {
                        Label {
                            VStack(alignment: .leading) {
                                Text(place.name)
                                if place.kind != .custom {
                                    Text(placeDetail(place)).font(.subheadline).foregroundStyle(theme.textSecondary)
                                }
                            }
                        } icon: { Image(systemName: icon(for: place.kind)).foregroundStyle(theme.textSecondary) }
                    }
                    // On means "left out": VoiceOver says so (board `IP_EventAlbums`).
                    .accessibilityLabel(Text("Skip \(place.name)", comment: "Event Albums: VoiceOver name of a place's switch, on = photos there are left out"))
                    .accessibilityHint(place.kind == .custom ? "" : placeDetail(place))
                    .swipeActions {
                        if place.kind == .custom {
                            Button(String(localized: "Delete"), role: .destructive) { model.deletePlace(place.id) }
                        }
                    }
                }
                Button {
                    addingPlace = true
                } label: {
                    Label(String(localized: "Add Place…", comment: "Event Albums: add a place to skip"), systemImage: "plus")
                }
                // Accent is the bar's Preview action; a row action reads white.
                .foregroundStyle(theme.textPrimary)
            } header: {
                ListSectionHeader(Text("Skip These Places", comment: "Event Albums section: home, work and other places left out"))
            } footer: {
                Text("Found from where you take photos most often. Photos taken here never go into an event album.",
                     comment: "Event Albums: footer under the places")
            }
            Section {
                Stepper(value: Binding(get: { model.settings.minimumPhotos }, set: model.setMinimumPhotos),
                        in: EventGrouper.Settings.range) {
                    Text("\(model.settings.minimumPhotos) or more photos in a day", comment: "Event Albums: the threshold for an event")
                        .monospacedDigit()
                }
                Toggle(isOn: Binding(get: { model.settings.joinsDays }, set: model.setJoinsDays)) {
                    VStack(alignment: .leading) {
                        Text("Join Days in a Row", comment: "Event Albums toggle: one album per trip")
                        Text("Same city, one album per trip", comment: "Event Albums: detail under Join Days in a Row")
                            .font(.subheadline).foregroundStyle(theme.textSecondary)
                    }
                }
            } header: {
                ListSectionHeader(Text("An Event Is", comment: "Event Albums section: what counts as an event"))
            } footer: {
                Text(model.isFirstRun ? "A photo or two on a day is left alone."
                     : "Changes apply to new events only. Albums already in Photos stay as they are.",
                     comment: "Event Albums: footer under the event settings")
            }
            if model.isFirstRun {
                Section {
                    Toggle(isOn: Binding(get: { model.settings.keepsUnprocessed }, set: model.setKeepsUnprocessed)) {
                        VStack(alignment: .leading) {
                            Text("Unprocessed Album", comment: "Event Albums toggle: keep an album of every photo not in an event")
                            Text("Everything not put in an event", comment: "Event Albums: detail under Unprocessed Album")
                                .font(.subheadline).foregroundStyle(theme.textSecondary)
                        }
                    }
                } header: {
                    ListSectionHeader(Text("In Photos", comment: "Event Albums section: what goes into Photos"))
                } footer: {
                    Text("In a folder named ShotDex Events, called like “2009-03-03 Dublin 024”. Rename them in Photos anytime.",
                         comment: "Event Albums: footer explaining folder and album names")
                }
            }
        }
        .listStyle(.insetGrouped)
        .themedList()
    }

    @ViewBuilder
    private func bottomBar(create: Bool) -> some View {
        // At accessibility sizes the row would squeeze the line into a
        // column of single words: stack it as the phone does.
        if create && isWide && !isDuoInner && !dynamicTypeSize.isAccessibilitySize {
            // A narrow regular window (Split View, Stage Manager) leaves the
            // line no room beside Create: stack it there too.
            ViewThatFits(in: .horizontal) {
                frameCreateBar
                stackedBar(create: true)
            }
        } else {
            stackedBar(create: create)
        }
    }

    /// The iPad frame (FS-21 AC-67, board `IP_EventAlbums`): one row under
    /// the preview — what Create does on the left, Create at its own width
    /// on the right, as a Mac window's footer.
    /// Below this the status line would wrap word by word beside Create.
    private static let frameStatusMinWidth: CGFloat = 200

    private var frameCreateBar: some View {
        ThemeActionBar { HStack(spacing: AppTheme.Spacing.md) {
            if let message = statusLine(create: true) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
                    .frame(minWidth: Self.frameStatusMinWidth, idealWidth: Self.frameStatusMinWidth, maxWidth: .infinity, alignment: .leading)
                    // Wraps beside Create rather than making ViewThatFits drop
                    // to the stacked bar whenever the line is long.
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Spacer(minLength: 0)
            }
            Button {
                model.create()
            } label: {
                Text(buttonTitle(create: true))
            }
            .buttonStyle(.primaryAction)
            .fixedSize()
            .disabled(model.newEvents.isEmpty || model.chosenEvents.isEmpty)
        } }
    }

    private func stackedBar(create: Bool) -> some View {
        ThemeActionBar { VStack(spacing: AppTheme.Spacing.sm) {
            if let message = statusLine(create: create) {
                Text(message).font(.footnote).foregroundStyle(theme.textSecondary).multilineTextAlignment(.center)
            }
            Button {
                if create { model.create() } else { showsPreview = true }
            } label: {
                Text(buttonTitle(create: create))
            }
            .buttonStyle(.primaryAction)
            .disabled(model.newEvents.isEmpty || (create && model.chosenEvents.isEmpty))
        } }
    }

    /// The line above the button. Settings counts what goes where (PH_EventAlbums);
    /// the preview, next to Create, says what Create will and will not do.
    private func statusLine(create: Bool) -> String? {
        if let error = model.errorMessage { return error }
        if !model.hasLocations {
            return String(localized: "None of your photos have a location, so there are no events to find.", comment: "Event Albums: no GPS at all")
        }
        if model.newEvents.isEmpty {
            if !model.isFirstRun {
                return String(localized: "No new events. New photos go into your albums on their own.", comment: "Event Albums: albums exist, nothing new waits")
            }
            return String(localized: "No days with \(model.settings.minimumPhotos) or more photos away from your places.", comment: "Event Albums: nothing found")
        }
        var line = create
            ? String(localized: "\(model.chosenPhotoCount) photos · photos are not moved or copied",
                     comment: "Event Albums: count line above Create")
            : String(localized: "\(model.chosenPhotoCount) photos in events · \(model.unprocessedCount) unprocessed",
                     comment: "Event Albums: count line above the button")
        if model.photosWithoutPlaceName > 0 {
            line = String(localized: "Some places have no name yet. Albums get a date for now and are renamed later.",
                          comment: "Event Albums: some places not looked up yet") + "\n" + line
        }
        return line
    }

    private func buttonTitle(create: Bool) -> String {
        let count = create ? model.chosenEvents.count : model.newEvents.count
        if create {
            if count == 0 { return String(localized: "Create Albums", comment: "Event Albums: the Create button with nothing chosen") }
            return count == 1
                ? String(localized: "Create 1 Album", comment: "Event Albums: write the one chosen album to Photos")
                : String(localized: "Create \(count) Albums", comment: "Event Albums: write the chosen albums to Photos")
        }
        if count == 0 { return String(localized: "Preview Albums", comment: "Event Albums: the Preview button with nothing to show") }
        return model.isFirstRun
            ? String(localized: "Preview \(count) Albums", comment: "Event Albums: open the preview list")
            : String(localized: "Preview \(count) New Albums", comment: "Event Albums: open the preview of new events")
    }

    private func placeDetail(_ place: FrequentPlace) -> String {
        let share = place.shareOfDays.formatted(.percent.precision(.fractionLength(0)))
        let days = String(localized: "On \(share) of days", comment: "Event Albums: how often the person photographs at this place")
        return [days, place.areaName].compactMap { $0 }.joined(separator: " · ")
    }

    private func icon(for kind: FrequentPlace.Kind) -> String {
        switch kind {
        case .home: "house"
        case .work: "briefcase"
        case .frequent, .custom: "mappin"
        }
    }
}

/// The albums that Create would make, by year; tap to leave one out.
struct EventAlbumsPreviewList: View {
    @Environment(\.theme) private var theme
    @Bindable var model: EventAlbumsModel
    /// Wide layouts: "312 Albums" over the hint, as the boards draw it.
    /// The phone's pushed preview has it as its navigation title instead.
    var showsHeading = false

    var body: some View {
        List {
            Section {
                // Nothing to count: the line above Create says why, a "0 Albums" title would not.
                if showsHeading, !model.newEvents.isEmpty {
                    Text("\(model.newEvents.count) Albums", comment: "Event Albums preview title: how many albums would be made")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .accessibilityAddTraits(.isHeader)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.lg, bottom: 0, trailing: AppTheme.Spacing.lg))
                        .listRowSeparator(.hidden)
                }
                Text("Tap a row to leave it out. Nothing is written to Photos until you tap Create.",
                     comment: "Event Albums preview: how the list works")
                    .font(.subheadline).foregroundStyle(theme.textSecondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.lg, bottom: 0, trailing: AppTheme.Spacing.lg))
            }
            ForEach(model.eventsByYear, id: \.year) { group in
                Section {
                    ForEach(group.events) { event in
                        EventAlbumRow(event: event, isChosen: !model.leftOut.contains(event.key)) { model.toggle(event.key) }
                    }
                } header: {
                    ListSectionHeader(Text(verbatim: group.year))
                }
            }
        }
        .listStyle(.insetGrouped)
        .themedList()
    }
}

private struct EventAlbumRow: View {
    @Environment(\.theme) private var theme
    let event: EventCandidate
    let isChosen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: AppTheme.Spacing.md) {
                EventAlbumThumbnail(assetId: event.assetIds.first)
                    .opacity(isChosen ? 1 : 0.4)
                VStack(alignment: .leading) {
                    Text(EventAlbumNaming.title(for: event))
                        .foregroundStyle(isChosen ? theme.textPrimary : theme.textTertiary)
                    Text(detail).font(.subheadline).foregroundStyle(theme.textSecondary)
                }
                Spacer()
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isChosen ? theme.accent : theme.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var detail: String {
        if event.dayCount > 1 {
            return String(localized: "\(event.photoCount) photos · \(event.dayCount) days", comment: "Event Albums row: photos and days of a trip")
        }
        let weekday = event.startDate.formatted(.dateTime.weekday(.wide))
        return String(localized: "\(event.photoCount) photos · \(weekday)", comment: "Event Albums row: photos and weekday")
    }
}

/// First photo of the event, small. Local only: no iCloud download for a
/// 44pt cell.
private struct EventAlbumThumbnail: View {
    @Environment(\.theme) private var theme
    @Environment(PhotoLibraryService.self) private var photoLibrary
    let assetId: String?
    @State private var image: UIImage?
    @State private var requestId: PHImageRequestID?

    var body: some View {
        RoundedRectangle.app(AppTheme.Radius.sm)
            .fill(theme.fill)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
            .accessibilityHidden(true)
            .onAppear {
                guard let assetId, image == nil,
                      let asset = PhotoLibraryService.fetchAssets(ids: [assetId]).first else { return }
                let pixels = 44 * ActiveDisplay.scale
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

private struct EventAlbumsWritingView: View {
    @Environment(\.theme) private var theme
    let progress: EventAlbumWriter.Progress
    let stop: () -> Void

    var body: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            Spacer()
            Text("Creating Albums…", comment: "Event Albums: writing to Photos").font(.title2.bold())
            ProgressView(value: Double(progress.albumsDone), total: Double(max(progress.albumsTotal, 1)))
            List {
                LabeledContent(String(localized: "Albums", comment: "Event Albums progress row"),
                               value: String(localized: "\(progress.albumsDone) of \(progress.albumsTotal)", comment: "Event Albums progress: n of total"))
                LabeledContent(String(localized: "Photos added", comment: "Event Albums progress row"),
                               value: String(localized: "\(progress.photosDone) of \(progress.photosTotal)", comment: "Event Albums progress: n of total"))
            }
            .listStyle(.insetGrouped)
            .themedList()
            .frame(maxHeight: 140)
            .scrollDisabled(true)
            Text("If you leave or ShotDex closes, it picks up where it stopped next time. Albums already made stay in Photos.",
                 comment: "Event Albums: writing can resume")
                .font(.footnote).foregroundStyle(theme.textSecondary).multilineTextAlignment(.center)
            Spacer()
            Button(String(localized: "Stop", comment: "Event Albums: stop writing"), action: stop)
                .buttonStyle(.primaryAction(.secondary))
        }
        .padding(AppTheme.Spacing.lg)
    }
}

private struct EventAlbumsDoneView: View {
    @Environment(\.theme) private var theme
    let model: EventAlbumsModel
    let albums: Int
    let eventPhotos: Int
    let unprocessed: Int
    @Binding var confirmsRemove: Bool
    /// iPad frame (IP_EventAlbumsDone): Open Photos at its own width on the
    /// right of the bar, as Create was; rows carry their icons.
    var isFrame = false

    var body: some View {
        List {
            Section {
                VStack(spacing: AppTheme.Spacing.sm) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(.green)
                    Text("\(albums) Albums in Photos", comment: "Event Albums done: how many albums were made").font(.title2.bold())
                    Text("In the folder ShotDex Events", comment: "Event Albums done: where the albums are").foregroundStyle(theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                LabeledContent {
                    Text("\(eventPhotos) photos", comment: "Event Albums: photo count")
                } label: {
                    doneRowLabel(String(localized: "Event albums", comment: "Event Albums done row"), systemImage: "mappin.and.ellipse")
                }
                if model.settings.keepsUnprocessed {
                    LabeledContent {
                        Text("\(unprocessed) photos", comment: "Event Albums: photo count")
                    } label: {
                        doneRowLabel(String(localized: "Unprocessed", comment: "Event Albums done row"), systemImage: "line.3.horizontal")
                    }
                }
            } footer: {
                Text("Unprocessed holds every photo not in an event, including Home and Work. New photos join these albums on their own; new events wait here for you. Renamed or deleted albums are left alone.",
                     comment: "Event Albums done: what happens next")
            }
            Section {
                Button(String(localized: "Remove These Albums…"), role: .destructive) { confirmsRemove = true }
            } footer: {
                Text("Removes only the albums ShotDex made. Your photos stay in your library.", comment: "Event Albums: what Remove does")
            }
        }
        .listStyle(.insetGrouped)
        .themedList()
        .themeActionBar {
            Button {
                if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
            } label: {
                Text("Open Photos", comment: "Event Albums: open the Photos app")
            }
            .buttonStyle(.primaryAction)
            .fixedSize(horizontal: isFrame, vertical: false)
            .frame(maxWidth: .infinity, alignment: isFrame ? .trailing : .center)
        }
        .confirmationDialog(
            Text("Remove \(albums) albums ShotDex made? Your photos stay in your library.", comment: "Event Albums: confirm removing every album ShotDex made"),
            isPresented: $confirmsRemove, titleVisibility: .visible
        ) {
            Button(String(localized: "Remove Albums"), role: .destructive) { Task { await model.removeAll() } }
        }
    }
}

extension EventAlbumsDoneView {
    /// The phone keeps plain rows; the iPad frame gives each its glyph.
    @ViewBuilder
    fileprivate func doneRowLabel(_ title: String, systemImage: String) -> some View {
        if isFrame {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(theme.textSecondary)
            }
        } else {
            Text(title)
        }
    }
}

/// Writing in the iPad frame (IP_EventAlbumsWriting): where it is in the
/// preview's place, one bar per count, Unprocessed after the albums.
private struct EventAlbumsFrameWritingPane: View {
    @Environment(\.theme) private var theme
    let progress: EventAlbumWriter.Progress
    let keepsUnprocessed: Bool

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    Text("Creating albums… \(progress.albumsDone) of \(progress.albumsTotal)",
                         comment: "Event Albums iPad: writing progress heading")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .accessibilityAddTraits(.isHeader)
                    Text("Adding photos… \(progress.photosDone) of \(progress.photosTotal)",
                         comment: "Event Albums iPad: photos progress under the heading")
                        .font(.subheadline)
                        .foregroundStyle(theme.textSecondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: AppTheme.Spacing.lg, bottom: 0, trailing: AppTheme.Spacing.lg))
            }
            Section {
                progressRow(String(localized: "Albums", comment: "Event Albums progress row"),
                            done: progress.albumsDone, total: progress.albumsTotal)
                progressRow(String(localized: "Photos added", comment: "Event Albums progress row"),
                            done: progress.photosDone, total: progress.photosTotal)
                if keepsUnprocessed {
                    LabeledContent(String(localized: "Unprocessed", comment: "Event Albums done row")) {
                        Text("Next", comment: "Event Albums iPad: the Unprocessed album is written after the event albums")
                    }
                    .foregroundStyle(theme.textSecondary)
                }
            } footer: {
                Text("If you leave or ShotDex closes, it picks up where it stopped next time. Albums already made stay in Photos.",
                     comment: "Event Albums: writing can resume")
            }
        }
        .listStyle(.insetGrouped)
        .themedList()
    }

    private func progressRow(_ title: String, done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            LabeledContent(title) {
                Text("\(done) of \(total)", comment: "Event Albums progress: n of total").monospacedDigit()
            }
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Add Place…: move the map until the pin sits on the place, name it.
private struct AddEventPlaceSheet: View {
    let add: (String, CLLocationCoordinate2D) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var center = CLLocationCoordinate2D(latitude: 21.0278, longitude: 105.8342)
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField(String(localized: "Name", comment: "Event Albums Add Place: name field"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .padding(AppTheme.Spacing.lg)
                Map(position: $position)
                    .onMapCameraChange { center = $0.region.center }
                    .overlay {
                        Image(systemName: "mappin")
                            .font(.title)
                            .foregroundStyle(.red)
                            .accessibilityLabel(Text("Place pin", comment: "Event Albums Add Place: the pin at the map centre"))
                    }
            }
            .navigationTitle(Text("Add Place", comment: "Event Albums Add Place sheet title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Add")) { add(name, center); dismiss() }
                }
            }
        }
    }
}

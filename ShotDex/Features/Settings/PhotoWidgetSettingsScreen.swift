import SwiftUI
import UIKit

/// Everything one photo widget shows — its picture, what is written over it,
/// and how — written to the App Group the widget reads.
///
/// One scrolling list for one design (FS-08.04 §3): the preview is its first
/// row, the Size menu under it, then one segmented control — the four tabs —
/// and the rows of the tab chosen. Every other choice is a menu row, so the
/// screen has a single segmented control on it. When the preview scrolls
/// away a mini strip pins under the navigation bar and brings it back.
struct PhotoWidgetSettingsScreen: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    let designId: String

    @Environment(AppDependencies.self) private var dependencies

    @State private var isPhotoPickerPresented = false
    @State private var isAlbumPickerPresented = false
    @State private var isFontPickerPresented = false
    @State private var isCustomTimeFormatPresented = false
    @State private var isCustomDateFormatPresented = false
    /// Ticks the preview so a clock reads like a clock rather than a frozen
    /// label.
    @State private var previewDate = Date.now
    @State private var weather: WeatherSnapshot?
    @State private var calendarSnapshot: CalendarSnapshot?
    @State private var previewFamily: PhotoWidgetPreviewFamily = Self.initialFamily

    /// Medium, or — in a debug build — the size named by the
    /// `-ShotDexWidgetPreviewFamily tall` launch argument, because a UI test
    /// cannot pick from a SwiftUI menu on the Duo's inner screen.
    private static var initialFamily: PhotoWidgetPreviewFamily {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "ShotDexWidgetPreviewFamily"),
           let family = PhotoWidgetPreviewFamily(rawValue: name) {
            return family
        }
        #endif
        return .medium
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var calendarAccess: CalendarSnapshotWriter.Access = .notDetermined
    /// Media Library access and the song the preview draws on its Music line
    /// (FS-08.04 §5e).
    @State private var musicAccess: MusicNowPlaying.Access = .notAsked
    @State private var nowPlaying: MusicNowPlaying?
    @State private var locationAccess: WidgetLocationProvider.Access = .notDetermined
    @State private var previewImage: Image?
    @State private var previewImageAspect: Double = 1
    @State private var previewLuma: PhotoWidgetLumaGrid?
    @State private var selectedComponent: PhotoWidgetComponent?
    @State private var tab: PhotoWidgetSettingsTab = .content
    /// Where the widget's bottom edge is in the list, and where the list's
    /// visible area starts: the mini strip shows once the first is above the
    /// second.
    @State private var previewBottom: CGFloat = .infinity
    @State private var listTopInset: CGFloat = 0
    @State private var listFrame = ListFrame()
    private var isPreviewHidden: Bool { previewBottom < listTopInset + AppTheme.Spacing.xl }

    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private static let regularColumnWidth = AppTheme.Size.settingsEditorColumnWidth
    /// Where a row under a Content switch starts on the phone: under the
    /// switch's title — the 16 inset, the label's icon column and its gap,
    /// as the system lays out a `Label` in a list row (PH_WidgetSettings).
    private static let compactSubRowLeading: CGFloat = 54

    /// `nil` keeps the inset-grouped list's own margins — the phone's. The
    /// list scrolls under the iPad's floating sidebar, so its content margins
    /// count from the screen edge: the sidebar's safe-area inset is added to
    /// centre the column in what is left.
    private var columnMargins: (leading: CGFloat, trailing: CGFloat)? {
        guard isRegularWidth, listFrame.width > Self.regularColumnWidth else { return nil }
        let side = (listFrame.width - Self.regularColumnWidth) / 2
        return (listFrame.leadingInset + side, listFrame.trailingInset + side)
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: AppTheme.Spacing.sm, leading: AppTheme.Spacing.lg, bottom: AppTheme.Spacing.sm, trailing: AppTheme.Spacing.lg)
    }

    private var subRowInsets: EdgeInsets {
        EdgeInsets(
            top: AppTheme.Spacing.sm,
            leading: isRegularWidth ? AppTheme.Spacing.lg : Self.compactSubRowLeading,
            bottom: AppTheme.Spacing.sm,
            trailing: AppTheme.Spacing.lg
        )
    }

    private var store: PhotoWidgetSettingsStore { dependencies.photoWidgetSettings }
    private var designName: String { store.design(id: designId).name }
    private var settings: PhotoWidgetSettings { store.settings(for: designId) }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                previewSection
                Group {
                    sizeSection
                    tabSection
                    switch tab {
                    case .content:
                        timeAndDateSection
                        calendarSection
                        weatherSection
                        musicSection
                    case .photo:
                        effectsSection
                        sourceSection
                        framingSection
                    case .textAndColor:
                        typefaceSection
                        textSizeSection
                    case .layout:
                        arrangementSection
                    }
                }
                .listRowInsets(rowInsets)
            }
            .listStyle(.insetGrouped)
            // The board's row: 52pt on the phone, 44 in the iPad's column
            // (PH_/IP_WidgetSettings). The rows' own vertical inset is 8, so
            // a one-line row is this tall and a two-line row still breathes.
            .environment(\.defaultMinListRowHeight, isRegularWidth ? AppTheme.Size.minTouch : AppTheme.Size.rowMinHeight)
            .modifier(ColumnMargins(margins: columnMargins))
            .onGeometryChange(for: ListFrame.self) { proxy in
                ListFrame(width: proxy.size.width, leadingInset: proxy.safeAreaInsets.leading, trailingInset: proxy.safeAreaInsets.trailing)
            } action: { listFrame = $0 }
            // The board's rhythm (PH_WidgetSettings): 8 under the preview's
            // line, 16 between the size, the tabs and the first card — the
            // default 35 pushed the tabs a card lower.
            .listSectionSpacing(AppTheme.Spacing.lg)
            .contentMargins(.top, isRegularWidth ? AppTheme.Spacing.md : 0, for: .scrollContent)
            .themedList()
            .coordinateSpace(.named(Self.listSpace))
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { listTopInset = $0 }
            .overlay(alignment: .top) {
                if isPreviewHidden {
                    miniStrip {
                        withAnimation(AppTheme.Motion.standard) {
                            proxy.scrollTo(Self.previewAnchor, anchor: .top)
                        }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(AppTheme.Motion.standard, value: isPreviewHidden)
        }
        .background(theme.page)
        .navigationTitle(designName)
        .navigationBarTitleDisplayMode(.inline)
        // An editor of its own: the board draws no tab bar under it.
        .toolbar(.hidden, for: .tabBar)
        .onAppear { tab = PhotoWidgetSettingsTab.remembered(for: designId) }
        .onChange(of: tab) { _, tab in PhotoWidgetSettingsTab.remember(tab, for: designId) }
        .onChange(of: selectedComponent) { previous, current in
            // Picking a line is a request to go where it is edited — Layout,
            // unless the user is already styling lines on Text & Color.
            // Only on the way *into* a selection: deselecting keeps the tab.
            guard previous == nil, current != nil, tab != .textAndColor else { return }
            tab = .layout
        }
        .sheet(isPresented: $isPhotoPickerPresented) {
            PhotoWidgetPhotoPicker { assetId in
                store.update(designId) { $0.source = .photo(assetId: assetId) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $isAlbumPickerPresented) {
            NavigationStack {
                PhotoWidgetAlbumPicker { collectionId, title in
                    store.update(designId) {
                        // A newly chosen album starts on the hour (FS-08.04 §5b).
                        if case .album = $0.source {} else { $0.rotation = .hourly }
                        $0.source = .album(collectionId: collectionId, title: title)
                    }
                }
            }
            .environment(dependencies)
        }
        .sheet(isPresented: $isFontPickerPresented) {
            PhotoWidgetFontPicker { choice in
                updateStyle(
                    widget: {
                        $0.fontPostScriptName = choice.postScriptName
                        $0.fontDisplayName = choice.displayName
                    },
                    line: {
                        $0.fontPostScriptName = choice.postScriptName
                        $0.fontDisplayName = choice.displayName
                    }
                )
            }
        }
        .alert("Time Format", isPresented: $isCustomTimeFormatPresented) {
            customFormatFields(isTime: true)
        } message: {
            Text("A date format pattern, like h:mm a. Seconds are removed — a widget is redrawn once a minute at best.")
        }
        .alert("Date Format", isPresented: $isCustomDateFormatPresented) {
            customFormatFields(isTime: false)
        } message: {
            Text("A date format pattern, like EEE d MMM.")
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { date in
            previewDate = date
        }
        .task {
            // The Home Screen's own menu writes the same settings, so the
            // screen re-reads them on the way in rather than showing a copy
            // from launch.
            store.reloadFromDisk()
            weather = WeatherSnapshot.read()
            calendarAccess = dependencies.calendarWidgetWriter.access
            readMusic()
            locationAccess = dependencies.widgetLocation.access
            // The preview shows the coming events, so they are read while it
            // is on screen — a widget that is not placed yet has never had
            // them read for it.
            if settings.showsCalendar, calendarAccess == .granted {
                await dependencies.calendarWidgetWriter.write(force: true)
            }
            calendarSnapshot = CalendarSnapshot.read()
        }
        .task(id: PreviewLoadKey(source: settings.source, isRendering: store.isRendering(designId), outcome: store.renderOutcomes[designId])) {
            await loadPreviewImage()
        }
        // Back from iOS Settings after allowing Music: the row and the preview
        // catch up without leaving the screen.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { readMusic() }
        }
        .onDisappear { store.saveNow() }
    }

    private static let listSpace = "photoWidgetSettingsList"
    private static let previewAnchor = "preview"

    private struct PreviewLoadKey: Equatable {
        let source: PhotoWidgetSettings.Source
        let isRendering: Bool
        let outcome: PhotoWidgetSnapshotWriter.Outcome?
    }

    /// Loads the same file the widget reads, so the preview is framed against
    /// the picture the widget will actually show.
    private func loadPreviewImage() async {
        // The same rule the widget uses to find its frames, so the preview
        // cannot show one picture while the Home Screen shows another.
        let resolved = PhotoWidgetResolvedConfiguration.resolve(
            designId: designId,
            source: settings.source,
            snapshot: { PhotoWidgetSnapshot.read(directoryName: $0) }
        )
        let snapshot = PhotoWidgetSnapshot.read(directoryName: resolved.frameDirectoryName)
        let index = PhotoWidgetSnapshot.frameIndex(
            at: .now, count: snapshot.frames.count, rotation: settings.rotation,
            order: settings.photoOrder, seed: resolved.frameDirectoryName
        )
        guard let index,
              let url = snapshot.imageURL(at: index, directoryName: resolved.frameDirectoryName)
        else {
            previewImage = nil
            previewLuma = nil
            return
        }
        // Decoded and measured off the main actor: the brightness grid is one
        // 16×16 draw, but the decode that feeds it is not.
        let loaded = await Task.detached(priority: .userInitiated) {
            () -> (image: UIImage, luma: PhotoWidgetLumaGrid?)? in
            guard let data = try? Data(contentsOf: url),
                  let image = UIImage(data: data)
            else { return nil }
            return (image, image.cgImage.flatMap(PhotoWidgetLumaGrid.make(from:)))
        }.value
        previewImage = loaded.map { Image(uiImage: $0.image) }
        previewImageAspect = loaded.map {
            $0.image.size.height > 0 ? Double($0.image.size.width / $0.image.size.height) : 1
        } ?? 1
        previewLuma = loaded?.luma
    }

    // MARK: Preview, size and tabs

    /// The preview scrolls with the list (D1): pinned, it took 58–76% of the
    /// Duo's 669pt and left the options a letterbox. The mini strip is what
    /// keeps it a tap away.
    private var previewSection: some View {
        Section {
            VStack(spacing: 0) {
                preview
                    .frame(maxWidth: .infinity)
                    // The strip takes over once the widget's last 20pt slide
                    // under the navigation bar — measured against the list's
                    // own top inset, because the list runs under the bar.
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .named(Self.listSpace)).maxY
                    } action: { maxY in
                        previewBottom = maxY
                    }
                selectionLine
            }
            .id(Self.previewAnchor)
            // The iPad's column frames the preview in a card of its own; the
            // phone shows it on the page (PH_/IP_WidgetSettings).
            .padding(.top, isRegularWidth ? AppTheme.Spacing.xl : 0)
            .listRowBackground(isRegularWidth ? theme.surface : Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
        }
        // 8 from the line under the preview to the Size card (board).
        .listSectionSpacing(AppTheme.Spacing.sm)
    }

    private var preview: some View {
        previewBody
            .environment(\.photoWidgetMusic, previewMusic)
    }

    private var previewBody: some View {
        PhotoWidgetPreview(
            designName: designName,
            settings: settings,
            date: previewDate,
            weather: weather,
            calendarSnapshot: calendarSnapshot,
            family: previewFamily,
            image: previewImage,
            imageAspectRatio: previewImageAspect,
            lumaGrid: previewLuma,
            selection: $selectedComponent,
            onMove: { component, anchor in
                store.update(designId) {
                    $0.setAnchor(
                        anchor,
                        for: component,
                        in: PhotoWidgetComponent.components(settings: $0)
                    )
                }
            },
            onResize: { component, scale in
                store.update(designId) { $0.setScale(scale, for: component) }
            },
            onPhotoTransformChange: { scale, offsetX, offsetY in
                store.update(designId) {
                    $0.photoScale = scale
                    $0.photoOffsetX = offsetX
                    $0.photoOffsetY = offsetY
                }
            },
            allowsPhotoGestures: tab == .photo && !isNoneSource
        )
        .overlay {
            if previewImage == nil, store.isRendering(designId) {
                ProgressView().progressTint()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview of \(designName)")
    }

    /// The one line under the preview that says what a tap does — and, once
    /// a line is picked, which one and how to let go of it. It replaced a row
    /// of chips that was a second segmented control in all but name.
    @ViewBuilder
    private var selectionLine: some View {
        HStack(spacing: AppTheme.Spacing.sm) {
            if let selectedComponent {
                (Text(selectedComponent.title).fontWeight(.semibold)
                    + Text(" selected"))
                    .foregroundStyle(theme.textPrimary)
                Button("Done") { self.selectedComponent = nil }
                    .fontWeight(.semibold)
                    .frame(minWidth: AppTheme.Size.minTouch, minHeight: AppTheme.Size.minTouch)
                    .contentShape(Rectangle())
                    .accessibilityHint("Deselects the line, so the rows edit the whole widget.")
            } else {
                Text(tab == .photo && !isNoneSource
                     ? "Drag to reframe, pinch to zoom"
                     : "Tap a line to edit it")
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch)
    }

    /// Its own card under the preview, so the size reads on every tab
    /// without being a second segmented control.
    private var sizeSection: some View {
        Section {
            menuRow(
                "Size",
                value: previewFamily.title,
                selection: $previewFamily,
                options: availableFamilies.map { ($0, $0.menuTitle) }
            )
        }
    }

    private var availableFamilies: [PhotoWidgetPreviewFamily] {
        PhotoWidgetPreviewFamily.available(
            isPad: UIDevice.current.userInterfaceIdiom == .pad,
            isRegularWidth: horizontalSizeClass == .regular
        )
    }

    private var tabSection: some View {
        Section {
            Picker("Settings Tab", selection: $tab) {
                ForEach(PhotoWidgetSettingsTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .labelsHidden()
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    /// The face itself, shrunk, and the design's name — 60pt, pinned under
    /// the navigation bar while the preview is scrolled away.
    private func miniStrip(onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack(spacing: AppTheme.Spacing.md) {
                miniFace
                VStack(alignment: .leading, spacing: 0) {
                    Text(designName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text("\(previewFamily.title) · Tap to return")
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, AppTheme.Spacing.lg)
            .padding(.trailing, AppTheme.Spacing.xl)
            .frame(maxWidth: .infinity, minHeight: Self.miniStripHeight)
            .background(theme.page)
            .overlay(alignment: .bottom) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mini preview, \(designName)")
        .accessibilityHint("Scrolls back to the preview.")
    }

    private static let miniStripHeight: CGFloat = 60
    private static let miniFaceHeight: CGFloat = 44

    /// The widget's own face at its own point size, scaled to 44pt tall —
    /// a picture of the widget, not of a generic icon.
    private var miniFace: some View {
        let size = previewFamily.pointSize
        let margin = previewFamily.contentMargin
        let face = CGSize(width: max(0, size.width - margin * 2), height: max(0, size.height - margin * 2))
        let scale = Self.miniFaceHeight / size.height
        return ZStack {
            if let previewImage {
                PhotoWidgetImageLayer(image: previewImage, settings: settings, aspectRatio: previewImageAspect)
            } else {
                theme.fillStrong
            }
            if settings.effectArea == .wholePhoto {
                PhotoWidgetEffectLayer(image: previewImage, settings: settings, aspectRatio: previewImageAspect)
            }
            // Inside the same margin the Home Screen keeps, as the big
            // preview does, so both place the lines the same way.
            PhotoWidgetArrangedFace(
                date: previewDate,
                settings: settings,
                size: face,
                weather: weather,
                calendarSnapshot: calendarSnapshot,
                isCompact: previewFamily.isCompact,
                lumaGrid: previewLuma,
                imageAspectRatio: previewImageAspect,
                overlay: { _, _ in EmptyView() }
            )
            .photoWidgetBehindTextEffect(
                image: previewImage, settings: settings, aspectRatio: previewImageAspect, size: face,
                margins: EdgeInsets(top: margin, leading: margin, bottom: margin, trailing: margin)
            )
            .frame(width: face.width, height: face.height)
            .padding(margin)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: size.width * scale, height: Self.miniFaceHeight, alignment: .topLeading)
        .clipShape(RoundedRectangle.app(AppTheme.Radius.sm))
        .environment(\.photoWidgetMusic, previewMusic)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Menu rows

    /// A choice from a short fixed list: name on the left, value and ⌃⌄ on
    /// the right, the system menu on tap (FS-08.04 §3). Rows that push a
    /// screen keep the disclosure chevron instead.
    private func menuRow<Value: Hashable>(
        _ title: LocalizedStringKey,
        value: String,
        selection: Binding<Value>,
        options: [(Value, String)]
    ) -> some View {
        menuRow(title, value: value, selection: selection, options: options) { EmptyView() }
    }

    private func menuRow<Value: Hashable, Extra: View>(
        _ title: LocalizedStringKey,
        value: String,
        selection: Binding<Value>,
        options: [(Value, String)],
        @ViewBuilder extra: () -> Extra
    ) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(options, id: \.0) { option in
                    Text(option.1).tag(option.0)
                }
            }
            .pickerStyle(.inline)
            extra()
        } label: {
            HStack(spacing: AppTheme.Spacing.sm) {
                Text(title)
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: AppTheme.Spacing.md)
                Text(value)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                MenuChevron()
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(value)
    }

    /// A row that opens a screen or a sheet: value, then ›.
    private func pushRow(_ title: LocalizedStringKey, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppTheme.Spacing.sm) {
                Text(title)
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: AppTheme.Spacing.md)
                Text(value)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                DisclosureChevron()
            }
            .contentShape(Rectangle())
        }
    }

    /// The switch that heads each part of the Content tab — always first,
    /// and everything under it hides when it is off.
    private func contentToggle(
        _ title: LocalizedStringKey,
        systemImage: String,
        tint: SettingsTint,
        isOn keyPath: WritableKeyPath<PhotoWidgetSettings, Bool>,
        onTurnOn: (() -> Void)? = nil
    ) -> some View {
        let binding = boolBinding(keyPath)
        return Toggle(isOn: Binding(
            get: { binding.wrappedValue },
            set: { value in
                binding.wrappedValue = value
                if value { onTurnOn?() }
            }
        )) {
            Label {
                Text(title).foregroundStyle(theme.textPrimary)
            } icon: {
                // The iPad board heads each card with the sidebar's tinted
                // tile; the phone board keeps the bare glyph.
                if isRegularWidth {
                    SettingsTileIcon(systemImage: systemImage, tint: tint, isCompact: true)
                } else {
                    Image(systemName: systemImage).foregroundStyle(theme.textSecondary)
                }
            }
        }
    }

    // MARK: Content — time and date

    /// The two switches and their formats: one card on the phone board,
    /// a card each on the iPad board.
    @ViewBuilder
    private var timeAndDateSection: some View {
        if isRegularWidth {
            Section { timeRows }
            Section { dateRows }
        } else {
            Section {
                timeRows
                dateRows
            }
        }
    }

    @ViewBuilder
    private var timeRows: some View {
        contentToggle("Time", systemImage: "clock", tint: .indigo, isOn: \.showsTime)
        if settings.showsTime {
            menuRow(
                isRegularWidth ? "Time Format" : "Format",
                value: formatTitle(settings.timeFormat, presets: PhotoWidgetFormat.timePresets),
                selection: timeFormatBinding,
                options: formatOptions(settings.timeFormat, presets: PhotoWidgetFormat.timePresets)
            ) {
                Button("Custom…") { isCustomTimeFormatPresented = true }
            }
            .listRowInsets(subRowInsets)
        }
    }

    @ViewBuilder
    private var dateRows: some View {
        contentToggle("Date", systemImage: "calendar", tint: .red, isOn: \.showsDate)
        if settings.showsDate {
            menuRow(
                isRegularWidth ? "Date Format" : "Format",
                value: formatTitle(settings.dateFormat, presets: PhotoWidgetFormat.datePresets),
                selection: dateFormatBinding,
                options: formatOptions(settings.dateFormat, presets: PhotoWidgetFormat.datePresets)
            ) {
                Button("Custom…") { isCustomDateFormatPresented = true }
            }
            .listRowInsets(subRowInsets)
        }
    }

    private func formatTitle(_ pattern: String, presets: [(title: String, pattern: String)]) -> String {
        presets.first { $0.pattern == pattern }?.title ?? String(localized: "Custom")
    }

    /// The presets, plus the pattern the user typed when it is none of them —
    /// a menu that cannot show the current value would show a blank.
    private func formatOptions(
        _ pattern: String,
        presets: [(title: String, pattern: String)]
    ) -> [(String, String)] {
        var options = presets.map { ($0.pattern, $0.title) }
        if !presets.contains(where: { $0.pattern == pattern }) {
            options.append((pattern, String(localized: "Custom")))
        }
        return options
    }

    // MARK: Content — calendar

    private var calendarSection: some View {
        Section {
            contentToggle("Calendar", systemImage: "list.bullet.rectangle", tint: .blue, isOn: \.showsCalendar)
            if settings.showsCalendar {
                Group {
                    menuRow(
                        "Style",
                        value: settings.calendarStyle.title,
                        selection: calendarStyleBinding,
                        options: PhotoWidgetSettings.CalendarStyle.allCases.map { ($0, $0.title) }
                    )
                    if settings.calendarStyle.showsGrid {
                        Toggle("Start Weeks on Monday", isOn: boolBinding(\.weekStartsOnMonday))
                    }
                    if settings.calendarStyle.showsEvents {
                        menuRow(
                            "Days",
                            value: "\(settings.calendarDays)",
                            selection: calendarDaysBinding,
                            options: PhotoWidgetSettings.calendarDayChoices.map { ($0, "\($0)") }
                        )
                        if calendarAccess == .granted {
                            NavigationLink {
                                PhotoWidgetCalendarsScreen(designId: designId)
                            } label: {
                                LabeledContent("Calendars", value: calendarsSummary)
                            }
                        }
                        LabeledContent("Calendar Access", value: calendarAccessLabel)
                        if calendarAccess != .granted {
                            Button(calendarAccess == .denied ? "Open Settings" : "Allow Calendar Access") {
                                if calendarAccess == .denied {
                                    openAppSettings()
                                } else {
                                    Task {
                                        _ = await dependencies.calendarWidgetWriter.requestAccess()
                                        calendarAccess = dependencies.calendarWidgetWriter.access
                                        await dependencies.calendarWidgetWriter.write(force: true)
                                        calendarSnapshot = CalendarSnapshot.read()
                                    }
                                }
                            }
                            accessExplanation(
                                "Listing events needs permission to read your calendars. ShotDex asks only when you tap this."
                            )
                        }
                    }
                }
                .listRowInsets(subRowInsets)
            }
        } footer: {
            if settings.showsCalendar, settings.calendarStyle.showsEvents {
                Text("Ended events hide; the rest shows as +N more.")
            }
        }
    }

    private var calendarAccessLabel: String {
        switch calendarAccess {
        case .granted: "Allowed"
        case .denied: "Denied"
        case .notDetermined: "Not Requested"
        }
    }

    // MARK: Content — weather

    private var weatherSection: some View {
        Section {
            contentToggle("Weather", systemImage: "cloud.sun", tint: .teal, isOn: \.showsWeather)
            if settings.showsWeather {
                Group {
                    menuRow(
                        "Units",
                        value: settings.temperatureUnit.title,
                        selection: temperatureUnitBinding,
                        options: PhotoWidgetSettings.TemperatureUnit.allCases.map { ($0, $0.title) }
                    )
                    Toggle("Show High and Low", isOn: boolBinding(\.showsHighLow))
                    Toggle("Show Place", isOn: boolBinding(\.showsWeatherPlace))
                    LabeledContent("Location Access", value: locationAccessLabel)
                    if locationAccess != .granted {
                        Button(locationAccess == .denied ? "Open Settings" : "Allow Location Access") {
                            if locationAccess == .denied {
                                openAppSettings()
                            } else {
                                Task {
                                    await dependencies.widgetLocation.requestAuthorization()
                                    locationAccess = dependencies.widgetLocation.access
                                    guard locationAccess == .granted else { return }
                                    await refreshWeather()
                                }
                            }
                        }
                        accessExplanation(
                            "The weather is for wherever you are. ShotDex asks only when you tap this and rounds the place to about a kilometre."
                        )
                    }
                    LabeledContent("Last Reading", value: weatherAgeLabel)
                }
                .listRowInsets(subRowInsets)
            }
        } footer: {
            if settings.showsWeather {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                    Text("Updates every 3 hours.")
                    // WeatherKit's attribution: the mark and the legal page.
                    Link(destination: URL(string: "https://weatherkit.apple.com/legal-attribution.html")!) {
                        Text(verbatim: "\u{F8FF} Weather — Data Sources")
                    }
                }
            }
        }
    }

    // MARK: Content — music

    private var musicSection: some View {
        Section {
            // Turning the line on is the one moment access is asked for —
            // never when the app opens or the design reloads (AC-59).
            contentToggle("Music", systemImage: "music.note", tint: .pink, isOn: \.showsMusic) {
                guard musicAccess == .notAsked else { return }
                Task { await askForMusic() }
            }
            if settings.showsMusic {
                Group {
                    LabeledContent("Music Access", value: musicAccessLabel)
                    if musicAccess != .allowed {
                        Button(musicAccess == .denied ? "Open Settings" : "Allow Music Access") {
                            if musicAccess == .denied {
                                openAppSettings()
                            } else {
                                Task { await askForMusic() }
                            }
                        }
                        accessExplanation(
                            "The Music line shows what Apple Music is playing. ShotDex asks only when you turn it on."
                        )
                    }
                }
                .listRowInsets(subRowInsets)
            }
        } footer: {
            if settings.showsMusic {
                Text("Apple Music only. The song refreshes with the widget and right after you tap one of its buttons.")
            }
        }
    }

    private var musicAccessLabel: String {
        switch musicAccess {
        case .allowed: "Allowed"
        case .denied: "Denied"
        case .notAsked: "Not Requested"
        }
    }

    /// The song on the preview's Music line: the real one when Apple Music
    /// has one, the sample otherwise so the line can still be placed; and
    /// what the widget itself would say when access is missing.
    private var previewMusic: MusicNowPlaying? {
        guard settings.showsMusic else { return nil }
        guard musicAccess == .allowed else { return MusicNowPlaying(access: musicAccess) }
        if let nowPlaying, nowPlaying.hasItem { return nowPlaying }
        return .sample
    }

    private func readMusic() {
        musicAccess = MusicNowPlayingReader.access
        nowPlaying = musicAccess == .allowed ? MusicNowPlayingReader.read() : nil
    }

    private func askForMusic() async {
        _ = await MusicNowPlayingReader.requestAccess()
        readMusic()
    }

    private var weatherAgeLabel: String {
        guard let weather else { return "None yet" }
        return weather.updatedAt.formatted(date: .omitted, time: .shortened)
    }

    private var locationAccessLabel: String {
        switch locationAccess {
        case .granted: "Allowed"
        case .denied: "Denied"
        case .notDetermined: "Not Requested"
        }
    }

    /// The first reading, right after location access is granted. Later
    /// ones come on the three-hour schedule — there is no Update Now, so one
    /// impatient tap cannot spend the WeatherKit budget.
    private func refreshWeather() async {
        await WeatherSnapshotWriter(location: dependencies.widgetLocation).write(force: true)
        weather = WeatherSnapshot.read()
    }

    /// The sentence that sits above an Allow button, so the permission is
    /// explained where it is granted.
    private func accessExplanation(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(theme.textSecondary)
    }

    // MARK: Photo

    private var effectsSection: some View {
        Section {
            menuRow(
                "Apply To",
                value: settings.effectArea.title,
                selection: Binding(
                    get: { settings.effectArea },
                    set: { value in store.update(designId) { $0.effectArea = value } }
                ),
                options: PhotoWidgetSettings.EffectArea.allCases.map { ($0, $0.title) }
            )
            sliderRow(
                "Brightness",
                readout: PhotoWidgetReadout.signedPercent(settings.photoBrightness),
                value: Binding(
                    get: { settings.photoBrightness },
                    set: { value in store.update(designId) { $0.photoBrightness = value } }
                ),
                range: PhotoWidgetSettings.brightnessRange,
                step: 0.05
            )
            sliderRow(
                "Blur",
                readout: PhotoWidgetReadout.percent(settings.photoBlur, zero: String(localized: "Off")),
                value: Binding(
                    get: { settings.photoBlur },
                    set: { value in store.update(designId) { $0.photoBlur = value } }
                ),
                range: 0...1,
                step: 0.05
            )
        } header: {
            ListSectionHeader(Text("Effects"))
        }
    }

    /// Every slider on this screen: a title, its value in words on the right,
    /// the slider under them. One shape, so Brightness, Blur, the text sizes
    /// and a line's size read the same way.
    @ViewBuilder
    private func sliderRow(
        _ title: LocalizedStringKey,
        readout: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            LabeledContent(title) {
                Text(verbatim: readout).readoutValue(.body)
            }
            Group {
                if let step {
                    Slider(value: value, in: range, step: step)
                } else {
                    Slider(value: value, in: range)
                }
            }
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(verbatim: readout))
        }
    }

    private enum SourceKind: Hashable { case none, photo, album }

    private var sourceKind: SourceKind {
        switch settings.source {
        case .none: .none
        case .photo: .photo
        case .album: .album
        }
    }

    private var sourceSection: some View {
        Section {
            Menu {
                Button("Photo…") { isPhotoPickerPresented = true }
                Button("Album…") { isAlbumPickerPresented = true }
            } label: {
                HStack(spacing: AppTheme.Spacing.sm) {
                    Text("Source").foregroundStyle(theme.textPrimary)
                    Spacer(minLength: AppTheme.Spacing.md)
                    Text(sourceTitle).foregroundStyle(theme.textSecondary)
                    MenuChevron()
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Source")
            .accessibilityValue(sourceTitle)
            switch sourceKind {
            case .photo:
                pushRow("Photo", value: String(localized: "Chosen")) { isPhotoPickerPresented = true }
            case .album:
                pushRow("Album", value: albumTitle ?? "") { isAlbumPickerPresented = true }
                menuRow(
                    "Change Photo",
                    value: settings.rotation.title,
                    selection: rotationBinding,
                    options: PhotoWidgetSettings.Rotation.allCases.map { ($0, $0.title) }
                )
                if settings.rotation != .never {
                    menuRow(
                        "Order",
                        value: settings.photoOrder.title,
                        selection: photoOrderBinding,
                        options: PhotoWidgetSettings.PhotoOrder.allCases.map { ($0, $0.title) }
                    )
                }
            case .none:
                EmptyView()
            }
            if !isNoneSource {
                Button {
                    store.renderPhotos(for: designId)
                } label: {
                    LabeledContent("Refresh Now") {
                        if store.isRendering(designId) {
                            ProgressView().progressTint()
                        }
                    }
                }
                .disabled(store.isRendering(designId))
            }
        } header: {
            ListSectionHeader(Text("Source"))
        } footer: {
            if let sourceProblem { Text(sourceProblem) }
        }
    }

    /// Why the photo chosen is not on the widget, and what to do about it.
    /// Nil while a render runs and after one that went well.
    private var sourceProblem: String? {
        switch store.renderOutcomes[designId] {
        case nil, .ready, .superseded:
            nil
        case .noAccess:
            String(localized: "ShotDex can’t read your photos. Allow access in Settings › Apps › ShotDex › Photos.", comment: "Photo Widget settings: under Source, photo access is off")
        case .notFound:
            sourceKind == .album
                ? String(localized: "ShotDex can’t find this album. Choose another one.", comment: "Photo Widget settings: under Source, the album was deleted or is not shared with ShotDex")
                : String(localized: "ShotDex can’t open this photo. It was deleted, or it isn’t one of the photos you share with ShotDex.", comment: "Photo Widget settings: under Source, the photo is gone or outside limited access")
        case .emptyAlbum:
            String(localized: "No photos in this album.", comment: "Photo Widget settings: under Source, the album is empty or holds only videos")
        case .notDownloaded:
            String(localized: "Some photos didn’t download from iCloud. Check your connection, then tap Refresh Now.", comment: "Photo Widget settings: under Source, an iCloud original could not be fetched")
        }
    }

    private var sourceTitle: String {
        switch sourceKind {
        case .none: String(localized: "None")
        case .photo: String(localized: "Photo")
        case .album: String(localized: "Album")
        }
    }

    @ViewBuilder
    private var framingSection: some View {
        if !isNoneSource {
            Section {
                LabeledContent("Photo Zoom") {
                    Text(verbatim: PhotoWidgetReadout.percent(settings.photoScale))
                        .readoutValue(.body)
                }
                Button("Reset Photo Framing", role: .destructive) {
                    store.update(designId) {
                        $0.photoScale = 1
                        $0.photoOffsetX = 0
                        $0.photoOffsetY = 0
                    }
                }
                .disabled(settings.photoScale == 1 && settings.photoOffsetX == 0 && settings.photoOffsetY == 0)
                Button("Remove Photo", role: .destructive) {
                    store.update(designId) { $0.source = .none }
                }
            } footer: {
                Text("Drag the preview to reframe the photo, pinch to zoom.")
            }
        }
    }

    // MARK: Text & Color

    /// The line Text & Color is editing, or nil for the whole widget
    /// (FS-08.04 §6b).
    private var styledLine: PhotoWidgetComponent? { selectedComponent }

    /// What the rows show: the selected line's style with its overrides laid
    /// over, or the widget's own.
    private var styleSettings: PhotoWidgetSettings {
        styledLine.map { settings.resolved(for: $0) } ?? settings
    }

    /// Writes a style change to the selected line, or to the widget when no
    /// line is selected.
    private func updateStyle(
        widget: @escaping (inout PhotoWidgetSettings) -> Void,
        line: @escaping (inout PhotoWidgetSettings.LineStyle) -> Void
    ) {
        if let styledLine {
            store.update(designId) { $0.updateLineStyle(styledLine, line) }
        } else {
            store.update(designId, widget)
        }
    }

    private var typefaceSection: some View {
        let shown = styleSettings
        return Section {
            pushRow("Typeface", value: shown.fontDisplayName) { isFontPickerPresented = true }
            if !shown.fontPostScriptName.isEmpty {
                Button("Use System Font") {
                    updateStyle(
                        widget: {
                            $0.fontPostScriptName = ""
                            $0.fontDisplayName = "System"
                        },
                        line: {
                            $0.fontPostScriptName = ""
                            $0.fontDisplayName = "System"
                        }
                    )
                }
            }
            if shown.fontPostScriptName.isEmpty {
                Toggle("Bold", isOn: Binding(
                    get: { shown.isBold },
                    set: { value in updateStyle(widget: { $0.isBold = value }, line: { $0.isBold = value }) }
                ))
            }
            // Swatches rather than a menu: with colour, the colour is the
            // whole answer (DESIGN.md §7.5). Three rows of three: nine 44pt
            // targets do not fit one grouped row.
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                spacing: 12
            ) {
                // Smart first, because it is the one answer that is right on
                // more than one photo, and an album rotates its photos.
                swatch(hex: WidgetTextColor.smartHex, selectedHex: shown.textColorHex)
                ForEach(WidgetTextColor.swatches, id: \.self) { hex in
                    swatch(hex: hex, selectedHex: shown.textColorHex)
                }
            }
            .padding(.vertical, AppTheme.Spacing.xs)
            if let styledLine, settings.hasLineStyle(styledLine) {
                Button("Use Widget Style") {
                    store.update(designId) { $0.lineStyles[styledLine.rawValue] = nil }
                }
            }
        } header: {
            if let styledLine {
                ListSectionHeader(Text(styledLine.title))
            } else {
                ListSectionHeader(Text("All Lines"))
            }
        } footer: {
            if styledLine != nil {
                Text("Changes apply to this line only. Tap Done to style every line.")
            }
        }
    }

    private var textSizeSection: some View {
        Section {
            Toggle("Monospaced Digits", isOn: boolBinding(\.usesMonospacedDigits))
            menuRow(
                "Legibility",
                value: settings.legibility.title,
                selection: legibilityBinding,
                options: PhotoWidgetSettings.Legibility.allCases.map { ($0, $0.title) }
            )
            sliderRow(
                "Time Size",
                readout: PhotoWidgetReadout.points(settings.timeSize),
                value: Binding(
                    get: { settings.timeSize },
                    set: { value in store.update(designId) { $0.timeSize = value } }
                ),
                range: PhotoWidgetSettings.timeSizeRange,
                step: 1
            )
            sliderRow(
                "Text Size",
                readout: PhotoWidgetReadout.points(settings.dateSize),
                value: Binding(
                    get: { settings.dateSize },
                    set: { value in store.update(designId) { $0.dateSize = value } }
                ),
                range: PhotoWidgetSettings.dateSizeRange,
                step: 1
            )
        } footer: {
            Text("Smart paints each line white or black to suit the photo under it.")
        }
    }

    // MARK: Layout

    /// The two things the preview does by touch, with a way back when a drag
    /// or a pinch went somewhere the user did not want.
    private var arrangementSection: some View {
        Section {
            if let selectedComponent {
                LabeledContent("Selected", value: selectedComponent.title)
                LabeledContent("Position", value: anchorLabel(for: selectedComponent))
                nudgePad(for: selectedComponent)
                sizeRow(for: selectedComponent)
                Button("Center \(selectedComponent.title)") {
                    move(selectedComponent, to: .center)
                }
                Button("Done") { self.selectedComponent = nil }
            } else {
                LabeledContent("Text Position", value: anchorLabel(for: nil))
                Text("Tap a line on the preview to move or resize it on its own.")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
            }
            if !settings.componentAnchors.isEmpty || !settings.componentScales.isEmpty {
                Button("Stack Everything Together", role: .destructive) {
                    store.update(designId) { $0.resetComponentAnchors() }
                    selectedComponent = nil
                }
            }
        } footer: {
            Text("Guides appear when a line meets the middle, an edge or another line.")
        }
    }

    private func swatch(hex: String, selectedHex: String) -> some View {
        let isSelected = selectedHex.caseInsensitiveCompare(hex) == .orderedSame
        return Button {
            updateStyle(widget: { $0.textColorHex = hex }, line: { $0.textColorHex = hex })
        } label: {
            swatchFill(hex: hex)
                .frame(width: 30, height: 30)
                .overlay(
                    Circle().strokeBorder(.secondary.opacity(0.35), lineWidth: 1)
                )
                .selectionRing(isSelected, in: Circle(), outset: AppTheme.Size.selectionRingGap)
                // Inside the label, not around the button: a plain button is
                // only hittable where its label draws, so a 30pt disc in a
                // 44pt slot was a 38pt target (measured).
                .frame(maxWidth: .infinity, minHeight: AppTheme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(colourName(hex: hex))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// A colour needs a name a screen reader can say; a hex code read out
    /// digit by digit is not one.
    /// Smart is drawn as a disc split white over black: it is not one colour,
    /// it is the choice between the two, and a grey circle would read as a
    /// colour in its own right.
    @ViewBuilder
    private func swatchFill(hex: String) -> some View {
        if WidgetTextColor.isSmart(hex: hex) {
            Circle()
                .fill(
                    // Two hard stops, not a blend: the swatch stands for a
                    // choice between two colours, and a grey middle would read
                    // as a third one.
                    LinearGradient(
                        stops: [
                            .init(color: .white, location: 0.5),
                            .init(color: .black, location: 0.5),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        } else {
            Circle().fill(WidgetTextColor.color(hex: hex))
        }
    }

    private func colourName(hex: String) -> String {
        if WidgetTextColor.isSmart(hex: hex) { return "Smart" }
        return switch hex.uppercased() {
        case "#FFFFFF": "White"
        case "#000000": "Black"
        case "#EB9526": "Amber"
        case "#F2E8D5": "Sand"
        case "#7FD1AE": "Green"
        case "#8FC7E8": "Blue"
        case "#E88FA8": "Pink"
        case "#C7A8F0": "Purple"
        default: hex
        }
    }

    // MARK: Layout helpers

    /// Four arrows and a centre. A drag is faster; this is what makes the last
    /// two percent reachable, and the only way to place a line with the
    /// keyboard or with VoiceOver.
    private func nudgePad(for component: PhotoWidgetComponent) -> some View {
        let anchor = settings.anchor(for: component)
        return VStack(spacing: 6) {
            nudgeButton("chevron.up", "Move up") {
                move(component, to: .init(x: anchor.x, y: anchor.y - Self.nudge))
            }
            HStack(spacing: 6) {
                nudgeButton("chevron.left", "Move left") {
                    move(component, to: .init(x: anchor.x - Self.nudge, y: anchor.y))
                }
                nudgeButton("scope", "Center") { move(component, to: .center) }
                nudgeButton("chevron.right", "Move right") {
                    move(component, to: .init(x: anchor.x + Self.nudge, y: anchor.y))
                }
            }
            nudgeButton("chevron.down", "Move down") {
                move(component, to: .init(x: anchor.x, y: anchor.y + Self.nudge))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    /// A twentieth of the free space: small enough to be a correction, big
    /// enough that reaching the far side does not take fifty taps.
    private static let nudge: Double = 0.05

    private func nudgeButton(
        _ systemImage: String,
        _ label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: AppTheme.Size.minTouch, height: AppTheme.Size.minTouch)
                .background(theme.fillStrong, in: RoundedRectangle.app(AppTheme.Radius.sm))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func sizeRow(for component: PhotoWidgetComponent) -> some View {
        let scale = settings.scale(for: component)
        return sliderRow(
            "\(component.title) Size",
            readout: PhotoWidgetReadout.percent(scale),
            value: Binding(
                get: { scale },
                set: { value in store.update(designId) { $0.setScale(value, for: component) } }
            ),
            range: PhotoWidgetSettings.componentScaleRange
        )
    }

    private func move(_ component: PhotoWidgetComponent, to anchor: PhotoWidgetSettings.Anchor) {
        store.update(designId) {
            $0.setAnchor(
                anchor,
                for: component,
                in: PhotoWidgetComponent.components(settings: $0)
            )
        }
    }

    /// Where a piece sits, in words: a fraction means nothing read aloud.
    private func anchorLabel(for component: PhotoWidgetComponent?) -> String {
        let anchor = component.map { settings.anchor(for: $0) } ?? settings.anchor
        let horizontal = anchor.isLeading ? "Left" : (anchor.isTrailing ? "Right" : "Center")
        let vertical = anchor.y < 0.34 ? "Top" : (anchor.y > 0.66 ? "Bottom" : "Middle")
        return "\(vertical) \(horizontal)"
    }

    // MARK: Bindings and helpers

    private var isPhotoSource: Bool {
        if case .photo = settings.source { return true }
        return false
    }

    private var isNoneSource: Bool {
        if case .none = settings.source { return true }
        return false
    }

    private var albumTitle: String? {
        if case .album(_, let title) = settings.source { return title }
        return nil
    }

    private var isCustomTimePattern: Bool {
        !settings.timeFormat.isEmpty
            && !PhotoWidgetFormat.timePresets.contains { $0.pattern == settings.timeFormat }
    }

    private var isCustomDatePattern: Bool {
        !settings.dateFormat.isEmpty
            && !PhotoWidgetFormat.datePresets.contains { $0.pattern == settings.dateFormat }
    }

    private func boolBinding(_ keyPath: WritableKeyPath<PhotoWidgetSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { value in store.update(designId) { $0[keyPath: keyPath] = value } }
        )
    }

    private var timeFormatBinding: Binding<String> {
        Binding(
            get: { settings.timeFormat },
            set: { value in store.update(designId) { $0.timeFormat = value } }
        )
    }

    private var dateFormatBinding: Binding<String> {
        Binding(
            get: { settings.dateFormat },
            set: { value in store.update(designId) { $0.dateFormat = value } }
        )
    }

    private var photoOrderBinding: Binding<PhotoWidgetSettings.PhotoOrder> {
        Binding(
            get: { settings.photoOrder },
            set: { value in store.update(designId) { $0.photoOrder = value } }
        )
    }

    private var rotationBinding: Binding<PhotoWidgetSettings.Rotation> {
        Binding(
            get: { settings.rotation },
            set: { value in store.update(designId) { $0.rotation = value } }
        )
    }

    private var legibilityBinding: Binding<PhotoWidgetSettings.Legibility> {
        Binding(
            get: { settings.legibility },
            set: { value in store.update(designId) { $0.legibility = value } }
        )
    }

    private var calendarDaysBinding: Binding<Int> {
        Binding(
            get: { settings.calendarDays },
            set: { value in store.update(designId) { $0.calendarDays = value } }
        )
    }

    /// "All", or how many of them are hidden.
    private var calendarsSummary: String {
        let hidden = settings.hiddenCalendarIds.count
        return hidden == 0 ? String(localized: "All") : String(localized: "\(hidden) Hidden")
    }

    private var calendarStyleBinding: Binding<PhotoWidgetSettings.CalendarStyle> {
        Binding(
            get: { settings.calendarStyle },
            set: { value in store.update(designId) { $0.calendarStyle = value } }
        )
    }

    private var temperatureUnitBinding: Binding<PhotoWidgetSettings.TemperatureUnit> {
        Binding(
            get: { settings.temperatureUnit },
            set: { value in store.update(designId) { $0.temperatureUnit = value } }
        )
    }

    /// The two custom-format alerts share their fields: a text field for the
    /// pattern, and the two buttons an alert needs.
    @ViewBuilder
    private func customFormatFields(isTime: Bool) -> some View {
        TextField(
            isTime ? "h:mm a" : "EEE d MMM",
            text: isTime ? timeFormatBinding : dateFormatBinding
        )
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        Button("Done") {}
        Button("Use the System Format", role: .destructive) {
            if isTime {
                store.update(designId) { $0.timeFormat = "" }
            } else {
                store.update(designId) { $0.dateFormat = "" }
            }
        }
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// The four tabs of a design's settings (FS-08.04 §3, D2) — the one
/// segmented control on the screen.
enum PhotoWidgetSettingsTab: String, CaseIterable, Identifiable {
    case content
    case photo
    case textAndColor
    case layout

    var id: String { rawValue }

    var title: String {
        switch self {
        case .content: String(localized: "Content")
        case .photo: String(localized: "Photo")
        case .textAndColor: String(localized: "Text & Color")
        case .layout: String(localized: "Layout")
        }
    }

    /// The last tab per design, for this run of the app only: coming back to
    /// a design lands where the user left it, a relaunch starts on Content.
    @MainActor private static var lastTabs: [String: PhotoWidgetSettingsTab] = [:]

    @MainActor static func remembered(for designId: String) -> PhotoWidgetSettingsTab {
        lastTabs[designId] ?? .content
    }

    @MainActor static func remember(_ tab: PhotoWidgetSettingsTab, for designId: String) {
        lastTabs[designId] = tab
    }
}

/// Narrows a list to a centred column; with no margin it leaves the list's
/// own, since `contentMargins` of zero would flatten the inset cards.
private struct ColumnMargins: ViewModifier {
    let margins: (leading: CGFloat, trailing: CGFloat)?

    func body(content: Content) -> some View {
        if let margins {
            content
                .contentMargins(.leading, margins.leading, for: .scrollContent)
                .contentMargins(.trailing, margins.trailing, for: .scrollContent)
        } else {
            content
        }
    }
}

/// The list's width inside its safe area, and the insets around it.
private struct ListFrame: Equatable {
    var width: CGFloat = 0
    var leadingInset: CGFloat = 0
    var trailingInset: CGFloat = 0
}

/// How a slider's value is said on this screen: anything relative is a
/// percentage, a text size is in points. One rule, so the readouts do not
/// mix "−10", "34 pt", "120%" and "1.5×" on the same screen.
enum PhotoWidgetReadout {
    /// "−10%", "0%", "+20%": the sign is the point, so it is always shown.
    static func signedPercent(_ value: Double) -> String {
        let percent = Int((value * 100).rounded())
        if percent < 0 { return "\u{2212}\(-percent)%" }
        return percent == 0 ? "0%" : "+\(percent)%"
    }

    /// "50%", or `zero` in place of "0%" when nothing is applied at all.
    static func percent(_ value: Double, zero: String? = nil) -> String {
        let percent = Int((value * 100).rounded())
        if percent == 0, let zero { return zero }
        return "\(percent)%"
    }

    static func points(_ value: Double) -> String {
        "\(Int(value.rounded())) pt"
    }
}

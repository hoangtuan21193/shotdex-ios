import SwiftUI

/// New Widget (FS-08.04 §2b, boards `*_WidgetNew`): choose what the widget
/// shows — one part or several — and see it on a widget at once.
///
/// Nothing is saved until the check mark, and nothing asks for access while
/// parts are being tried out: Music asks when the widget is made, the
/// calendar and the location from their own buttons in the editor.
struct NewWidgetSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    let onCreate: (Set<PhotoWidgetPart>) -> Void

    @State private var parts: Set<PhotoWidgetPart> = []
    @State private var isCreating = false
    @State private var content = WidgetFaceContent()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    face
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(PhotoWidgetPart.allCases) { part in
                        row(part)
                    }
                } header: {
                    ListSectionHeader(Text("Show on This Widget", comment: "New Widget: header over the parts to choose"))
                } footer: {
                    Text("Choose one or more. You can change them later.", comment: "New Widget: under the parts to choose")
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(AppTheme.Spacing.lg)
            .contentMargins(.top, AppTheme.Spacing.md, for: .scrollContent)
            .themedList()
            .navigationTitle(Text("New Widget", comment: "Title of the sheet that makes a widget"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarCancelButton { dismiss() }
                }
                .prefersVerticalBar()
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarConfirmButton("Create", action: create)
                        .disabled(parts.isEmpty || isCreating)
                }
                .prefersVerticalBar()
            }
        }
        .modifier(NewWidgetPadSizing())
        .task { loadContent() }
    }

    private var face: some View {
        let family = PhotoWidgetPreviewFamily.medium
        var settings = PhotoWidgetSettings(parts: parts)
        // Not picked yet, but there will be one: the face is not empty.
        if parts.contains(.photo) { settings.source = .photo(assetId: "") }
        return WidgetFaceThumbnail(
            settings: settings,
            content: content,
            family: family,
            width: family.pointSize.width,
            cornerRadius: family.cornerRadius
        )
        // The photo is picked in the editor; until then its place is marked.
        .overlay {
            if parts.contains(.photo) {
                Image(systemName: Self.systemImage(.photo))
                    .font(.largeTitle)
                    .foregroundStyle(theme.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(faceLabel)
    }

    private var faceLabel: Text {
        guard !parts.isEmpty else {
            return Text("Preview, nothing chosen yet", comment: "VoiceOver: New Widget's preview before a part is chosen")
        }
        let names = PhotoWidgetPart.allCases.filter(parts.contains).map(\.title)
        return Text("Preview of a widget with \(names.formatted(.list(type: .and)))", comment: "VoiceOver: New Widget's preview; the argument lists the chosen parts")
    }

    private func row(_ part: PhotoWidgetPart) -> some View {
        let isOn = parts.contains(part)
        return Button {
            if isOn { parts.remove(part) } else { parts.insert(part) }
        } label: {
            ThemeRow(Text(part.title), icon: Self.systemImage(part), detail: Self.detail(part), showsChevron: false) {
                SelectionCheck(isOn)
            }
        }
        .buttonStyle(.plain)
        .themeRowListInsets()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func create() {
        isCreating = true
        Task {
            // Refused or not, the widget is made; the editor says what is off.
            if parts.contains(.music), MusicNowPlayingReader.access == .notAsked {
                _ = await MusicNowPlayingReader.requestAccess()
            }
            onCreate(parts)
            dismiss()
        }
    }

    /// Real data where there is some, samples where there is none yet: this
    /// preview shows what a part looks like, not what is allowed.
    private func loadContent() {
        let calendar = CalendarSnapshot.read()
        let song = MusicNowPlayingReader.read()
        content.weather = WeatherSnapshot.read().flatMap { $0.isStale() ? nil : $0 } ?? .newWidgetSample
        content.calendar = calendar.map { $0.hasAccess && !$0.events.isEmpty && $0.covers(.now) } == true
            ? calendar : .newWidgetSample
        content.music = song.hasItem ? song : .sample
    }

    private static func systemImage(_ part: PhotoWidgetPart) -> String {
        switch part {
        case .photo: "photo"
        case .time: "clock"
        case .date: "calendar"
        case .calendar: "list.bullet.rectangle"
        case .weather: "cloud.sun"
        case .music: "music.note"
        }
    }

    private static func detail(_ part: PhotoWidgetPart) -> Text? {
        switch part {
        case .photo: Text("One photo, or a changing album", comment: "New Widget: under Photo")
        case .time, .date: nil
        case .calendar: Text("Your next events, or the month", comment: "New Widget: under Calendar")
        case .weather: Text("Where you are now", comment: "New Widget: under Weather")
        case .music: Text("Now playing in Apple Music", comment: "New Widget: under Music")
        }
    }
}

private extension WeatherSnapshot {
    static var newWidgetSample: WeatherSnapshot {
        WeatherSnapshot(temperatureCelsius: 21, highCelsius: 24, lowCelsius: 16, conditionCode: 2, isNight: false, updatedAt: .now)
    }
}

private extension CalendarSnapshot {
    /// Two events tomorrow, so neither has ended whatever the time is.
    static var newWidgetSample: CalendarSnapshot {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        func event(_ id: String, _ title: String, hour: Int, colorHex: String) -> Event {
            let start = calendar.date(byAdding: .hour, value: hour, to: tomorrow) ?? tomorrow
            return Event(id: id, title: title, startDate: start, endDate: start.addingTimeInterval(3600), isAllDay: false, colorHex: colorHex)
        }
        return CalendarSnapshot(
            dayKey: WidgetSharedContainer.dayKey(for: .now),
            events: [
                event("1", String(localized: "Print review", comment: "New Widget: a sample calendar event"), hour: 14, colorHex: "#5B9BFF"),
                event("2", String(localized: "Studio visit", comment: "New Widget: a sample calendar event"), hour: 16, colorHex: "#7FC78E"),
            ],
            hasAccess: true, generatedAt: .now, dayCount: daysRead
        )
    }
}

/// The iPad's form sheet (board `IP_WidgetNew`): the system's own is 640pt
/// tall and cut the last line off. The Duo's inner display opens it full
/// screen, and accessibility sizes outgrow a fixed height.
private struct NewWidgetPadSizing: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.isDuoInner) private var isDuoInner
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), sizeClass == .regular, !isDuoInner, !dynamicTypeSize.isAccessibilitySize {
            content
                .frame(idealWidth: Self.width, idealHeight: Self.height)
                .presentationSizing(.fitted)
        } else {
            content
        }
    }

    private static let width: CGFloat = 580
    private static let height: CGFloat = 720
}

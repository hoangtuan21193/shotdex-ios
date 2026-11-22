import AppKit
import SwiftUI

/// Utilities › Event Albums on the Mac (board `MAC_EventAlbums`, FS-25.03):
/// settings on the left, the preview list on the right, Create as the
/// window's default button. Same model as iOS.
struct MacEventAlbumsPage: View {
    let dependencies: MacDependencies
    @State private var model: EventAlbumsModel?
    @State private var confirmsRemove = false
    @State private var addingPlace = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(Text("Event Albums", comment: "Mac: Event Albums page title"))
        .task {
            if model == nil {
                let library = dependencies.photoLibrary
                model = EventAlbumsModel(database: dependencies.database,
                                         photos: LiveEventAlbumPhotos(writes: dependencies.photoLibraryWrites),
                                         canWrite: { library.authorizationState == .authorized })
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: EventAlbumsModel) -> some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .needsFullAccess:
            ContentUnavailableView(
                String(localized: "Event Albums needs Full Photos Access.", comment: "Event Albums: limited or denied access"),
                systemImage: "photo.on.rectangle.angled",
                description: Text("Turn it on in System Settings › Privacy & Security › Photos.", comment: "Mac Event Albums: where to grant access")
            )
        case .writing(let progress):
            VStack(spacing: 16) {
                Text("Creating albums… \(progress.albumsDone) of \(progress.albumsTotal)", comment: "Mac Event Albums: writing progress")
                    .font(.title3.bold())
                ProgressView(value: Double(progress.photosDone), total: Double(max(progress.photosTotal, 1)))
                    .frame(width: 420)
                Text("Adding photos… \(progress.photosDone) of \(progress.photosTotal)", comment: "Mac Event Albums: photos progress")
                    .foregroundStyle(.secondary)
                Button(String(localized: "Stop"), action: model.stop)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .done(let albums, let eventPhotos, let unprocessed):
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundStyle(.green)
                Text("\(albums) Albums in Photos", comment: "Event Albums done").font(.title2.bold())
                Text("In the folder ShotDex Events", comment: "Event Albums done").foregroundStyle(.secondary)
                Form {
                    LabeledContent(String(localized: "Event albums"), value: String(localized: "\(eventPhotos) photos"))
                    LabeledContent(String(localized: "Unprocessed"), value: String(localized: "\(unprocessed) photos"))
                }
                .formStyle(.grouped).frame(width: 420, height: 120)
                HStack {
                    Button(String(localized: "Remove These Albums…"), role: .destructive) { confirmsRemove = true }
                    Button(String(localized: "Open Photos")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Photos.app"))
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .removeConfirmation(model: model, isPresented: $confirmsRemove)
        case .ready:
            HSplitView {
                settings(model).frame(minWidth: 380, idealWidth: 420, maxWidth: 460)
                preview(model).frame(minWidth: 420)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(String(localized: "Create \(model.chosenEvents.count) Albums", comment: "Event Albums: write the chosen albums")) {
                        model.create()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.chosenEvents.isEmpty)
                    .help(String(localized: "Make these albums in Photos (Return)", comment: "Mac Event Albums: Create tooltip"))
                }
            }
            .removeConfirmation(model: model, isPresented: $confirmsRemove)
            .sheet(isPresented: $addingPlace) {
                MacAddEventPlaceSheet { name, lat, lon in model.addPlace(name: name, latitude: lat, longitude: lon) }
            }
        }
    }

    private func settings(_ model: EventAlbumsModel) -> some View {
        Form {
            if !model.isFirstRun {
                Section(String(localized: "In Photos Now")) {
                    Text("\(model.madeAlbumCount) albums · \(model.madePhotoCount) photos", comment: "Mac Event Albums: what is in Photos")
                    Text("\(model.newEvents.count) new events", comment: "Mac Event Albums: events waiting").foregroundStyle(.secondary)
                }
            } else {
                Text("Finds the days you took lots of photos away from home and makes an album for each one in Photos.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(model.places) { place in
                    Toggle(isOn: Binding(get: { place.isEnabled }, set: { model.setPlace(place.id, enabled: $0) })) {
                        VStack(alignment: .leading) {
                            Text(place.name)
                            if place.kind != .custom {
                                Text("On \(place.shareOfDays.formatted(.percent.precision(.fractionLength(0)))) of days\(place.areaName.map { " · \($0)" } ?? "")",
                                     comment: "Event Albums: how often the person photographs at this place")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .contextMenu {
                        if place.kind == .custom { Button(String(localized: "Delete")) { model.deletePlace(place.id) } }
                    }
                }
                Button(String(localized: "Add Place…")) { addingPlace = true }
            } header: {
                Text("Skip These Places")
            } footer: {
                Text("Found from where you take photos most often. Photos taken here never go into an event album.")
            }
            Section {
                Stepper(value: Binding(get: { model.settings.minimumPhotos }, set: model.setMinimumPhotos), in: EventGrouper.Settings.range) {
                    Text("\(model.settings.minimumPhotos) or more photos in a day").monospacedDigit()
                }
                Toggle(isOn: Binding(get: { model.settings.joinsDays }, set: model.setJoinsDays)) {
                    VStack(alignment: .leading) {
                        Text("Join Days in a Row")
                        Text("Same city, one album per trip").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            } header: {
                Text("An Event Is")
            } footer: {
                Text("A photo or two on a day is left alone.")
            }
            Section {
                Toggle(isOn: Binding(get: { model.settings.keepsUnprocessed }, set: model.setKeepsUnprocessed)) {
                    VStack(alignment: .leading) {
                        Text("Unprocessed Album")
                        Text("Everything not put in an event").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            } header: {
                Text("In Photos")
            } footer: {
                Text("In a folder named ShotDex Events, called like “2009-03-03 Dublin 024”. Rename them in Photos anytime.")
            }
            if !model.isFirstRun {
                Button(String(localized: "Remove These Albums…"), role: .destructive) { confirmsRemove = true }
            }
        }
        .formStyle(.grouped)
    }

    private func preview(_ model: EventAlbumsModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isFirstRun ? "\(model.newEvents.count) Events" : "\(model.newEvents.count) New Events",
                     comment: "Mac Event Albums: preview heading").font(.title3.bold())
                Text("Click a row to leave it out. Nothing is written to Photos until you click Create.").foregroundStyle(.secondary)
            }
            .padding(16)
            List {
                ForEach(model.eventsByYear, id: \.year) { group in
                    Section(group.year) {
                        ForEach(group.events) { event in
                            Toggle(isOn: Binding(get: { !model.leftOut.contains(event.key) }, set: { _ in model.toggle(event.key) })) {
                                VStack(alignment: .leading) {
                                    Text(EventAlbumNaming.title(for: event))
                                    Text(event.dayCount > 1 ? "\(event.photoCount) photos · \(event.dayCount) days"
                                         : "\(event.photoCount) photos · \(event.startDate.formatted(.dateTime.weekday(.wide)))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }
            Divider()
            Text(model.errorMessage ?? String(localized: "\(model.chosenPhotoCount) photos · photos are not moved or copied",
                                              comment: "Mac Event Albums: status bar"))
                .font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 16).frame(height: 44)
        }
    }
}

private extension View {
    func removeConfirmation(model: EventAlbumsModel, isPresented: Binding<Bool>) -> some View {
        confirmationDialog(
            Text("Remove \(model.madeAlbumCount) albums ShotDex made? Your photos stay in your library.",
                 comment: "Event Albums: confirm removing every album ShotDex made"),
            isPresented: isPresented
        ) {
            Button(String(localized: "Remove Albums"), role: .destructive) { Task { await model.removeAll() } }
        }
    }
}

/// Add Place… on the Mac: a name and the coordinates, typed or pasted from Maps.
private struct MacAddEventPlaceSheet: View {
    let add: (String, Double, Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var coordinates = ""

    var body: some View {
        Form {
            TextField(String(localized: "Name"), text: $name)
            TextField(String(localized: "Coordinates", comment: "Mac Add Place: latitude, longitude"), text: $coordinates,
                      prompt: Text(verbatim: "21.0278, 105.8342"))
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(String(localized: "Add")) {
                    if let (lat, lon) = parsed { add(name, lat, lon) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(parsed == nil)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private var parsed: (Double, Double)? {
        let parts = coordinates.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, abs(parts[0]) <= 90, abs(parts[1]) <= 180 else { return nil }
        return (parts[0], parts[1])
    }
}

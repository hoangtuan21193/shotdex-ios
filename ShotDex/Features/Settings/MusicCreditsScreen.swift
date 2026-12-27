import SwiftUI

/// Settings › Music Credits (FS-12.19 §6): the authors of the songs that
/// ship with ShotDex, each with the credit line its licence asks for.
struct MusicCreditsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var accent

    var body: some View {
        NavigationStack {
            List {
                ForEach(MusicTrackCatalog.availableTracks) { track in
                    Section {
                        Text(track.credit)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Link(destination: track.sourceURL) {
                            Text("Song Page")
                        }
                    } header: {
                        Text("\(track.displayName) — \(track.artist)")
                    }
                }
                Section {
                    Link(destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!) {
                        Text("Creative Commons Attribution 4.0")
                    }
                } footer: {
                    Text("The songs that come with ShotDex are used under this licence, converted from MP3 to AAC with no other change.")
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle("Music Credits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ToolbarConfirmButton("Done") { dismiss() }
                        .tint(accent)
                }
            }
        }
    }
}

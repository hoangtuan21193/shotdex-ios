import SwiftUI

/// What a grid shows when its filters leave nothing — one wording for Library
/// and the album screens (FS-06.09 §3), with the way back on the same screen.
struct FilterEmptyState: View {
    /// Set when the last step was taking up the search invite (FS-01.03b
    /// §3): one tap back to the photos the other conditions find, without
    /// clearing those too.
    var onRemoveFilenameSearch: (() -> Void)? = nil
    var onClearFilters: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No photos match these filters.", systemImage: "camera.filters")
        } actions: {
            Group {
                if let onRemoveFilenameSearch {
                    Button(String(localized: "Remove Filename Search", comment: "Search: under No Results after the invite chip was taken up"),
                           action: onRemoveFilenameSearch)
                        .buttonStyle(.borderedProminent)
                    Button("Clear Filters", action: onClearFilters)
                } else {
                    Button("Clear Filters", action: onClearFilters)
                        .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.large)
        }
    }
}

/// "12 of 40 Items" — how much of an album a filter left. One wording for the
/// album grid's footer and the smart album's conditions bar (FS-06.09 §3);
/// "Items" because an album holds videos too.
enum FilteredCountLabel {
    static func text(shown: Int, of total: Int) -> String {
        "\(shown.formatted()) of \(total.formatted()) \(total == 1 ? "Item" : "Items")"
    }
}

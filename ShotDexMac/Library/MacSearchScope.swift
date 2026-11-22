import SwiftUI

/// Search's scope (board `MAC_Search`, FS-18.02 §4): which sources a photo
/// must be in, as a `Source` condition (FS-19) — the condition smart albums
/// use, so Save as Smart Album… keeps it.
enum MacSearchScope: String, CaseIterable, Hashable {
    case all, photos, folders, servers

    var title: String {
        switch self {
        case .all: String(localized: "All Sources", comment: "Mac search scope")
        case .photos: String(localized: "Photos Library", comment: "Mac search scope")
        case .folders: String(localized: "Folders", comment: "Mac search scope: folders and drives")
        case .servers: String(localized: "Servers", comment: "Mac search scope")
        }
    }

    /// Any of the sources of this kind; nil for all of them. A kind with no
    /// source matches nothing (a rule on an id no copy has).
    func query(sources: [SourceStore.Source]) -> SmartAlbumQuery? {
        let ids: [String]
        switch self {
        case .all: return nil
        case .photos: ids = [PhotoLibrarySource.id]
        case .folders: ids = sources.filter { $0.kind == "folder" || $0.kind == "drive" }.map(\.id)
        case .servers: ids = sources.filter { $0.kind == "server" }.map(\.id)
        }
        let rules = (ids.isEmpty ? ["none"] : ids).map { SmartAlbumRule(field: .source, op: .isExactly, text: $0) }
        return SmartAlbumQuery(matchMode: .any, rules: rules)
    }

    /// Which scope a library's condition is, read back — by what the rules
    /// say, not their ids (each `query(sources:)` mints new ones).
    static func current(_ query: SmartAlbumQuery?, sources: [SourceStore.Source]) -> MacSearchScope {
        guard let query else { return .all }
        return allCases.first { $0 != .all && $0.query(sources: sources).map { same($0, query) } == true } ?? .all
    }

    static func same(_ a: SmartAlbumQuery, _ b: SmartAlbumQuery) -> Bool {
        func key(_ query: SmartAlbumQuery) -> [String] { query.rules.map { "\($0.field)|\($0.op)|\($0.text)" }.sorted() }
        return a.matchMode == b.matchMode && key(a) == key(b)
    }

    /// Whether a saved smart album can keep this scope: one source nests in
    /// its "all of" conditions, several do not.
    func nestsInSmartAlbum(sources: [SourceStore.Source]) -> Bool {
        (query(sources: sources)?.rules.count ?? 0) <= 1
    }
}

/// The bar under the toolbar while a search or filter is on: the scope,
/// the count, Save as Smart Album….
struct MacSearchScopeBar: View {
    @Binding var scope: MacSearchScope
    let count: String
    /// False when the scope cannot go into a saved album with this search.
    let canSave: Bool
    /// The AI Search model that read the words into the condition, when one
    /// did (FS-01.03c §4, FS-18.04 §3d): "Read by Mac Studio".
    var readBy: String? = nil
    /// Words the search set aside (FS-01.03b §3): the invite chip after the
    /// count. Clicking it searches filenames; its × drops the words.
    var invite: SearchInvite? = nil
    var acceptInvite: (SearchInvite) -> Void = { _ in }
    var dismissInvite: (SearchInvite) -> Void = { _ in }
    let saveAsSmartAlbum: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            MacSegments(choices: MacSearchScope.allCases.map { ($0, $0.title) }, selected: scope,
                        label: String(localized: "Search in", comment: "Mac search scope: VoiceOver")) { picked in
                if picked != scope { scope = picked }
            }
            .frame(width: 360)
            Text(count).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            if let invite {
                MacSearchInviteChip(invite: invite, accept: { acceptInvite(invite) }, dismiss: { dismissInvite(invite) })
                    .layoutPriority(-1)
            }
            if let readBy {
                let title = String(localized: "Read by \(readBy)", comment: "Mac search: the AI Search model turned the words into conditions")
                Label(title, systemImage: "sparkles")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(String(localized: "AI Search turned your words into the conditions below. Change them in the filter bar.",
                                 comment: "Mac search: tooltip on Read by"))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("search-read-by")
            }
            let reason = String(localized: "A smart album can be kept in one source; pick All Sources or Photos Library to save this search.",
                                comment: "Mac search: Save off for a scope that cannot nest")
            Button(String(localized: "Save as Smart Album…", comment: "Mac search: keep this search"), action: saveAsSmartAlbum)
                .buttonStyle(MacPushButtonStyle(isDefault: false))
                .fixedSize()
                .disabled(!canSave)
                .help(canSave ? "" : reason)
                .accessibilityHint(canSave ? "" : reason)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

/// `"sunsett" not understood · Search filenames?` on the scope bar (FS-01.03b
/// §3, board `MAC_Search` state invite): the filter bar's capsule, in the
/// secondary colour because it narrows nothing.
struct MacSearchInviteChip: View {
    let invite: SearchInvite
    let accept: () -> Void
    let dismiss: () -> Void
    @State private var announced: String?

    var body: some View {
        let title = String(localized: "\u{201C}\(invite.quoted)\u{201D} not understood · Search filenames?",
                           comment: "Search: invite chip for words the search did not understand")
        let ignore = String(localized: "Ignore \u{201C}\(invite.quoted)\u{201D}", comment: "VoiceOver: the invite chip's x")
        HStack(spacing: 2) {
            Button(action: accept) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Nothing in your library matches these words. Click to search filenames for them instead.",
                         comment: "Mac search: tooltip on the invite chip"))
            .accessibilityIdentifier("search-invite")
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(ignore)
            .accessibilityLabel(ignore)
        }
        .padding(.leading, 10)
        .frame(height: 24)
        .background(MacTheme.fill, in: Capsule())
        .onAppear { announce() }
        .onChange(of: invite.quoted) { announce() }
    }

    /// Said once per set of words, as on iOS.
    private func announce() {
        guard announced != invite.quoted else { return }
        announced = invite.quoted
        AccessibilityNotification.Announcement(String(
            localized: "\u{201C}\(invite.quoted)\u{201D} not understood. Showing photos without it.",
            comment: "VoiceOver: announced when the search sets words aside"
        )).post()
    }
}

/// The search field's suggestions (board `MAC_Search`): the query itself,
/// how it reads, cameras and lenses that match the last word, saved
/// searches, recent ones, and Advanced Search….
struct MacSearchSuggestions: View {
    let text: String
    /// Library values matching what is typed, ranked, with photo counts
    /// (FS-01.03c §8) — cameras, lenses, places, dates, kinds.
    let groups: [SearchGroup]
    let smartAlbums: [SmartAlbum]
    let recents: [String]
    /// How the parser reads the text: "Camera Canon EOS R6 · Focal 85mm".
    let reading: [String]
    /// The nearest name when nothing matched (FS-01.03c §6): picking it
    /// makes it a token, like any value.
    var didYouMean: SearchGroup? = nil
    /// Photos the index still has to read (FS-01.03c §7, AC-20): the empty
    /// field's first row says results may be missing some, as on iOS.
    var indexingRemaining: Int? = nil
    let openSmartAlbum: (SmartAlbum) -> Void
    /// Runs the search for this text (a suggestion is a search, not just a fill).
    let search: (String) -> Void
    /// A value picked: it becomes a token in the field.
    let choose: (SearchGroup) -> Void
    let advancedSearch: () -> Void

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty, let remaining = indexingRemaining, remaining > 0 {
            let line = Text(IndexProgress.readingLine(remaining))
            Label { line } icon: { ProgressView().controlSize(.small) }
                .foregroundStyle(.secondary)
                // One sentence to VoiceOver, not "dimmed" and a spinner.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line)
                .accessibilityIdentifier("search-indexing")
        }
        if !trimmed.isEmpty {
            Button { search(trimmed) } label: {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(localized: "Search “\(trimmed)”", comment: "Mac search suggestion: run the typed query"))
                        if !reading.isEmpty {
                            Text(reading.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                } icon: { Image(systemName: "magnifyingglass") }
            }
        }
        if let near = didYouMean, !trimmed.isEmpty {
            Button { choose(near) } label: {
                Label {
                    HStack {
                        Text(String(localized: "Did you mean \u{201C}\(near.name)\u{201D}?",
                                    comment: "Search: the nearest library name when nothing matched"))
                        Text(near.category.label).foregroundStyle(.secondary)
                        Spacer()
                        Text(near.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                    }
                } icon: { Image(systemName: near.category.symbol) }
            }
            .accessibilityLabel(String(localized: "\(String(localized: "Did you mean \u{201C}\(near.name)\u{201D}?", comment: "Search: the nearest library name when nothing matched")), \(near.category.label), \(near.count) photos",
                                       comment: "VoiceOver: a search suggestion — its name, kind and how many photos (plural)"))
            .accessibilityIdentifier("search-did-you-mean")
        }
        if !groups.isEmpty {
            Section(String(localized: "In Your Library", comment: "Mac search suggestions: library values matching the text")) {
                ForEach(groups) { group in
                    Button { choose(group) } label: {
                        Label {
                            HStack {
                                Text(group.name)
                                Text(group.category.label).foregroundStyle(.secondary)
                                Spacer()
                                Text(group.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                            }
                        } icon: { Image(systemName: group.category.symbol) }
                    }
                }
            }
        }
        let saved = smartAlbums.filter { trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed) }.prefix(4)
        if !saved.isEmpty {
            Section(String(localized: "Saved Searches", comment: "Mac search suggestions: smart albums")) {
                ForEach(Array(saved), id: \.id) { album in
                    Button { openSmartAlbum(album) } label: { Label(album.name, systemImage: "gearshape") }
                }
            }
        }
        let recent = recents.filter { trimmed.isEmpty || $0.localizedCaseInsensitiveContains(trimmed) }.prefix(4)
        if !recent.isEmpty {
            Section(String(localized: "Recent", comment: "Mac search suggestions: recent searches")) {
                ForEach(Array(recent), id: \.self) { query in
                    Button { search(query) } label: { Label(query, systemImage: "clock") }
                }
            }
        }
        Button(action: advancedSearch) {
            Label(String(localized: "Advanced Search…", comment: "Mac search suggestions: open the rule editor"), systemImage: "slider.horizontal.3")
        }
    }

    /// The typed words that end with what `name` names: "Sony A7" with
    /// "Sony A7 IV" is the last two words (the longest tail, up to three,
    /// found in the name), replaced by the name.
    static func completing(_ text: String, with name: String) -> String {
        let words = text.split(separator: " ").map(String.init)
        for count in stride(from: min(3, words.count), through: 1, by: -1) {
            let tail = words.suffix(count).joined(separator: " ")
            if name.localizedCaseInsensitiveContains(tail) {
                return (words.dropLast(count) + [name]).joined(separator: " ")
            }
        }
        return (words + [name]).joined(separator: " ")
    }

    /// The typed tail the suggestions match on: up to the last three words
    /// (so "Canon EOS R" finds "Canon EOS R5"), none right after a space.
    nonisolated static func tail(_ text: String) -> [String] {
        guard !text.hasSuffix(" ") else { return [] }
        let words = text.split(separator: " ").map(String.init)
        return (1...min(3, max(1, words.count))).compactMap { count in
            words.count >= count ? words.suffix(count).joined(separator: " ") : nil
        }.reversed()
    }

    /// Up to three names containing the longest typed tail that has any
    /// (two letters at least).
    nonisolated static func matches(_ tails: [String], in names: [String]) -> [String] {
        for tail in tails where tail.count >= 2 {
            var found: [String] = []
            for name in names where name.localizedCaseInsensitiveContains(tail) {
                found.append(name)
                if found.count == 3 { break }
            }
            if !found.isEmpty { return found }
        }
        return []
    }
}

/// The empty grid's words when a scope left nothing.
enum MacInfoScopeText {
    static func empty(_ scope: MacSearchScope, sources: [SourceStore.Source]) -> String {
        switch scope {
        case .folders where !sources.contains(where: { $0.kind == "folder" || $0.kind == "drive" }):
            String(localized: "No folders or drives are added as sources.", comment: "Mac search: Folders scope, none added")
        case .servers where !sources.contains(where: { $0.kind == "server" }):
            String(localized: "No servers are added as sources.", comment: "Mac search: Servers scope, none added")
        default:
            String(localized: "No photo in \(scope.title) matches.", comment: "Mac search: a scope leaves nothing")
        }
    }
}

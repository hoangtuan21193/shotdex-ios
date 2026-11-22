import Foundation

/// A chosen suggestion, shown as a token in the search field (FS-01.03c §3) —
/// Photos' `PXSearchToken`. Its rules narrow everything typed after it.
struct SearchToken: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var symbol: String
    var rules: [SmartAlbumRule]

    init(name: String, symbol: String, rules: [SmartAlbumRule]) {
        self.id = UUID()
        self.name = name
        self.symbol = symbol
        self.rules = rules
    }

    init(group: SearchGroup) {
        self.init(name: group.name, symbol: group.category.symbol, rules: [group.rule])
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// One row of the suggestion list.
enum SearchSuggestion: Identifiable, Hashable, Sendable {
    /// How the parser reads the typed text, when no single value says it
    /// (`f > 1.2`, `iso over 3200 before 2020`).
    case interpretation(text: String, rules: [SmartAlbumRule])
    /// A value of the library that matches what is typed.
    case group(SearchGroup)
    /// Nothing matched; the nearest name (FS-01.03c §6).
    case didYouMean(SearchGroup)

    var id: String {
        switch self {
        case .interpretation(let text, _): "i:\(text)"
        case .group(let group): "g:\(group.id)"
        case .didYouMean(let group): "d:\(group.id)"
        }
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

/// The words of a search nothing understood, set aside because they would
/// have left no photo (FS-01.03b §3): the chip `"sunsett" not understood ·
/// Search filenames?`. It narrows nothing; tapping it makes the words
/// filename conditions.
struct SearchInvite: Equatable, Sendable {
    /// The words, as typed.
    var words: [String]

    /// `sunsett` or `sunsett beach`, as the chip quotes it.
    var quoted: String { words.joined(separator: " ") }

    /// What tapping the chip makes: one `Filename contains …` token a word.
    var filenameTokens: [SearchToken] {
        words.map { word in
            SearchToken(
                name: String(localized: "Filename contains \(word)", comment: "Search: token made from a word the search did not understand"),
                symbol: "doc.text",
                rules: [SmartAlbumRule(field: .filename, op: .contains, text: word)]
            )
        }
    }

    /// The text without the given words, each removed once from the end,
    /// compared without case — the parser hands its leftovers back as typed,
    /// but a word missed would leave the chip gone and the text unchanged.
    /// `orLast`: a word not found (the parser trimmed it) takes the last
    /// word instead — leftovers come from the end of what was typed, and a
    /// word left in the text would keep emptying the grid.
    static func removing(_ words: [String], from text: String, orLast: Bool = false) -> String {
        var remaining = text.split(separator: " ").map(String.init)
        for word in words.reversed() {
            if let index = remaining.lastIndex(where: { $0.compare(word, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
                remaining.remove(at: index)
            } else if orLast, !remaining.isEmpty {
                remaining.removeLast()
            }
        }
        return remaining.joined(separator: " ")
    }
}

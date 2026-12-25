import Foundation

/// Text as a search field compares it: no accents, no case.
enum SearchText {
    /// Lowercased and stripped of accents. `đ` is spelled out because it is a
    /// letter of its own in Unicode, not a `d` with a mark, so folding leaves
    /// it alone — and a Vietnamese album name is the case this search is for.
    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }
}

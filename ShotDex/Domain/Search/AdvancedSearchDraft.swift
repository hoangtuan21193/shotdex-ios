import Foundation

/// Whether Advanced Search holds a draft worth asking about before it closes
/// (FS-01.05b §4, C1; FS-21 AC-41): a valid condition, the match mode or the
/// media type (a condition too) differs from what the sheet opened with. A
/// blank condition row just added is not a draft — `cleaned` drops it.
enum AdvancedSearchDraft {
    static func hasChanges(opened: SmartAlbumQuery, current: SmartAlbumQuery) -> Bool {
        opened.cleaned != current.cleaned
    }
}

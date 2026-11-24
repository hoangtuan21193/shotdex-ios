import Testing
@testable import ShotDex

/// The selection ⋯ (FS-21 Q2, AC-11; FS-01.06 §3): the Photos block reads
/// Adjust Date & Time… · Adjust Location… · Copy, each Adjust row ends in an
/// ellipsis because it opens a sheet, and Hide is not in it.
struct SelectionMenuOrderTests {
    @Test func adjustRowsComeFirstAndEndInAnEllipsis() {
        #expect(PhotoCommand.selectionLibraryMenu == [.adjustDate, .adjustLocation, .copy])
        #expect(PhotoCommand.adjustDate.title == "Adjust Date & Time…")
        #expect(PhotoCommand.adjustLocation.title == "Adjust Location…")
        #expect(PhotoCommand.adjustDate.title.hasSuffix("\u{2026}"))
        #expect(PhotoCommand.adjustLocation.title.hasSuffix("\u{2026}"))
    }

    /// The album's own rows stay as they were; the Adjust rows live in the
    /// Photos block only, and a server file has neither.
    @Test func adjustRowsAreNotAlbumOrServerRows() {
        #expect(!PhotoCommand.albumSelectionMenu.contains(.adjustDate))
        #expect(!PhotoCommand.albumSelectionMenu.contains(.adjustLocation))
        #expect(!PhotoCommand.serverSelectionMenu.contains(.adjustDate))
        #expect(!PhotoCommand.serverSelectionMenu.contains(.adjustLocation))
    }
}

/// The editor's tool names on iPhone and the Duo (FS-21 Q5, AC-54): Adjust
/// and Crop, never Edit or Transform.
struct EditorToolTitleTests {
    @Test func toolsAreNamedAdjustAndCrop() {
        #expect(EditorTool.allCases.map(\.title) == ["Presets", "Adjust", "Crop", "Mask", "Heal", "Markup"])
        let titles = Set(EditorTool.allCases.map(\.title))
        #expect(!titles.contains("Edit"))
        #expect(!titles.contains("Transform"))
    }
}

import SwiftUI

/// The photo commands a selection or a long-press offers, named and drawn in
/// one place — the album menu and the server menu read the same rows, so a
/// rename in one is a rename in both (FS-17.06 §3, D9).
enum PhotoCommand: String, CaseIterable, Identifiable {
    case edit
    case share
    case copy
    case pasteEdits
    case combine
    case cull
    case collage
    case video
    case markup
    case resize
    /// Writes the selection to a folder in Files or a saved server (FS-03.07b).
    case export
    case addToCollection
    case captionKeywords
    case exportEXIF
    case duplicate
    case saveToPhotos
    /// Open a sheet, so their rows end in an ellipsis (FS-21 Q2, AC-11);
    /// the sheets' own titles do not.
    case adjustDate
    case adjustLocation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .edit: String(localized: "Edit", comment: "Photo command")
        case .share: String(localized: "Share", comment: "Photo command")
        case .copy: String(localized: "Copy", comment: "Photo command")
        case .pasteEdits: String(localized: "Paste Edits", comment: "Photo command")
        case .combine: String(localized: "Combine Photos", comment: "Photo command")
        case .cull: MarkCopy.cull
        case .collage: String(localized: "Create Collage", comment: "Photo command")
        case .video: String(localized: "Create Video", comment: "Photo command")
        case .markup: AppCommand.markup.title
        case .resize: String(localized: "Resize", comment: "Photo command")
        case .export: ExportCopy.command
        case .addToCollection: String(localized: "Add to Collection", comment: "Photo command")
        case .captionKeywords: String(localized: "Caption & Keywords…", table: KeywordCopy.table, comment: "Photo command: edit Photos caption and keywords of the selection (iOS 27)")
        case .exportEXIF: String(localized: "Export EXIF (CSV)", comment: "Photo command")
        case .duplicate: String(localized: "Duplicate", comment: "Photo command")
        // An export, not an import (FS-19.03 §4, D5): the photo is already in
        // the library through its server copy; this puts a copy in Photos.
        case .saveToPhotos: String(localized: "Save to Photos", comment: "Photo command: copy server originals into the Photos library")
        case .adjustDate: String(localized: "Adjust Date & Time…", comment: "Photo command: opens the Adjust Date & Time sheet")
        case .adjustLocation: String(localized: "Adjust Location…", comment: "Photo command: opens the Adjust Location sheet")
        }
    }

    var systemImage: String {
        switch self {
        case .edit: "slider.horizontal.3"
        case .share: "square.and.arrow.up"
        case .copy: "doc.on.doc"
        case .pasteEdits: "doc.on.clipboard"
        case .combine: "square.3.layers.3d"
        case .cull: "flag.2.crossed"
        case .collage: "rectangle.split.2x2"
        case .video: "film"
        case .markup: "pencil.tip.crop.circle"
        case .resize: "arrow.down.right.and.arrow.up.left"
        case .export: "square.and.arrow.up.on.square"
        case .addToCollection: "rectangle.stack.badge.plus"
        case .captionKeywords: "tag"
        case .exportEXIF: "doc.badge.arrow.up"
        case .duplicate: "plus.square.on.square"
        case .saveToPhotos: "arrow.down.circle"
        case .adjustDate: "calendar"
        case .adjustLocation: "mappin.and.ellipse"
        }
    }

    var label: Label<Text, Image> { Label(title, systemImage: systemImage) }

    /// The catalog's command for this row (FS-21 K5): the lists' order lives
    /// in `CommandCatalog`, the touch lists' words and glyphs here.
    var command: AppCommand {
        switch self {
        case .edit: .edit
        case .share: .share
        case .copy: .copy
        case .pasteEdits: .pasteEdits
        case .combine: .combine
        case .cull: .startCullingPass
        case .collage: .createCollage
        case .video: .createVideo
        case .markup: .markup
        case .resize: .resize
        case .export: .exportPhotos
        case .addToCollection: .addToCollection
        case .captionKeywords: .captionKeywords
        case .exportEXIF: .exportEXIF
        case .duplicate: .duplicate
        case .saveToPhotos: .saveToPhotos
        case .adjustDate: .adjustDate
        case .adjustLocation: .adjustLocation
        }
    }

    init?(_ command: AppCommand) {
        guard let match = Self.allCases.first(where: { $0.command == command }) else { return nil }
        self = match
    }

    /// The selection ⋯ of an album, in order (FS-01.09 §2): the catalog's
    /// first group, the rows that are photo commands.
    static var albumSelectionMenu: [PhotoCommand] {
        CommandCatalog.sections(of: .selectionMenu)[0].compactMap(PhotoCommand.init)
    }

    /// The Photos block of a selection's ⋯, after Select All, Favorite and
    /// the marks (FS-01.06 §3, FS-21 AC-11); Copy only for one photo. Hide
    /// is not here: it has the last group to itself.
    static var selectionLibraryMenu: [PhotoCommand] {
        CommandCatalog.sections(of: .selectionMenu)[1].compactMap(PhotoCommand.init)
    }

    /// What works on a file: the album's rows minus the Photos-only ones,
    /// in the album's order, then the server's own Import (FS-17.06 §3).
    static let serverSelectionMenu: [PhotoCommand] = [
        .pasteEdits, .combine, .collage, .video, .markup, .resize, .exportEXIF, .saveToPhotos,
    ]

    /// The long-press menu of a server photo, before the Files group.
    static let serverPhotoMenu: [PhotoCommand] = [.edit, .markup, .share, .copy, .saveToPhotos]
}

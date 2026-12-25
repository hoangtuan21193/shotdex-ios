import AppIntents
import WidgetKit

/// What the Home Screen's own "Edit Widget" menu offers: which saved widget
/// this one is, and nothing else (EX-02 §3).
///
/// WidgetKit keeps the answer per placed widget, so two side by side show
/// different things. Everything else — the photo, the lines, the look — is
/// set in ShotDex, where there is a preview. The menu used to offer the photo
/// and the album too, written into the saved widget, so changing one widget
/// out here changed every other that used the same one.
struct ConfigurePhotoWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose a Widget"
    static let description = IntentDescription("Pick one of the widgets you made in ShotDex.")

    @Parameter(
        title: "Widget",
        description: "One of the widgets you made in ShotDex. Leave empty for the first one."
    )
    var design: WidgetDesignEntity?

    static var parameterSummary: some ParameterSummary {
        Summary { \.$design }
    }
}

/// One saved widget, as the configuration menu lists it.
struct WidgetDesignEntity: AppEntity, Identifiable, Hashable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Widget")
    static let defaultQuery = WidgetDesignQuery()

    var id: String
    var name: String
    var summary: String?
    /// The picture of its face the app drew, read only for the menu.
    var thumbnail: Data?

    var displayRepresentation: DisplayRepresentation {
        let image = thumbnail.map { DisplayRepresentation.Image(data: $0) }
        return if let summary {
            DisplayRepresentation(title: "\(name)", subtitle: "\(summary)", image: image)
        } else {
            DisplayRepresentation(title: "\(name)", image: image)
        }
    }

    init(design: PhotoWidgetDesign, thumbnail: Data? = nil) {
        id = design.id
        name = design.name
        summary = design.partsSummary
        self.thumbnail = thumbnail
    }

    /// A widget that has been deleted. It keeps its id, so the menu says what
    /// happened — not that nobody ever chose.
    init(deletedId: String) {
        id = deletedId
        name = String(localized: "Deleted Widget", comment: "Edit Widget menu: the saved widget this one showed was deleted in ShotDex")
    }
}

/// Answers the menu from the settings file the app wrote. Runs inside the
/// widget extension, so it reads the file rather than asking the app.
struct WidgetDesignQuery: EntityQuery {
    /// Asked on every timeline build as well as by the menu, so no pictures.
    func entities(for identifiers: [String]) async throws -> [WidgetDesignEntity] {
        let designs = PhotoWidgetSettingsFile.read().designs
        return identifiers.map { id in
            designs.first { $0.id == id }.map { WidgetDesignEntity(design: $0) } ?? WidgetDesignEntity(deletedId: id)
        }
    }

    /// Every saved widget, in the order ShotDex lists them.
    func suggestedEntities() async throws -> [WidgetDesignEntity] {
        PhotoWidgetSettingsFile.read().designs.map {
            WidgetDesignEntity(design: $0, thumbnail: PhotoWidgetThumbnail.data(id: $0.id))
        }
    }

    /// The first one, so a widget dropped on the Home Screen and never
    /// opened still names something rather than reading "Choose".
    func defaultResult() async -> WidgetDesignEntity? {
        PhotoWidgetSettingsFile.read().designs.first.map { WidgetDesignEntity(design: $0) }
    }
}

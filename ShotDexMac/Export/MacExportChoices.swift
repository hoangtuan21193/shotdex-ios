import Foundation
import ShotDexKit

/// Save as Copy · Export Files (FS-18.03 §4, D16): there is no "Save Edit" —
/// edits save on their own.
enum MacExportOutput: String, Codable, CaseIterable, Sendable {
    case copy
    case files
}

/// What the Save and Export sheet remembers for next time (FS-03.07b §3):
/// the iPhone's export choices, the watermark row and which output. Metadata
/// and Version are not here: they start at the Settings level and at Edited.
struct MacExportChoices: Codable, Equatable, Sendable {
    var output = MacExportOutput.copy
    var files = FileExportSettings()
    var watermark = WatermarkSettings()

    init() {}

    /// Lossy, one field at a time, like `FileExportSettings`.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = MacExportChoices()
        output = (try? container.decode(MacExportOutput.self, forKey: .output)) ?? defaults.output
        files = (try? container.decode(FileExportSettings.self, forKey: .files)) ?? defaults.files
        watermark = (try? container.decode(WatermarkSettings.self, forKey: .watermark)) ?? defaults.watermark
    }

    private enum CodingKeys: String, CodingKey { case output, files, watermark }

    static let key = "mac.export.choices"

    static func remembered(_ defaults: UserDefaults = .standard) -> MacExportChoices {
        // Nothing remembered yet: Settings › Editing › Export Defaults.
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(MacExportChoices.self, from: $0) } ?? defaultChoices(defaults)
    }

    func remember(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

/// A named set of choices — the header's Preset popup and Save Preset….
struct MacExportPreset: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var choices: MacExportChoices

    static let key = "mac.export.presets"

    static func all(_ defaults: UserDefaults = .standard) -> [MacExportPreset] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(LossyArray<MacExportPreset>.self, from: data) else { return [] }
        return decoded.elements
    }

    static func save(_ presets: [MacExportPreset], _ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: key) }
    }
}

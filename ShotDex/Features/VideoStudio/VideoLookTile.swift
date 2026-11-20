import Foundation
import ShotDexKit

/// One tile of the Look panel: what it is, what a tap puts in the slot, and
/// what it draws before its thumbnail has rendered.
struct VideoLookTile: Identifiable {
    let id: String
    let look: VideoLook
    let isImported: Bool
    let swatch: [LookSwatch.RGB]

    func name(_ presetName: (PhotoFilter) -> String) -> String {
        VideoLookEditing.name(of: look, presetName: presetName)
    }

    /// Whether the slot holds this tile's look. Original is lit when the
    /// whole video's slot holds nothing; a clip with no look of its own
    /// follows the video and lights no tile.
    func isChosen(in slot: VideoLook?, slotIsClip: Bool = false) -> Bool {
        guard let slot else { return look.isOriginal && !slotIsClip }
        return VideoLookEditing.isSameChoice(slot.source, look.source)
    }

    @MainActor
    static func tiles(
        shelf: EditorPresetSource,
        includesOriginal: Bool,
        looks: LookPresetStore,
        luts: ImportedLUTStore
    ) -> [VideoLookTile] {
        let original = VideoLookTile(id: "preset.original", look: .original, isImported: false, swatch: LookSwatch.colors(for: .original))
        switch shelf {
        case .presets:
            return PhotoFilter.allCases.map { filter in
                VideoLookTile(id: "preset.\(filter.rawValue)", look: VideoLook(.preset(filter)), isImported: false, swatch: LookSwatch.colors(for: filter))
            }
        case .myLooks:
            let mine = looks.presets.map { preset in
                // The look as the editor applies it: an imported look
                // changes only the settings its preset named (E6).
                let recipe = preset.applied(onto: .identity)
                return VideoLookTile(
                    id: "look.\(preset.id.uuidString)",
                    look: VideoLook(.myLook(sourceID: preset.id, name: preset.name, isImported: preset.source == .imported, recipe: recipe)),
                    isImported: preset.source == .imported,
                    swatch: LookSwatch.colors(for: recipe)
                )
            }
            return (includesOriginal ? [original] : []) + mine
        case .luts:
            let tables = luts.luts.map { lut in
                VideoLookTile(
                    id: "lut.\(lut.id)", look: VideoLook(.lut(id: lut.id, name: lut.displayName)),
                    isImported: false, swatch: [LookSwatch.highlight, LookSwatch.shadow]
                )
            }
            return (includesOriginal ? [original] : []) + tables
        }
    }
}

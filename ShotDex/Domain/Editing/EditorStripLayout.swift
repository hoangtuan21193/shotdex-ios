import CoreGraphics

/// Sizes of the chips in a tool panel's strip (FS-03.12 §4), on the spacing
/// scale.
enum EditorStripLayout {
    static let chipHeight: CGFloat = 30
    static let chipSpacing: CGFloat = 8
    static let chipHorizontalPadding: CGFloat = 8
    /// The text row (FS-03.17 §5 D13): B · I · U chips and the alignment
    /// segments are this far apart.
    static let styleChipGap: CGFloat = 5
}

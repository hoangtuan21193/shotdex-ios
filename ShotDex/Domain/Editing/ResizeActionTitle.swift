import Foundation

/// The Resize screen's main button says the whole job (FS-03.07 §4, D4;
/// FS-21.02b §2, AC-39): with Delete Originals on, "Resize 8 Photos and
/// Delete Originals" (one photo: "Resize and Delete Original"); off,
/// "Resize 8 Photos" / "Save to Photos". The phone's pinned button and the
/// iPad toolbar's read this one answer, so they never say different things.
enum ResizeActionTitle {
    static func title(photoCount: Int, deletesOriginals: Bool) -> String {
        switch (photoCount == 1, deletesOriginals) {
        case (true, true):
            String(localized: "Resize and Delete Original", comment: "Resize screen: main button, one photo, Delete Originals on")
        case (true, false):
            String(localized: "Save to Photos", comment: "Resize screen: main button, one photo, Delete Originals off")
        case (false, true):
            String(localized: "Resize \(photoCount) Photos and Delete Originals", comment: "Resize screen: main button, several photos, Delete Originals on")
        case (false, false):
            String(localized: "Resize \(photoCount) Photos", comment: "Resize screen: main button, several photos, Delete Originals off")
        }
    }
}

import Testing
import UIKit
@testable import ShotDex

/// UIKit alerts do not take the SwiftUI tint: the Create Video question came
/// up with its button in the iOS blue until alerts were built accented.
@MainActor
@Test func handBuiltAlertsUseTheAppTint() {
    for style in [UIAlertController.Style.alert, .actionSheet] {
        let alert = UIAlertController.accented(title: "Title", message: nil, preferredStyle: style)
        #expect(alert.view.tintColor == AppAccent.uiColor)
    }
}

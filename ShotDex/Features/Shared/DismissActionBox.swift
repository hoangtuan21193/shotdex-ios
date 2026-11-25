import SwiftUI

/// The environment's `dismiss`, held where a body can call it without
/// depending on it. A view that declares `@Environment(\.dismiss)` re-renders
/// whenever the action changes, and with accessibility on a pushed page in a
/// `NavigationStack` is handed a new action on every update — so a big body
/// that reads it never stops rendering (row 23b: the iPad viewer pinned the
/// main thread at 100% under VoiceOver and every UI test). Only the tiny
/// `DismissActionReader` re-renders now.
@MainActor
final class DismissActionBox {
    fileprivate var action: DismissAction?

    func callAsFunction() { action?() }
}

/// Zero-size child that keeps a `DismissActionBox` current.
struct DismissActionReader: View {
    @Environment(\.dismiss) private var dismiss
    let box: DismissActionBox

    var body: some View {
        let _ = box.action = dismiss
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
}

import SwiftUI

/// Which container the Settings screen builds itself out of, and what happens
/// to the reader's place when the window changes size class underneath them.
///
/// Every answer here is a pure function of its arguments, for two reasons.
/// The first is proof: four window sizes cannot be built inside a unit test,
/// a function can. The second is the kill switch — `usesSplitView` returning
/// `false` puts every device back on the single-column list, without touching
/// a view, which is the first thing to try if the split layout misbehaves in
/// the field.
///
/// The threshold is the **size class**, not a point count. The standard being
/// matched is Settings on iPadOS, which is already two columns on an iPad 11"
/// in portrait (834pt) — a 900pt rule would leave exactly that device on the
/// phone layout. See `DESIGN.md` §10.1f and `docs/02-functional-spec/FS-08-settings/`.
enum SettingsLayout {

    /// `true` when Settings should be a `NavigationSplitView`.
    ///
    /// `nil` — the size class before SwiftUI has resolved one — falls to the
    /// single column: the list is correct at every width, the split view is
    /// not, so the unknown case takes the layout that cannot be wrong.
    static func usesSplitView(horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
        usesSplitView(horizontalSizeClass: horizontalSizeClass, width: nil)
    }

    /// The narrowest window that still gets two columns side by side.
    ///
    /// A regular window narrower than this — the Duo's inner display held
    /// upright (669pt), a half Split View on a 13" iPad — cannot fit the
    /// 280pt sidebar beside a readable pane, so the system draws the sidebar
    /// over the pane and hides it after a pick. Done lives in the sidebar, so
    /// the pane was left with no way out (Duo review 2026-12-05). The single
    /// list, with Done on every page, is right at that width. 744 is the
    /// iPad mini in portrait, the narrowest full-screen iPad.
    static let minimumSplitWidth: CGFloat = 700

    /// `usesSplitView` with the window's width when it is known; `nil` width
    /// leaves the decision to the size class alone.
    static func usesSplitView(horizontalSizeClass: UserInterfaceSizeClass?, width: CGFloat?) -> Bool {
        guard horizontalSizeClass == .regular else { return false }
        guard let width else { return true }
        return width >= minimumSplitWidth
    }

    /// The sidebar item to select when a narrow window becomes wide.
    ///
    /// Whatever the reader had pushed is what they were reading, so its item
    /// becomes the selection; an empty stack means they were on the root list
    /// and land on the first item.
    static func selection(afterExpanding path: [SettingsDestination]) -> SettingsSection {
        path.first?.section ?? .photoLibrary
    }

    /// The navigation stack to restore when a wide window becomes narrow.
    ///
    /// The selected item's page becomes the pushed screen — except for the
    /// first item, which stays unpushed. In the split view something must
    /// always be selected, so `.photoLibrary` is as much "nothing chosen yet"
    /// as it is a choice; pushing it would make the reader tap Back to reach
    /// the root list they never left. Sharing and Export, three rows on the
    /// phone, lands on the first of them.
    static func path(afterCollapsing selection: SettingsSection?) -> [SettingsDestination] {
        guard let selection, selection != .photoLibrary,
              let destination = selection.destinations.first else { return [] }
        return [destination]
    }
}

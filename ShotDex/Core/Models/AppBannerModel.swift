import Foundation
import Observation

/// The app-level banner (FS-03.14c §4, E9): a line with an optional button,
/// over whatever screen is up — Library, the viewer or a sheet's cover.
@MainActor
@Observable
final class AppBannerModel {
    struct Banner: Identifiable, Equatable {
        let id = UUID()
        let text: String
        /// "Undo", "Try Again"; nil for a banner that only says something.
        let actionTitle: String?
        /// Set for a plain note of a sentence or two that must be read, not
        /// just glanced at ("Nothing marked for Trash…").
        var readingTime: Duration?

        /// Long enough to read a line and reach the button; a plain line
        /// goes as quickly as the action toast.
        var duration: Duration {
            #if DEBUG
            if AppBannerModel.isSticky { return .seconds(3600) }
            #endif
            if let readingTime { return readingTime }
            return actionTitle == nil ? .milliseconds(1600) : .seconds(4)
        }
    }

    private(set) var current: Banner?
    private var action: (() -> Void)?
    /// Hosts on screen, oldest first: only the newest — the surface on top —
    /// draws the banner.
    private(set) var hosts: [UUID] = []

    func appear(_ host: UUID) { hosts.removeAll { $0 == host }; hosts.append(host) }
    func disappear(_ host: UUID) { hosts.removeAll { $0 == host } }
    func isTop(_ host: UUID) -> Bool { hosts.last == host }

    #if DEBUG
    /// `-ShotDexStickyBanner`: a UI script photographs the banner on each
    /// screen, which a four-second banner does not survive.
    nonisolated static let isSticky = ProcessInfo.processInfo.arguments.contains("-ShotDexStickyBanner")

    init() {
        if Self.isSticky {
            show("Golden added to My Looks", actionTitle: "Undo") {}
        }
    }
    #endif

    /// A new banner replaces the one showing; its button runs `action`.
    func show(_ text: String, actionTitle: String? = nil, readingTime: Duration? = nil, action: (() -> Void)? = nil) {
        current = Banner(text: text, actionTitle: action == nil ? nil : actionTitle, readingTime: readingTime)
        self.action = action
    }

    func performAction() {
        let action = action
        dismiss()
        action?()
    }

    func dismiss() {
        current = nil
        action = nil
    }

    /// The timer's end: only the banner it was started for goes.
    func expire(_ id: Banner.ID) {
        guard current?.id == id else { return }
        dismiss()
    }
}

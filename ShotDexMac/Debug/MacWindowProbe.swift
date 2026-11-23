#if DEBUG
import AppKit
import os

/// `-ShotDexDemoLibrary -ShotDexWindowProbe`: resizes the Library window and
/// toggles its inspector on a distributed notification, for the proof of
/// FS-18 AC-2/AC-3 (sidebar auto-hide) without Accessibility access:
///
///     post "com.hoangtuan.shotdex.debug.window" object "width 1090"
///     post "com.hoangtuan.shotdex.debug.window" object "inspector"
///     post "com.hoangtuan.shotdex.debug.window" object "menus"   (logs every menu, one level deep)
///
/// Each change of the sidebar is logged (`category == "window"`).
enum MacWindowProbe {
    static let argument = "-ShotDexWindowProbe"
    static let notification = Notification.Name("com.hoangtuan.shotdex.debug.window")
    static let log = Logger(subsystem: "com.hoangtuan.shotdex", category: "window")
    static var isOn: Bool { MacDemoLibrary.isOn && ProcessInfo.processInfo.arguments.contains(argument) }
    /// Never removed: installed once, and only in a run started with the probe argument.
    @MainActor private static var observer: NSObjectProtocol?

    @MainActor
    static func startIfAsked() {
        guard isOn, observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(forName: notification, object: nil, queue: .main) { note in
            let command = (note.object as? String) ?? ""
            MainActor.assumeIsolated { perform(command) }
        }
    }

    @MainActor
    private static func perform(_ command: String) {
        let parts = command.split(separator: " ")
        if parts.first == "width", parts.count == 2, let width = Double(parts[1]), let window = MacMainWindow.window {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true, animate: false)
            log.info("probe: window width \(window.frame.width, privacy: .public)")
        } else if parts.first == "menus" {
            // Every menu, one level of submenus (no New Window: one Library window; FS-18.01b map, AC-17/18).
            func describe(_ item: NSMenuItem) -> String {
                if item.isSeparatorItem { return "—" }
                let key = item.keyEquivalent.isEmpty ? "" : " [\(item.keyEquivalentModifierMask.rawValue >> 16):\(item.keyEquivalent)]"
                let state = item.isEnabled ? "" : " (off)"
                let sub = item.submenu.map { " ▸ {" + $0.items.map(describe).joined(separator: " | ") + "}" } ?? ""
                return item.title + key + state + sub
            }
            for menu in NSApp.mainMenu?.items ?? [] {
                let titles = (menu.submenu?.items ?? []).map(describe)
                log.info("probe: \(menu.title, privacy: .public): \(titles.joined(separator: " | "), privacy: .public)")
            }
            log.info("probe: windows \(NSApp.windows.filter { $0.isVisible }.map { $0.title }.joined(separator: " | "), privacy: .public)")
        } else if parts.first == "close" {
            MacMainWindow.window?.performClose(nil)
        } else if parts.first == "inspector" {
            NotificationCenter.default.post(name: .macDebugToggleInspector, object: nil)
        }
    }
}

extension Notification.Name {
    static let macDebugToggleInspector = Notification.Name("ShotDexMacDebugToggleInspector")
}
#endif

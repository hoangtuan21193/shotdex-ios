import XCTest

/// Drives the Mac app from a JSON script — the macOS twin of
/// `ShotDexUITests/UIDriverTests`, so a loop with nothing but `Bash` can click
/// a button and then check what the click did.
///
/// ```
/// Tools/mac-ui-drive ShotDexMacUITests/scripts/<script>.json [out-dir]
/// ```
///
/// Steps (every field optional except `action`):
/// - `launch` `arguments` — always adds `-ApplePersistenceIgnoreState YES`.
/// - `click` / `rightClick` / `doubleClick` / `hover` — `label` (label, title or
///   identifier), optional `type` and `index`; or `x`/`y` normalized to the
///   first window, or to the one whose title starts with `window`; keys held
///   through the click in `modifiers` (`option` for ⌥-click).
/// - `menu` `text` — a menu bar path, `"File>New Album…"`.
/// - `typeText` `text` (into `label` when given), `key` `text` + modifiers in
///   `modifiers` (`cmd,shift,option,ctrl`).
/// - `scroll` `label` + `distance` (lines, negative scrolls up).
/// - `drag` `label` or `x`/`y` (+ `window`), by `dx`/`dy` points; `seconds`
///   holds the press first (a drag-and-drop between views needs it).
/// - `wait` `seconds`; `waitFor` / `assertExists` / `assertMissing` `label`
///   (+ `type`, `seconds`) — the assertion that makes a click a test.
/// - `assertValue` `label` + `text` — the element's value (toggle, field).
/// - `within` (any step, seconds): fail when the step takes longer — a
///   `click` followed by `waitFor … within 0.5` is the latency check. Every
///   step's duration lands in report.json as `ms`.
/// - `screenshot` `name` — the front window only, never the whole screen.
/// - `dump` `name` — every element of the app with label, identifier, value,
///   frame in window points, enabled and selected; the window's own frame
///   rides along as the first row (`type` `window`).
/// - `resize` `width` + `height` (either may be left out) — drags the
///   window's bottom-right corner so its frame would become that size (to
///   within 4 points: a drag loses its slop); the window's minimum stops it,
///   as it stops a person (FS-18.01 §4). It fails only when the window does not
///   move at all: follow it with `assertWindowSize` to say where it must stop
///   (`tolerance: 4` when the target is not a minimum — measured 2026-11-24, a
///   drag here lost 3 points; at a minimum the window stops exactly).
/// - `assertWindowSize` `width` + `height` (± `tolerance`, default 1) — the
///   window's frame in points, title bar and toolbar included.
final class MacUIDriverTests: XCTestCase {
    private var app: XCUIApplication!
    private var results: [[String: String]] = []
    /// When the last click was pressed, after its element was found.
    private var pressAt: Date?

    override func setUpWithError() throws {
        continueAfterFailure = false
        // The copy with its own preferences (`Tools/mac-demo-app`), never the user's app.
        let copy = try XCTUnwrap(ProcessInfo.processInfo.environment["SHOTDEX_DEMO_APP"], "run through Tools/mac-ui-drive")
        app = XCUIApplication(url: URL(fileURLWithPath: copy))
    }

    func testRunScript() throws {
        let steps = try loadSteps()
        for (index, step) in steps.enumerated() {
            do {
                let start = Date()
                let detail = try perform(step)
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                var entry = ["index": "\(index)", "action": step.action, "detail": detail, "ms": "\(ms)",
                             "at": Self.clock.string(from: start)]
                if let pressAt, pressAt >= start { entry["pressAt"] = Self.clock.string(from: pressAt) }
                results.append(entry)
                print("step \(index) \(step.action) ok \(ms)ms \(detail)")
                if let within = step.within, Double(ms) > within * 1000 {
                    throw DriverError.assertion("took \(ms) ms, limit \(Int(within * 1000)) ms")
                }
            } catch {
                results.append(["index": "\(index)", "action": step.action, "detail": describe(step), "failure": "\(error)"])
                print("step \(index) \(step.action) FAILED \(describe(step)): \(error)")
                screenshot(named: "stuck")
                dump(named: "stuck")
                writeReport()
                XCTFail("step \(index) (\(step.action) \(describe(step))) failed: \(error)")
                return
            }
        }
        writeReport()
    }

    // MARK: Script

    private struct Step: Decodable {
        let action: String
        var label: String?
        var type: String?
        var index: Int?
        var x: Double?
        var y: Double?
        var text: String?
        var modifiers: String?
        var distance: Double?
        var seconds: Double?
        var name: String?
        var arguments: [String]?
        var within: Double?
        /// For `x`/`y` clicks and `screenshot`: the window whose title starts
        /// with this; the first window (often a floating panel) otherwise.
        var window: String?
        /// For `drag`: how far the pointer goes, in points.
        var dx: Double?
        var dy: Double?
        /// For `resize` and `assertWindowSize`: the window's frame in points.
        var width: Double?
        var height: Double?
        var tolerance: Double?
    }

    private struct Script: Decodable { let steps: [Step] }

    private enum DriverError: Error, CustomStringConvertible {
        case missing(String)
        case notFound(String)
        case assertion(String)
        var description: String {
            switch self {
            case .missing(let field): "missing \(field)"
            case .notFound(let what): "not found: \(what)"
            case .assertion(let what): "assertion failed: \(what)"
            }
        }
    }

    private func loadSteps() throws -> [Step] {
        // `Tools/mac-ui-drive` copies the script into the bundle before the
        // build, the same channel the iOS driver uses.
        guard let url = Bundle(for: Self.self).url(forResource: "driver-script", withExtension: "json") else {
            throw DriverError.missing("driver-script.json in the test bundle")
        }
        return try JSONDecoder().decode(Script.self, from: Data(contentsOf: url)).steps
    }

    private func describe(_ step: Step) -> String {
        [step.label.map { "label=\($0)" }, step.type.map { "type=\($0)" }, step.index.map { "index=\($0)" },
         step.text.map { "text=\($0)" }, step.name.map { "name=\($0)" }]
            .compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Actions

    private func perform(_ step: Step) throws -> String {
        switch step.action {
        case "launch":
            app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"] + (step.arguments ?? [])
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 30)
            // A launch argument with a value (`-ShotDexSection backup`) makes
            // AppKit skip the first window; Window › ShotDex opens it (there is
            // no File › New Window: one Library window, FS-18.01 §5).
            if !app.windows.firstMatch.waitForExistence(timeout: 5) {
                app.menuBars.menuBarItems["Window"].click()
                app.menuBars.menuItems["ShotDex"].firstMatch.click()
            }
            _ = app.windows.firstMatch.waitForExistence(timeout: 15)
        case "activate":
            app.activate()
        case "click", "rightClick", "doubleClick":
            // Front first: a click meant for the app must never reach a window
            // the user brought over it while the run was going.
            if app.state != .runningForeground { app.activate(); Thread.sleep(forTimeInterval: 0.5) }
            // Find first, then press: the lookup reads the app's accessibility
            // tree on its main thread, so a hang before `pressAt` is the
            // driver's and one after it is the app answering the click.
            let point = try windowPoint(step) ?? pressPoint(for: step)
            Thread.sleep(forTimeInterval: 0.3)
            pressAt = Date()
            // `modifiers` held through the click: ⌥-click and the like.
            XCUIElement.perform(withKeyModifiers: Self.modifiers(step.modifiers)) {
                switch step.action {
                case "rightClick": point.rightClick()
                case "doubleClick": point.doubleClick()
                default: point.click()
                }
            }
            return describe(step) + " pressAt=\(Self.clock.string(from: pressAt!))"
        case "drag":
            if app.state != .runningForeground { app.activate(); Thread.sleep(forTimeInterval: 0.5) }
            // Press on the element (or `x`/`y`), move by `dx`/`dy` points, let go.
            let start = try windowPoint(step) ?? pressPoint(for: step)
            let end = start.withOffset(CGVector(dx: step.dx ?? 0, dy: step.dy ?? 0))
            Thread.sleep(forTimeInterval: 0.3)
            pressAt = Date()
            // A paced mouse drag: moves in between, which SwiftUI's DragGesture needs.
            // `seconds`: a longer press first — what a system drag session (drag
            // and drop between views) needs before the pointer moves.
            start.click(forDuration: step.seconds ?? 0.2, thenDragTo: end, withVelocity: XCUIGestureVelocity(step.seconds == nil ? 400 : 200),
                        thenHoldForDuration: step.seconds == nil ? 0.1 : 0.5)
            return describe(step) + " pressAt=\(Self.clock.string(from: pressAt!))"
        case "hover":
            if let point = try windowPoint(step) { point.hover() } else { try element(step).hover() }
            Thread.sleep(forTimeInterval: step.seconds ?? 0.5)
        case "menu":
            guard let path = step.text else { throw DriverError.missing("text") }
            let parts = path.split(separator: ">").map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let top = parts.first else { throw DriverError.missing("text") }
            let bar = app.menuBars.menuBarItems[top]
            guard bar.waitForExistence(timeout: 5) else { throw DriverError.notFound("menu \(top)") }
            bar.click()
            // Each name inside the menu before it: Markup is in Image › Create and in Image › Editor.
            var menu = bar
            for part in parts.dropFirst() {
                let item = menu.menuItems[part]
                guard item.waitForExistence(timeout: 5) else { throw DriverError.notFound("menu item \(part)") }
                item.click()
                menu = item
            }
        case "typeText":
            guard let text = step.text else { throw DriverError.missing("text") }
            if step.label != nil {
                let field = try element(step)
                field.click()
                field.typeText(text)
            } else {
                app.typeText(text)
            }
        case "key":
            guard let text = step.text else { throw DriverError.missing("text") }
            pressAt = Date()
            app.typeKey(Self.keyName(text), modifierFlags: Self.modifiers(step.modifiers))
        case "scroll":
            try element(step).scroll(byDeltaX: 0, deltaY: CGFloat(-(step.distance ?? 5) * 10))
        case "wait":
            Thread.sleep(forTimeInterval: step.seconds ?? 1)
        case "waitFor", "assertExists":
            _ = try element(step, timeout: step.seconds ?? 5)
        case "assertMissing":
            let query = step.label == nil ? app.descendants(matching: Self.elementType(step.type)) : self.query(step)
            // With `index`: fewer than index + 1 such elements (a row removed).
            let match = query.element(boundBy: step.index ?? 0)
            let deadline = Date().addingTimeInterval(step.seconds ?? 2)
            while match.exists, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
            if match.exists { throw DriverError.assertion("\(step.label ?? "?") still on screen") }
        case "assertValue":
            let found = try element(step)
            let value = "\(found.value ?? "")"
            guard value == step.text else { throw DriverError.assertion("value \(value) ≠ \(step.text ?? "nil")") }
            return "value=\(value)"
        case "assertEnabled", "assertDisabled":
            let found = try element(step)
            if found.isEnabled != (step.action == "assertEnabled") {
                throw DriverError.assertion("\(step.label ?? "?") enabled=\(found.isEnabled)")
            }
        case "screenshot":
            // A window capture takes what is on screen there: anything of the
            // user's lying over the app would be in it. Front first.
            if app.state != .runningForeground { app.activate(); Thread.sleep(forTimeInterval: 0.8) }
            screenshot(named: step.name ?? "shot-\(results.count)", window: step.window)
        case "dump":
            dump(named: step.name ?? "dump-\(results.count)")
        case "resize":
            return try resize(step)
        case "assertWindowSize":
            let target = window(step.window)
            guard target.waitForExistence(timeout: 5) else { throw DriverError.notFound("window \(step.window ?? "")") }
            let frame = target.frame
            let slack = step.tolerance ?? 1
            if let width = step.width, abs(frame.width - width) > slack {
                throw DriverError.assertion("window is \(Self.size(frame)), width ≠ \(Int(width))")
            }
            if let height = step.height, abs(frame.height - height) > slack {
                throw DriverError.assertion("window is \(Self.size(frame)), height ≠ \(Int(height))")
            }
            return "window=\(Self.size(frame))"
        case "quit":
            app.terminate()
        default:
            throw DriverError.missing("known action (got \(step.action))")
        }
        return describe(step)
    }

    private func query(_ step: Step) -> XCUIElementQuery {
        let type = Self.elementType(step.type)
        // A macOS static text carries its words in `value`, not `label`.
        let text = step.label ?? ""
        let predicate = NSPredicate(format: "label == %@ OR title == %@ OR identifier == %@ OR value == %@",
                                    text, text, text, text)
        return app.descendants(matching: type).matching(predicate)
    }

    private func element(_ step: Step, timeout: Double = 5) throws -> XCUIElement {
        // No label: the nth element of `type` (a search field has none).
        let match = step.label == nil
            ? app.descendants(matching: Self.elementType(step.type)).element(boundBy: step.index ?? 0)
            : query(step).element(boundBy: step.index ?? 0)
        guard match.waitForExistence(timeout: timeout) else {
            throw DriverError.notFound("\(step.type ?? "any") \(step.label ?? "")")
        }
        return match
    }

    /// The element's centre as a point on its window, read once — pressing
    /// it needs no second accessibility lookup.
    /// The element's frame through `snapshot()`, which throws where
    /// `.frame` fails the test outright: SwiftUI may rebuild an element
    /// between the lookup and the read (a sheet redrawn by a live count),
    /// so a stale one is looked up again, up to three times.
    private func pressPoint(for step: Step) throws -> XCUICoordinate {
        var frame: CGRect?
        for attempt in 0..<3 {
            do {
                frame = try element(step).snapshot().frame
                break
            } catch where attempt < 2 {
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        guard let frame else { throw DriverError.notFound("\(step.type ?? "any") \(step.label ?? "")") }
        // The largest window, not the first: a token field's suggestion
        // window is a window too, and it is gone by the time the click lands.
        // The app window the element is in (a sheet or popover is a window
        // too); among several, the largest. A point in none of them would land
        // on whatever is behind — the user's own windows — so it is refused
        // (menus float over everything and are fine).
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        let windows = app.windows.allElementsBoundByIndex
        let holding = windows.filter { $0.frame.insetBy(dx: -1, dy: -1).contains(middle) }
        let largest: (XCUIElement, XCUIElement) -> Bool = { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        if holding.isEmpty, step.type != "menuItem" {
            throw DriverError.assertion("\(step.label ?? "?") is outside the app's windows (scroll it into view first)")
        }
        let window = holding.max(by: largest) ?? windows.max(by: largest) ?? app.windows.firstMatch
        let origin = window.frame.origin
        return window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - origin.x, dy: frame.midY - origin.y))
    }

    /// Drags the bottom-right corner by the difference between the frame
    /// asked for and the frame there is, then reports where the window
    /// stopped. The press lands 2 points inside the corner: the resize zone
    /// runs a few points either side of the edge, the rounded corner's
    /// content does not reach it.
    private func resize(_ step: Step) throws -> String {
        if app.state != .runningForeground { app.activate(); Thread.sleep(forTimeInterval: 0.5) }
        let target = window(step.window)
        guard target.waitForExistence(timeout: 5) else { throw DriverError.notFound("window \(step.window ?? "")") }
        let before = target.frame
        let wanted = CGSize(width: step.width ?? before.width, height: step.height ?? before.height)
        // A drag loses about 3 points to the press's slop, and a drag shorter
        // than the slop does not move the edge at all: up to three passes, each
        // closing what is left, until the frame is within 4 points or stops
        // moving (the window's minimum).
        var current = before
        for _ in 0..<3 {
            let dx = wanted.width - current.width, dy = wanted.height - current.height
            if abs(dx) <= 4, abs(dy) <= 4 { break }
            let corner = target.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: current.width - 2, dy: current.height - 2))
            pressAt = Date()
            // 3 points more than asked, in the drag's direction: the slop's share.
            let slop = { (d: CGFloat) -> CGFloat in d == 0 ? 0 : d + (d > 0 ? 3 : -3) }
            corner.click(forDuration: 0.3, thenDragTo: corner.withOffset(CGVector(dx: slop(dx), dy: slop(dy))),
                         withVelocity: XCUIGestureVelocity(800), thenHoldForDuration: 0.3)
            // The layout settles after the mouse is let go (the studio folds its panels).
            Thread.sleep(forTimeInterval: 1)
            let moved = target.frame
            if moved.size == current.size { break }
            current = moved
        }
        let after = target.frame
        if after.size == before.size, abs(wanted.width - before.width) > 4 || abs(wanted.height - before.height) > 4 {
            throw DriverError.assertion("the window did not resize (still \(Self.size(after)); was the corner covered?)")
        }
        return "window=\(Self.size(after)) from \(Self.size(before)), asked \(Int(wanted.width))x\(Int(wanted.height))"
    }

    private static func size(_ frame: CGRect) -> String {
        "\(Int(frame.width.rounded()))x\(Int(frame.height.rounded()))"
    }

    private func windowPoint(_ step: Step) throws -> XCUICoordinate? {
        guard step.label == nil, let x = step.x, let y = step.y else { return nil }
        return window(step.window).coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func window(_ title: String?) -> XCUIElement {
        guard let title else { return app.windows.firstMatch }
        return app.windows.matching(NSPredicate(format: "title BEGINSWITH %@ OR label BEGINSWITH %@", title, title)).firstMatch
    }

    // MARK: Artifacts

    private func screenshot(named name: String, window title: String? = nil) {
        // The window, never the screen: the desktop behind it can show the
        // user's real library in the iOS app.
        let window = window(title)
        guard window.exists else {
            XCTFail("screenshot \(name): no window\(title.map { " “\($0)”" } ?? "")")
            return
        }
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "\(name).png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func dump(named name: String) {
        guard let root = try? app.snapshot() else { return }
        let first = app.windows.firstMatch
        let origin = first.exists ? first.frame.origin : .zero
        var rows: [[String: Any]] = []
        // The window's own size first: a sweep over the dump (hit targets, a
        // toolbar control past the right edge) needs to know what it was.
        if first.exists {
            let frame = first.frame
            rows.append(["type": "window", "label": first.title, "identifier": "driver.window", "value": "",
                         "x": 0.0, "y": 0.0, "width": Double(frame.width), "height": Double(frame.height),
                         "enabled": true, "selected": false])
        }
        func walk(_ node: XCUIElementSnapshot) {
            let frame = node.frame
            if !(node.label.isEmpty && node.identifier.isEmpty && node.title.isEmpty && node.value == nil)
                || node.elementType == .button {
                rows.append([
                    "type": Self.typeName(node.elementType),
                    "label": !node.label.isEmpty ? node.label : !node.title.isEmpty ? node.title : (node.value as? String ?? ""),
                    "identifier": node.identifier,
                    "value": node.value.map { "\($0)" } ?? "",
                    "x": Double(frame.minX - origin.x), "y": Double(frame.minY - origin.y),
                    "width": Double(frame.width), "height": Double(frame.height),
                    "enabled": node.isEnabled, "selected": node.isSelected,
                ])
            }
            node.children.forEach(walk)
        }
        walk(root)
        attach(json: rows, named: "\(name).json")
    }

    private func writeReport() {
        attach(json: results, named: "report.json")
    }

    private func attach(json: Any, named name: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) else { return }
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Names

    /// Wall-clock time of each step, to line a hang in hangs.txt up with it.
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static let types: [String: XCUIElement.ElementType] = [
        "button": .button, "menuButton": .menuButton, "popUpButton": .popUpButton, "checkBox": .checkBox,
        "radioButton": .radioButton, "toggle": .toggle, "switch": .switch, "textField": .textField,
        "searchField": .searchField, "staticText": .staticText, "image": .image, "cell": .cell,
        "outlineRow": .outlineRow, "tableRow": .tableRow, "menuItem": .menuItem, "tab": .tab,
        "sheet": .sheet, "window": .window, "slider": .slider, "segmentedControl": .segmentedControl,
        "popover": .popover, "dialog": .dialog, "link": .link, "group": .group, "toolbar": .toolbar,
        "comboBox": .comboBox, "stepper": .stepper, "disclosureTriangle": .disclosureTriangle,
    ]

    private static func elementType(_ name: String?) -> XCUIElement.ElementType {
        name.flatMap { types[$0] } ?? .any
    }

    private static func typeName(_ type: XCUIElement.ElementType) -> String {
        types.first { $0.value == type }?.key ?? "\(type.rawValue)"
    }

    private static func keyName(_ text: String) -> String {
        switch text {
        case "escape": XCUIKeyboardKey.escape.rawValue
        case "return": XCUIKeyboardKey.return.rawValue
        case "delete": XCUIKeyboardKey.delete.rawValue
        case "tab": XCUIKeyboardKey.tab.rawValue
        case "space": XCUIKeyboardKey.space.rawValue
        case "left": XCUIKeyboardKey.leftArrow.rawValue
        case "right": XCUIKeyboardKey.rightArrow.rawValue
        case "up": XCUIKeyboardKey.upArrow.rawValue
        case "down": XCUIKeyboardKey.downArrow.rawValue
        default: text
        }
    }

    private static func modifiers(_ text: String?) -> XCUIElement.KeyModifierFlags {
        var flags: XCUIElement.KeyModifierFlags = []
        for part in (text ?? "").split(separator: ",") {
            switch part.trimmingCharacters(in: .whitespaces) {
            case "cmd": flags.insert(.command)
            case "shift": flags.insert(.shift)
            case "option": flags.insert(.option)
            case "ctrl": flags.insert(.control)
            default: break
            }
        }
        return flags
    }
}

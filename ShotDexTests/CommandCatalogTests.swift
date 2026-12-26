import Foundation
import Testing
@testable import ShotDex

/// FS-21 K5 / AC-38 and AC-15: one command vocabulary for the iPad menu bar
/// and the touch lists, no command only one device class has, and the menu
/// bar laid out as board `IP_MenuBar` draws it.
@Suite struct CommandCatalogTests {
    /// AC-38 (few-windows rule 2026-11-23): no exceptions — New Window, Open
    /// in New Window and Activity are gone, and every menu-bar command has a
    /// way on the iPhone that is not window chrome.
    @Test func iPadAndPhoneShareEveryCommand() {
        #expect(CommandCatalog.platformExceptions.isEmpty)
        let menuBar = AppCommand.Menu.allCases.flatMap { menu in
            CommandCatalog.menuBar(menu).flatMap { $0 }.flatMap { [$0.command] + $0.children }
        }
        let titles = Set(menuBar.map(\.title))
        for gone in ["New Window", "Open in New Window", "Activity"] {
            #expect(!titles.contains(gone), "\(gone) is a window the few-windows rule removed")
        }
        for command in menuBar {
            switch command.phonePath {
            case .system:
                #expect(command.origin == .system, "\(command) claims the system's row but ShotDex draws it")
            case .frameChrome:
                // The sidebar and the inspector are the frame itself; Forward
                // has no stack to go forward in on the phone.
                #expect([.toggleSidebar, .toggleInspector, .forward].contains(command), "\(command) has no phone path")
            case .list(let surface):
                if CommandCatalog.commands(on: surface).contains(command) == false {
                    // Reached through a row of that list (Export ▸ through Export…).
                    #expect([.exportMenu, .exportUnmodifiedOriginals, .uploadToServer, .shareMenu, .newVideoProject,
                             .selectAll, .deselectAll, .favorite, .rating, .pick, .reject, .clearFlag, .create, .playSlideshow]
                        .contains(command), "\(command) names \(surface) but is not in it")
                }
            case .screen(let place):
                #expect(!place.isEmpty)
            }
        }
    }

    /// The three touch lists draw from the catalog and hold each row once;
    /// a photo command maps both ways.
    @Test func touchListsHoldEachRowOnce() {
        for surface in CommandCatalog.Surface.allCases {
            let rows = CommandCatalog.commands(on: surface)
            #expect(Set(rows).count == rows.count, "\(surface) repeats a row")
        }
        for command in PhotoCommand.allCases {
            #expect(PhotoCommand(command.command) == command)
        }
        // The album's rows and the Photos block keep their order (FS-01.09 §2, AC-11).
        #expect(PhotoCommand.albumSelectionMenu == [
            .pasteEdits, .combine, .cull, .collage, .video, .markup, .resize, .export, .addToCollection, .captionKeywords, .exportEXIF, .duplicate,
        ])
        #expect(PhotoCommand.selectionLibraryMenu == [.adjustDate, .adjustLocation, .copy])
    }

    /// The iPad's rows the phone gained through its ⋯ (FS-21.01b §5, row 22e,
    /// AC-55): Rotate both ways and Print… in the viewer's, Print… in a
    /// selection's, Go to Date… in the Library's filter menu.
    @Test func phoneMenusCarryRotatePrintAndGoToDate() {
        let viewer = CommandCatalog.commands(on: .viewerMenu)
        for command in [AppCommand.rotateCounterclockwise, .rotateClockwise, .print] {
            #expect(viewer.contains(command))
            #expect(command.isBuilt)
            #expect(command.phonePath == .list(.selectionMenu) || command.phonePath == .list(.viewerMenu))
        }
        #expect(CommandCatalog.commands(on: .selectionMenu).contains(.print))
        #expect(AppCommand.goToDate.isBuilt)
        #expect(AppCommand.goToDate.phonePath == .screen("Library filter menu"))
        #expect(AppCommand.rotateCounterclockwise.key.map(VideoShortcut.label) == "⌘R")
        #expect(AppCommand.rotateClockwise.key.map(VideoShortcut.label) == "⌥⌘R")
        #expect(AppCommand.print.key.map(VideoShortcut.label) == "⌘P")
        let enabled = ShellCommandPublisher.enabled(
            selection: .init(count: 1, imageCount: 1, offered: [.rotateClockwise, .print]),
            inspectorShown: nil, canGoBack: false, canSearch: true
        )
        #expect(enabled.isSuperset(of: [.rotateClockwise, .print, .goToDate]))
        let videosOnly = ShellCommandPublisher.enabled(
            selection: .init(count: 1, imageCount: 0, offered: [.rotateClockwise, .print]),
            inspectorShown: nil, canGoBack: false, canSearch: true
        )
        #expect(!videosOnly.contains(.rotateClockwise), "a video does not turn")
        #expect(!videosOnly.contains(.print))
    }

    /// FS-02.04 AC-12: Revert to Original… is in the viewer's ⋯ on every
    /// device, and in the iPad menu bar the viewer answers it only for an
    /// edited photo; the grid's selection never does.
    @Test func viewerOffersRevertToOriginal() {
        #expect(CommandCatalog.commands(on: .viewerMenu).contains(.revertToOriginal))
        #expect(!CommandCatalog.commands(on: .selectionMenu).contains(.revertToOriginal))
        #expect(AppCommand.revertToOriginal.phonePath == .list(.viewerMenu))
        #expect(CommandCatalog.viewerMenuBar.contains(.revertToOriginal))
        func enabled(_ viewer: Set<AppCommand>?) -> Set<AppCommand> {
            ShellCommandPublisher.enabled(
                selection: .init(count: 1, imageCount: 1, offered: [.delete]),
                inspectorShown: nil, canGoBack: false, canSearch: true, viewerCommands: viewer
            )
        }
        #expect(enabled([.revertToOriginal]).contains(.revertToOriginal))
        #expect(!enabled([.delete]).contains(.revertToOriginal), "an unedited photo has nothing to revert")
        #expect(!enabled(nil).contains(.revertToOriginal))
    }

    /// FS-05.05 AC-71: the viewer answers Markup only when its photo offers
    /// it (never a video), whatever the grid behind it has selected.
    @Test func viewerOffersMarkupForItsPhotoOnly() {
        #expect(CommandCatalog.viewerMenuBar.contains(.markup))
        #expect(!CommandCatalog.commands(on: .viewerMenu).contains(.markup), "the viewer has a button")
        func enabled(_ viewer: Set<AppCommand>) -> Set<AppCommand> {
            ShellCommandPublisher.enabled(
                selection: .init(count: 1, imageCount: 1, offered: [.markup]),
                inspectorShown: nil, canGoBack: false, canSearch: true, viewerCommands: viewer
            )
        }
        #expect(enabled([.edit, .markup]).contains(.markup))
        #expect(!enabled([.edit]).contains(.markup), "a video on screen")
    }

    /// FS-05.05 AC-72: Markup takes exactly one photo. Image › Create opens
    /// for it alone too.
    @Test(arguments: [(0, 0, false), (1, 1, true), (2, 2, false), (1, 0, false), (2, 1, false)])
    func markupTakesExactlyOnePhoto(count: Int, images: Int, isEnabled: Bool) {
        let enabled = ShellCommandPublisher.enabled(
            selection: .init(count: count, imageCount: images, offered: [.markup]),
            inspectorShown: nil, canGoBack: false, canSearch: true
        )
        #expect(enabled.contains(.markup) == isEnabled)
        #expect(enabled.contains(.create) == isEnabled)
    }

    /// Each view draws every row its list holds: a catalog row with no case
    /// in the view's switch would vanish into `default` (R1 review). The
    /// sets are written beside each switch, so a case deleted from a switch
    /// without its set is not caught — only rows added to the catalog are.
    @Test @MainActor func viewsDrawEveryCatalogRow() {
        #expect(SelectionToolbarItems.handledCommands == Set(CommandCatalog.commands(on: .selectionMenu)))
        #expect(PhotoTileContextMenu.handledCommands == Set(CommandCatalog.commands(on: .tileMenu)))
        #expect(PhotoDetailScreen.overflowCommands == Set(CommandCatalog.commands(on: .viewerMenu)))
    }

    /// AC-15: eight menus, the board's rows in the board's groups (system rows
    /// and rows still to build included, so the whole board is checked).
    @Test func menuBarMatchesBoard() {
        #expect(AppCommand.Menu.allCases.map(\.rawValue) == ["app", "file", "edit", "view", "image", "go", "window", "help"])
        // Board `IP_MenuBar`, row by row. Where the board shows a live title
        // the catalog holds the row's stem: "Export 3 Photos…" is Export…,
        // "Undo Rotate" is Undo, "Hide Sidebar" (sidebar open) is Show Sidebar.
        let board: [AppCommand.Menu: [[String]]] = [
            .app: [["About ShotDex"], ["Settings…"]],
            .file: [
                ["New Album", "New Album with Selection", "New Smart Album…", "New Video Project", "New Chart…"],
                ["Connect to Server…"],
                ["Open"],
                ["Export", "Upload to Server…", "Share"],
                ["Close Window", "Print…"],
            ],
            .edit: [
                ["Undo", "Redo"],
                ["Cut", "Copy", "Paste", "Select All", "Deselect All"],
                ["Copy Edits", "Paste Edits", "Sync Edits", "Revert to Original…"],
                ["Search", "Advanced Search…"],
            ],
            .view: [
                ["as Grid", "as List"],
                ["Sort By", "Filter", "Filter and Sort…", "Show Filter Bar"],
                ["Zoom In", "Zoom Out", "Show Info on Thumbnails", "Show File Type Badges", "Group by Day"],
                ["Show Original"],
                ["Show Sidebar", "Show Inspector"],
                ["Play Slideshow"],
            ],
            .image: [
                ["Edit", "Compare", "Quick Look", "Get Info"],
                ["Rotate Counterclockwise", "Rotate Clockwise"],
                ["Favorite", "Rating", "Pick", "Reject", "Clear Flag", "Start Culling Pass", "Caption & Keywords…"],
                ["Adjust Date & Time…", "Adjust Location…"],
                ["Create", "Combine Photos", "Resize…"],
                ["Delete Rejected…", "Duplicate", "Hide", "Delete"],
            ],
            .go: [
                ["Back", "Forward"],
                ["All Photos", "Favorites", "Videos", "RAW", "Recently Added"],
                ["On This Day", "Albums"],
                ["Statistics", "Duplicates", "Collages", "Video Projects", "On Server"],
                ["Go to Date…"],
            ],
            .window: [["Video Studio"]],
            .help: [["ShotDex Help", "Search Syntax", "Keyboard Shortcuts"], ["ShotDex Support…"]],
        ]
        for menu in AppCommand.Menu.allCases {
            let titles = CommandCatalog.menuBar(menu).map { $0.map(\.command.title) }
            #expect(titles == board[menu], "\(menu) differs from IP_MenuBar")
            for row in CommandCatalog.menuBar(menu).flatMap({ $0 }) {
                #expect(row.command.menu == menu)
                #expect(row.children.allSatisfy { $0.menu == menu })
            }
        }
        // Submenus: File › Export, Image › Create.
        #expect(CommandCatalog.menuBar(.file)[3][0].children == [.exportPhotos, .exportUnmodifiedOriginals, .exportEXIF, .saveToPhotos])
        #expect(CommandCatalog.menuBar(.image)[4][0].children == [.createCollage, .createVideo, .markup])
    }

    /// The board's keys (IP_MenuBar, MAC_STYLE §Shortcuts), one command per
    /// key, and the editor's from `EditorShortcut` (shared with the Mac).
    @Test func keysAreTheBoardsAndUnique() {
        typealias Key = VideoShortcut.Key
        let commandKeys = AppCommand.allCases.compactMap { command in command.key.map { (command, $0) } }
        var seen: [Key: AppCommand] = [:]
        for (command, key) in commandKeys {
            #expect(seen[key] == nil, "\(command) and \(seen[key].map(String.init(describing:)) ?? "") share \(VideoShortcut.label(key))")
            seen[key] = command
        }
        #expect(AppCommand.search.key.map(VideoShortcut.label) == "⌘F")
        #expect(AppCommand.toggleSidebar.key == EditorShortcut.toggleSidebar.key)
        #expect(AppCommand.toggleInspector.key.map(VideoShortcut.label) == "⌥⌘I")
        #expect(AppCommand.edit.key.map(VideoShortcut.label) == "⌘E")
        #expect(AppCommand.compare.key.map(VideoShortcut.label) == "⌥⌘C")
        #expect(AppCommand.getInfo.key.map(VideoShortcut.label) == "⌘I")
        #expect(AppCommand.delete.key.map(VideoShortcut.label) == "⌘⌫")
        #expect(AppCommand.goAllPhotos.key.map(VideoShortcut.label) == "⌥⌘1")
        #expect(AppCommand.goStatistics.key.map(VideoShortcut.label) == "⌥⌘6")
        // Bare keys (. P X U, Space) stay on the screens' hidden buttons (K7).
        for command in [AppCommand.favorite, .pick, .reject, .clearFlag, .quickLook] {
            #expect(command.key != nil)
            #expect(command.menuKey == nil, "\(command)'s bare key would take letters typed in a field")
        }
    }

    /// What ShotDex draws today: built rows only, Window left to the system.
    @Test func builtMenuBarDropsPendingRows() {
        for menu in AppCommand.Menu.allCases {
            for row in CommandCatalog.builtMenuBar(menu).flatMap({ $0 }) {
                #expect(row.command.isBuilt, "\(row.command) is drawn but not built")
                #expect(row.children.allSatisfy { $0.isBuilt })
            }
        }
        #expect(CommandCatalog.builtMenuBar(.window).isEmpty)
        #expect(CommandCatalog.builtMenuBar(.go).flatMap { $0 }.map(\.command).first == .back)
        #expect(CommandCatalog.builtMenuBar(.image).flatMap { $0 }.map(\.command).contains(.edit))
    }

    /// FS-21.02 §3 (row 22f1): the viewer pushed in the frame draws the
    /// board's toolbar capsule from the catalog, and while it is open the
    /// menu bar answers for its photo — Back closes it, Image's rows act on
    /// the photo on screen, and the grid's selection behind it answers nothing.
    @Test func viewerInTheFrameAnswersTheMenuBar() {
        #expect(CommandCatalog.viewerToolbar == [.favorite, .rotateCounterclockwise, .markup, .share, .delete])
        let menuBar = Set(AppCommand.Menu.allCases.flatMap { CommandCatalog.builtMenuBar($0).flatMap { $0 }.flatMap { [$0.command] + $0.children } })
        for command in CommandCatalog.viewerMenuBar {
            #expect(command.isBuilt, "\(command) is answered by the viewer but not built")
            #expect(menuBar.contains(command), "\(command) is not a menu-bar row")
        }
        #expect(CommandCatalog.viewerMenuBar.contains(.back))
        let selection = ShellCommandPublisher.SelectionFacts(count: 3, imageCount: 3, offered: [.edit, .compare, .delete, .createCollage, .favorite])
        let open = ShellCommandPublisher.enabled(
            selection: selection, inspectorShown: nil, canGoBack: false, canSearch: true,
            viewerCommands: [.favorite, .delete, .rotateClockwise, .createCollage]
        )
        #expect(open.isSuperset(of: [.back, .favorite, .delete, .rotateClockwise, .goStatistics, .toggleSidebar]))
        #expect(!open.contains(.compare), "the grid's selection behind the viewer answers nothing")
        #expect(!open.contains(.createCollage), "only the viewer's own rows")
        #expect(!open.contains(.edit), "Edit only when the viewer offers it")
        let closed = ShellCommandPublisher.enabled(selection: selection, inspectorShown: nil, canGoBack: false, canSearch: true)
        #expect(closed.contains(.compare))
        #expect(!closed.contains(.back))
    }

    /// Row 22f2: Get Info lives in the inspector (few-windows rule,
    /// 2026-11-23). ⌘I is built, the viewer answers it for its photo, and on
    /// the Library grid it opens the inspector on the chosen photos — only
    /// while something is chosen and the screen has an inspector.
    @Test func getInfoIsTheInspectorsKey() {
        #expect(AppCommand.getInfo.isBuilt)
        #expect(CommandCatalog.viewerMenuBar.isSuperset(of: [.getInfo, .toggleInspector]))
        let imageRows = CommandCatalog.builtMenuBar(.image).flatMap { $0 }.map(\.command)
        #expect(imageRows.contains(.getInfo))
        let open = ShellCommandPublisher.enabled(
            selection: nil, inspectorShown: nil, canGoBack: false, canSearch: true,
            viewerCommands: [.getInfo, .toggleInspector]
        )
        #expect(open.isSuperset(of: [.getInfo, .toggleInspector]))
        let one = ShellCommandPublisher.SelectionFacts(count: 1, imageCount: 1, offered: [.delete])
        #expect(ShellCommandPublisher.enabled(selection: one, inspectorShown: false, canGoBack: false, canSearch: true).contains(.getInfo))
        #expect(!ShellCommandPublisher.enabled(selection: nil, inspectorShown: false, canGoBack: false, canSearch: true).contains(.getInfo))
        #expect(!ShellCommandPublisher.enabled(selection: one, inspectorShown: nil, canGoBack: true, canSearch: true).contains(.getInfo),
                "no inspector on this screen: nothing for ⌘I to open")
    }

    /// The frame keeps the viewer's slot (22f R1): a stale lease — the
    /// screen of an earlier viewer going away late — never closes a newer
    /// viewer, and a reset (another row) forgets the viewer and its rows.
    @Test @MainActor func viewerPresenceKeepsOneLease() {
        let presence = ShellViewerPresence()
        #expect(!presence.isOpen)
        var closes = 0
        let first = UUID()
        presence.open(first) { closes += 1 }
        let second = UUID()
        presence.open(second) { closes += 10 }
        presence.ended(first)
        #expect(presence.isOpen, "an earlier viewer's end leaves the newer one open")
        presence.answer(enabled: [.delete, .favorite], perform: { _ in }, rate: { _ in })
        #expect(presence.enabledCommands == [.delete, .favorite])
        presence.close()
        #expect(closes == 10)
        presence.reset()
        #expect(!presence.isOpen)
        #expect(presence.enabledCommands.isEmpty)
        presence.ended(second)
        #expect(!presence.isOpen)
    }

    /// Image's rows answer only while photos are chosen; Compare from two.
    @Test func selectionRowsFollowTheSelection() {
        let none = ShellCommandPublisher.enabled(selection: nil, inspectorShown: nil, canGoBack: false, canSearch: true)
        #expect(!none.contains(.edit))
        #expect(!none.contains(.toggleInspector))
        #expect(!none.contains(.back))
        #expect(none.contains(.goStatistics))
        #expect(none.contains(.search))
        let offered: Set<AppCommand> = [.edit, .compare, .favorite, .hide, .delete, .resize]
        let one = ShellCommandPublisher.enabled(
            selection: .init(count: 1, imageCount: 1, offered: offered),
            inspectorShown: false, canGoBack: true, canSearch: true
        )
        #expect(one.isSuperset(of: [.edit, .favorite, .delete, .resize, .toggleInspector, .back]))
        #expect(!one.contains(.compare))
        #expect(one.contains(.hide))
        let two = ShellCommandPublisher.enabled(
            selection: .init(count: 2, imageCount: 0, offered: offered),
            inspectorShown: nil, canGoBack: false, canSearch: true
        )
        #expect(two.contains(.compare))
        #expect(two.contains(.hide))
        #expect(!two.contains(.edit), "videos only: nothing to edit")
    }

    /// Row 23b (task 48): the editor's Edit and View rows are built and
    /// drawn, keyed by `EditorShortcut`, and act only on what the photo on the
    /// canvas can do — nothing while it opens, saves or a text layer is typed.
    @Test func editorRowsAnswerForThePhotoOnTheCanvas() {
        let menuBar = Set(AppCommand.Menu.allCases.flatMap { CommandCatalog.builtMenuBar($0).flatMap { $0 }.map(\.command) })
        for command in CommandCatalog.editorMenuBar {
            #expect(command.isBuilt)
            #expect(menuBar.contains(command), "\(command) is not drawn")
        }
        #expect(AppCommand.copyEdits.menuKey.map(VideoShortcut.label) == "⇧⌘C")
        #expect(AppCommand.pasteEdits.menuKey.map(VideoShortcut.label) == "⇧⌘V")
        // A bare key never binds in the menu bar (it would eat typed letters).
        #expect(AppCommand.showOriginal.menuKey == nil)
        let idle = CommandCatalog.EditorFacts(
            hasEdit: false, hasCopiedEdit: false, isMultiPhoto: false, canRevertToOriginal: false, isTyping: false, isBusy: false
        )
        #expect(CommandCatalog.editorEnabled(idle) == [.showOriginal])
        var full = idle
        full.hasEdit = true
        full.hasCopiedEdit = true
        full.isMultiPhoto = true
        full.canRevertToOriginal = true
        #expect(CommandCatalog.editorEnabled(full) == Set(CommandCatalog.editorMenuBar))
        var typing = full
        typing.isTyping = true
        #expect(CommandCatalog.editorEnabled(typing).isEmpty)
        var busy = full
        busy.isBusy = true
        #expect(CommandCatalog.editorEnabled(busy).isEmpty)
    }
}

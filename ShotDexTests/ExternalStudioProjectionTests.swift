import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import ShotDex

/// FS-26 §4 Video Studio row, §5, AC-19 and AC-20 (Video Studio half), row
/// 28i: the project's frame on the external screen, the studio session the
/// external scene draws from, and the studio's bare `B`.
struct ExternalStudioProjectionTests {
    private let hd = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    /// AC-19: 16:9 fills a 1920×1080 screen; 9:16 is 608×1080 in the middle
    /// on black (board `IP_ExternalScreen` content `videoStudio`); 1:1 is
    /// 1080×1080 (§4).
    @Test func ac19ProjectFrames() {
        let wide = ExternalStudioProjection.frame(canvas: VideoOutputSpec.frameSize(aspect: .r16x9, resolution: .p1080),
                                                  in: hd)
        #expect(wide == hd)

        let tall = ExternalStudioProjection.frame(canvas: VideoOutputSpec.frameSize(aspect: .r9x16, resolution: .p1080),
                                                  in: hd)
        #expect(abs(tall.width - 608) <= 0.5)
        #expect(tall.height == 1080)
        #expect(abs(tall.midX - 960) < 0.001, "centred")
        #expect(tall.minY == 0)

        let square = ExternalStudioProjection.frame(canvas: VideoOutputSpec.frameSize(aspect: .r1x1, resolution: .p1080),
                                                    in: hd)
        #expect(square == CGRect(x: 420, y: 0, width: 1080, height: 1080))
    }

    /// The project's own shape decides, not its resolution, nor the screen's
    /// size: a 720p 9:16 project on a 4K screen is still a centred column.
    @Test(arguments: [VideoAspect.r16x9, .r9x16, .r1x1, .r4x5, .r4x3, .r21x9])
    func frameKeepsTheProjectsShapeOnAnyScreen(_ aspect: VideoAspect) {
        let uhd = CGRect(x: 0, y: 0, width: 3840, height: 2160)
        for resolution in [VideoResolution.p720, .p1080] {
            let canvas = VideoOutputSpec.frameSize(aspect: aspect, resolution: resolution)
            let frame = ExternalStudioProjection.frame(canvas: canvas, in: uhd)
            #expect(abs(frame.width / frame.height - canvas.width / canvas.height) < 0.001)
            #expect(uhd.contains(frame.insetBy(dx: 0.001, dy: 0.001)))
            #expect(frame.width == 3840 || frame.height == 2160, "fitted: touches two edges")
            #expect(abs(frame.midX - 1920) < 0.001 && abs(frame.midY - 1080) < 0.001)
        }
    }

    /// A project that can no longer be drawn is forgotten only if it is the
    /// last shown; Blank is untouched.
    @Test func forgetDropsOnlyThatLastShown() {
        var projection = ExternalProjection()
        projection.show(.videoStudio(projectId: "p"))
        projection.isBlank = true
        projection.forget(.videoStudio(projectId: "q"))
        #expect(projection.lastShown == .videoStudio(projectId: "p"))
        projection.forget(.videoStudio(projectId: "p"))
        #expect(projection.lastShown == nil)
        #expect(projection.isBlank)
        projection.isBlank = false
        #expect(projection.content == .black)
    }

    @Test func degenerateCanvasIsNothing() {
        #expect(ExternalStudioProjection.frame(canvas: .zero, in: hd) == .zero)
    }

    /// Held original: the player alone, as on the device (FS-12.15 §3).
    @Test func overlaysFollowTheOriginalHold() {
        #expect(ExternalStudioProjection.drawsOverlays(showsOriginal: false))
        #expect(!ExternalStudioProjection.drawsOverlays(showsOriginal: true))
    }

    /// Before and After draws a pair in one frame: the screen shows After.
    @Test func pairShowsTheAfterHalf() {
        #expect(ExternalStudioProjection.showsAfterHalf(drawsPair: true))
        #expect(!ExternalStudioProjection.showsAfterHalf(drawsPair: false))
    }

    @Test(arguments: [(true, false, true), (false, false, false), (true, true, false), (false, true, false)])
    func reportsOnlyWhileProjectingOutsideHidden(_ projecting: Bool, _ isPrivate: Bool, _ expected: Bool) {
        #expect(ExternalStudioProjection.reportsProject(isProjecting: projecting, isInPrivateContext: isPrivate) == expected)
    }

    /// AC-20: bare `B` blanks only while a display shows ShotDex, outside
    /// Hidden, and never while typing or under a sheet (FS-12.17b §3).
    @Test func bKeyGate() {
        #expect(ExternalStudioProjection.bKeyBlanksExternalDisplay(isProjecting: true, isInPrivateContext: false,
                                                                    isTypingText: false, modalIsUp: false))
        let off: [(Bool, Bool, Bool, Bool)] = [
            (false, false, false, false), (true, true, false, false),
            (true, false, true, false), (true, false, false, true),
        ]
        for (projecting, isPrivate, typing, modal) in off {
            #expect(!ExternalStudioProjection.bKeyBlanksExternalDisplay(
                isProjecting: projecting, isInPrivateContext: isPrivate, isTypingText: typing, modalIsUp: modal))
        }
    }

    /// The studio binds no bare `B` of its own (⌘B is Split): the key means
    /// one thing in the studio.
    @Test func noStudioShortcutIsABareB() {
        for shortcut in VideoShortcut.allCases {
            guard let key = shortcut.key, key.input == .character("b") || key.input == .character("B") else { continue }
            #expect(!key.modifiers.isEmpty, "\(shortcut) takes a bare B")
        }
    }
}

/// The studio session in `ExternalDisplayModel` (row 28i): what the external
/// scene draws, and what is held after the studio closes.
@MainActor
struct ExternalDisplayStudioTests {
    /// The studio as the model sees it: a player it may rebuild or let go.
    final class FakeStudio: ExternalStudioSource {
        var player: AVPlayer?
        var isClosed = false
        var projectedAssetIds: Set<String>
        init(player: AVPlayer? = AVPlayer(), clips: Set<String> = ["C1", "C2"]) {
            self.player = player
            projectedAssetIds = clips
        }
    }

    private static let hd = ExternalDisplayModel.Display(bounds: CGSize(width: 1920, height: 1080),
                                                         pixelSize: CGSize(width: 1920, height: 1080))

    /// `appIsActive`: false models the app going to the background, which
    /// disconnects the scene too (not an unplug).
    private func connectedModel(appIsActive: Bool = true) -> ExternalDisplayModel {
        let model = ExternalDisplayModel(disconnectConfirmation: .zero, toastDuration: .zero,
                                         appIsActive: { appIsActive })
        model.displayConnected(Self.hd, session: "s")
        return model
    }

    /// Open `studio` on `model` and close it while it is on screen.
    private func closedStudio(on model: ExternalDisplayModel, _ given: FakeStudio? = nil) -> FakeStudio {
        let studio = given ?? FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.closeStudio(studio, projectId: "p")
        studio.player = nil  // the studio lets go of it after closing
        return studio
    }

    /// AC-19: the external screen draws the studio's own player — one
    /// clock, so play, pause and scrub cannot drift by a frame.
    @Test func openStudioProjectsItsOwnPlayer() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        #expect(model.content == .item(.videoStudio(projectId: "p")))
        #expect(model.studioPlayer(for: "p") === studio.player)
        #expect(model.studio(for: "other") == nil)
    }

    /// A rebuilt preview item rides the same player; a new player (first
    /// load) is drawn as soon as the studio has it.
    @Test func followsTheStudiosPlayer() {
        let model = connectedModel()
        let studio = FakeStudio(player: nil)
        model.openStudio(studio, projectId: "p")
        #expect(model.studioPlayer(for: "p") == nil, "black until the first item")
        let player = AVPlayer()
        studio.player = player
        #expect(model.studioPlayer(for: "p") === player)
    }

    /// No display: nothing reported, nothing becomes the "last shown" — and a
    /// display plugged in while the studio is open puts the project up (the
    /// screen reports again on `isProjecting`).
    @Test func noDisplayReportsNothingUntilOnePlugsIn() {
        let model = ExternalDisplayModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        #expect(model.content == .black)
        #expect(model.projection.lastShown == nil)
        model.displayConnected(Self.hd, session: "s")
        model.openStudio(studio, projectId: "p")
        #expect(model.studioPlayer(for: "p") === studio.player)
    }

    /// Re-reporting the same project (the screen's key changed) is not a new
    /// show: Blank stays, nothing else is dropped.
    @Test func reopeningWhileBlankKeepsBlank() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.toggleBlank()
        model.openStudio(studio, projectId: "p")
        #expect(model.content == .black, "re-reporting must not un-blank")
        #expect(model.studio?.isOpen == true)
        model.toggleBlank()
        #expect(model.studioPlayer(for: "p") === studio.player)
    }

    /// Q2 / §4: the studio closes (Export done, Close) → the screen keeps the
    /// project's last frame on the paused player, until something else is
    /// shown.
    @Test func closedStudioKeepsItsLastFrameUntilSomethingElse() {
        let model = connectedModel()
        let studio = FakeStudio()
        let player = studio.player
        _ = closedStudio(on: model, studio)
        #expect(model.studioPlayer(for: "p") === player)
        #expect(model.studio?.isOpen == false)
        model.show(.photo(assetId: "x", region: nil))
        #expect(model.studio == nil, "released: no player or studio model held for a photo")
    }

    @Test func showingTheSameProjectAgainKeepsAClosedStudio() {
        let model = connectedModel()
        _ = closedStudio(on: model)
        model.show(.videoStudio(projectId: "p"))
        #expect(model.studio?.isOpen == false)
        model.show(.videoStudio(projectId: "q"))
        #expect(model.studio == nil, "another project releases it")
    }

    @Test func closingWithNoPlayerHoldsNothingToDraw() {
        let model = connectedModel()
        _ = closedStudio(on: model, FakeStudio(player: nil))
        #expect(model.studio?.isOpen == false)
        #expect(model.studioPlayer(for: "p") == nil)
    }

    /// Blank off after closing shows the last frame: Blank is no reason to
    /// let it go.
    @Test func closingWhileBlankStillHoldsTheLastFrame() {
        let model = connectedModel()
        let studio = FakeStudio()
        let player = studio.player
        model.openStudio(studio, projectId: "p")
        model.toggleBlank()
        model.closeStudio(studio, projectId: "p")
        model.toggleBlank()
        #expect(model.studioPlayer(for: "p") === player)
    }

    /// A studio that is not what the screen shows holds nothing once closed.
    @Test func closingWhenNotShownHoldsNothing() {
        let model = ExternalDisplayModel()
        let offline = FakeStudio()
        model.openStudio(offline, projectId: "p")
        model.closeStudio(offline, projectId: "p")
        #expect(model.studio == nil, "no display")

        let projecting = connectedModel()
        let studio = FakeStudio()
        projecting.openStudio(studio, projectId: "q")
        projecting.show(.photo(assetId: "x", region: nil))
        #expect(projecting.studio != nil, "an open studio is its screen's")
        projecting.closeStudio(studio, projectId: "q")
        #expect(projecting.studio == nil, "the photo is on screen")
    }

    /// Only the studio that opened the session closes it: a late close from
    /// a replaced screen of the same project, or another project, is ignored.
    @Test func closeFromAnotherStudioChangesNothing() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.closeStudio(studio, projectId: "q")
        model.closeStudio(FakeStudio(), projectId: "p")
        #expect(model.studio?.isOpen == true)
        #expect(model.studioPlayer(for: "p") === studio.player)
    }

    /// AC-20: `B` → black (nothing drawn) and back, the session untouched.
    @Test func blankHidesTheFrameAndKeepsTheSession() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.toggleBlank()
        #expect(model.content == .black)
        #expect(model.studioPlayer(for: "p") == nil)
        #expect(model.studio != nil)
        model.toggleBlank()
        #expect(model.studioPlayer(for: "p") === studio.player)
    }

    /// AC-11 with the studio: Blank survives an unplug and a re-plug.
    @Test func blankSurvivesUnplugAndReplug() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.toggleBlank()
        model.displayDisconnected(session: "s")
        model.displayConnected(Self.hd, session: "s")
        model.openStudio(studio, projectId: "p")
        #expect(model.isBlank)
        #expect(model.studioPlayer(for: "p") == nil)
    }

    /// Unplugged: an open studio stays and reports again on re-plug; a closed
    /// one goes — and so does the project as the last shown (its player
    /// cannot be drawn again: black, not a promise).
    @Test func unplugReleasesOnlyAClosedStudio() async {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.displayDisconnected(session: "s")
        await model.waitForDisconnectCheck()
        #expect(model.studio?.isOpen == true)
        model.displayConnected(Self.hd, session: "s")
        model.openStudio(studio, projectId: "p")
        #expect(model.studioPlayer(for: "p") === studio.player)

        model.closeStudio(studio, projectId: "p")
        #expect(model.studio?.isOpen == false)
        model.displayDisconnected(session: "s")
        await model.waitForDisconnectCheck()
        #expect(model.studio == nil)
        model.displayConnected(Self.hd, session: "s")
        #expect(model.content == .black)
        #expect(model.projection.lastShown == nil)
    }

    @Test func oneOfTwoDisplaysGoingKeepsAClosedStudio() async {
        let model = connectedModel()
        model.displayConnected(.init(bounds: CGSize(width: 1280, height: 720),
                                     pixelSize: CGSize(width: 1280, height: 720)), session: "t")
        _ = closedStudio(on: model)
        model.displayDisconnected(session: "s")
        await model.waitForDisconnectCheck()
        #expect(model.studio?.isOpen == false, "display t still shows the last frame")
        model.displayDisconnected(session: "t")
        await model.waitForDisconnectCheck()
        #expect(model.studio == nil)
    }

    /// AC-13: going to the background disconnects the scene too — the closed
    /// project's last frame comes back with the app, it is no unplug.
    @Test func backgroundKeepsAClosedStudio() async {
        let model = connectedModel(appIsActive: false)
        let studio = FakeStudio()
        let player = studio.player
        _ = closedStudio(on: model, studio)
        model.displayDisconnected(session: "s")
        await model.waitForDisconnectCheck()
        #expect(model.studio?.isOpen == false)
        model.displayConnected(Self.hd, session: "s")
        #expect(model.studioPlayer(for: "p") === player)
    }

    /// Unplugged while Blank with a closed studio: Blank stays, the project
    /// goes.
    @Test func unplugWhileBlankKeepsBlankAndDropsTheClosedStudio() async {
        let model = connectedModel()
        _ = closedStudio(on: model)
        model.toggleBlank()
        model.displayDisconnected(session: "s")
        await model.waitForDisconnectCheck()
        #expect(model.isBlank)
        #expect(model.studio == nil)
        #expect(model.projection.lastShown == nil)
    }

    /// Closing inside Hidden (or with no display): nothing is held, so the
    /// project is not promised for afterwards.
    @Test func closingInsideHiddenForgetsTheProject() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        let lease = model.privateContextLease()
        lease.begin()
        model.closeStudio(studio, projectId: "p")
        lease.end()
        #expect(model.studio == nil)
        #expect(model.projection.lastShown == nil)
        #expect(model.content == .black)
    }

    /// The reporter of a screen going away may fire after its studio closed:
    /// a closed studio never comes back as open.
    @Test func aClosedStudioNeverReopens() {
        let model = connectedModel()
        let studio = FakeStudio()
        _ = closedStudio(on: model, studio)
        studio.isClosed = true
        model.openStudio(studio, projectId: "p")
        #expect(model.studio?.isOpen == false)

        let none = connectedModel()
        let gone = FakeStudio()
        gone.isClosed = true
        none.openStudio(gone, projectId: "q")
        #expect(none.studio == nil)
        #expect(none.content == .black)
    }

    /// An open studio whose clip was withdrawn reports again once it dropped
    /// the clip (the frame no longer shows it).
    @Test func withdrawnClipStaysOffAfterTheStudioReportsAgain() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.withdraw(["C2"])
        studio.projectedAssetIds = ["C1"]
        model.openStudio(studio, projectId: "p")
        #expect(model.studioPlayer(for: "p") === studio.player)
    }

    /// Hidden (black, never shown) lets a closed studio go, and the project
    /// does not come back after it.
    @Test func hiddenReleasesAClosedStudio() {
        let model = connectedModel()
        _ = closedStudio(on: model)
        let lease = model.privateContextLease()
        lease.begin()
        #expect(model.content == .black)
        #expect(model.studio == nil)
        lease.end()
        #expect(model.content == .black)
    }

    /// An open studio is kept through Hidden (black meanwhile) and is back
    /// when it ends; one opened inside Hidden records nothing.
    @Test func hiddenKeepsAnOpenStudioAndRecordsNothing() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        let lease = model.privateContextLease()
        lease.begin()
        #expect(model.studio?.isOpen == true)
        #expect(model.studio(for: "p") == nil, "black, nothing drawn")
        lease.end()
        #expect(model.studioPlayer(for: "p") === studio.player)

        let fresh = connectedModel()
        let hidden = fresh.privateContextLease()
        hidden.begin()
        fresh.openStudio(FakeStudio(), projectId: "q")
        #expect(fresh.projection.lastShown == nil, "Hidden never records a project")
        fresh.closeStudio(fresh.studio!.source, projectId: "q")
        #expect(fresh.studio == nil, "nothing held for a project never shown")
        hidden.end()
    }

    /// A clip of the project hidden or deleted withdraws its frame (§4
    /// Hidden row); a closed studio goes with it.
    @Test func withdrawingAClipWithdrawsTheProject() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.withdraw(["C2"])
        #expect(model.content == .black)
        #expect(model.studio?.isOpen == true, "the open studio is its screen's")

        let closed = connectedModel()
        _ = closedStudio(on: closed)
        closed.withdraw(["C1"])
        #expect(closed.content == .black)
        #expect(closed.studio == nil)
    }

    /// A photo that is not in the project leaves it up.
    @Test func withdrawingAnotherPhotoLeavesTheProject() {
        let model = connectedModel()
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.withdraw(["A"])
        #expect(model.studioPlayer(for: "p") === studio.player)
    }

    /// Reopening the same project after closing: live again, nothing held.
    @Test func reopenAfterCloseIsLiveAgain() {
        let model = connectedModel()
        let studio = closedStudio(on: model)
        let fresh = AVPlayer()
        studio.player = fresh
        model.openStudio(studio, projectId: "p")
        #expect(model.studio?.isOpen == true)
        #expect(model.studio?.heldPlayer == nil)
        #expect(model.studioPlayer(for: "p") === fresh)
    }

    /// Another project (a new studio model) replaces the session.
    @Test func anotherProjectReplacesTheSession() {
        let model = connectedModel()
        model.openStudio(FakeStudio(), projectId: "p")
        let second = FakeStudio()
        model.openStudio(second, projectId: "q")
        #expect(model.content == .item(.videoStudio(projectId: "q")))
        #expect(model.studioPlayer(for: "q") === second.player)
        #expect(model.studio(for: "p") == nil)
    }

    /// Sticker images belong to their project only, and stay with a closed
    /// studio (they are the last frame's).
    @Test func stickerImagesFollowTheirProject() throws {
        let model = connectedModel()
        let context = try #require(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let id = UUID()
        model.updateStudioImages([id: image], projectId: "p")
        #expect(model.studio == nil, "no studio: nothing made")
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        model.updateStudioImages([id: image], projectId: "q")
        #expect(model.studio?.images.isEmpty == true)
        model.updateStudioImages([id: image], projectId: "p")
        #expect(model.studio?.images[id] === image)
        model.closeStudio(studio, projectId: "p")
        #expect(model.studio(for: "p")?.images[id] === image)
    }

    /// The Viewer's clip and the studio never hold players at once for the
    /// screen: showing the project lets the held clip go, and the reverse.
    @Test func studioAndViewerClipReleaseEachOther() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        let studio = FakeStudio()
        model.openStudio(studio, projectId: "p")
        #expect(model.video == nil)
        model.closeStudio(studio, projectId: "p")
        model.show(.video(assetId: "v"))
        #expect(model.studio == nil)
    }
}

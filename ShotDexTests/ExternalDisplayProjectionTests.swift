import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import ShotDex

/// FS-26 §4 and §6: what the external screen shows as the user moves
/// through the app — the projection table per screen.
struct ExternalProjectionTests {
    private let x = ExternalProjectionItem.photo(assetId: "X", region: nil)
    private let xZoomed = ExternalProjectionItem.photo(
        assetId: "X", region: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))

    /// AC-21: launch black → X → still X at 2× on grid, Collections,
    /// Settings (none of which report) → black in Hidden → X again.
    @Test func lastShownStaysUntilSomethingElseIsShown() {
        var projection = ExternalProjection()
        #expect(projection.content == .black, "nothing shown since launch")

        projection.show(x)
        projection.show(xZoomed)
        // Grid, Collections, Settings: the viewer closed and nothing
        // reports — but other non-private work must not disturb it either.
        projection.toggleBlank()
        projection.toggleBlank()
        let unrelated = projection
        #expect(unrelated.content == .item(xZoomed), "keeps the zoom region it had")
        #expect(projection.lastShown == xZoomed)

        let hidden = UUID()
        projection.enterPrivateContext(hidden)
        #expect(projection.content == .black)
        projection.leavePrivateContext(hidden)
        #expect(projection.content == .item(xZoomed))
    }

    /// AC-21, last step: nothing is persisted — a new launch is a new value.
    @Test func freshProjectionIsBlack() {
        let relaunched = ExternalProjection()
        #expect(relaunched.content == .black)
        #expect(relaunched.lastShown == nil)
        #expect(!relaunched.isBlank)
    }

    /// AC-15: a Hidden photo viewed while Hidden is open is never kept, so
    /// it does not come back once Hidden closes; X does.
    @Test func hiddenPhotosAreDroppedNotKept() {
        var projection = ExternalProjection()
        projection.show(x)
        let hidden = UUID()
        projection.enterPrivateContext(hidden)
        #expect(projection.content == .black, "black as soon as Hidden opens, before a photo is chosen")
        projection.show(.photo(assetId: "H", region: nil))
        #expect(projection.content == .black)
        projection.leavePrivateContext(hidden)
        #expect(projection.content == .item(x))
        #expect(projection.lastShown == x)
    }

    /// AC-15: the Hidden grid and the viewer over it each hold a context;
    /// the screen stays black until both are gone, in either order.
    @Test func overlappingPrivateContexts() {
        var projection = ExternalProjection()
        projection.show(x)
        let grid = UUID(), viewer = UUID()
        projection.enterPrivateContext(grid)
        projection.enterPrivateContext(viewer)
        projection.leavePrivateContext(grid)
        #expect(projection.content == .black, "viewer still over Hidden")
        projection.leavePrivateContext(viewer)
        #expect(projection.content == .item(x))
        projection.leavePrivateContext(viewer)
        #expect(projection.content == .item(x), "a second release is harmless")
    }

    /// Hidden opened before anything was shown: black, and still black after.
    @Test func hiddenFirstStaysBlackAfter() {
        var projection = ExternalProjection()
        let hidden = UUID()
        projection.enterPrivateContext(hidden)
        projection.show(.photo(assetId: "H", region: nil))
        projection.leavePrivateContext(hidden)
        #expect(projection.content == .black)
    }

    /// AC-5 / AC-11 (model half): Blank wins over everything and toggles.
    @Test func blankWinsAndToggles() {
        var projection = ExternalProjection()
        projection.show(x)
        projection.toggleBlank()
        #expect(projection.content == .black)
        projection.show(.photo(assetId: "Y", region: nil))
        #expect(projection.content == .black, "still blank while browsing")
        projection.toggleBlank()
        #expect(projection.content == .item(.photo(assetId: "Y", region: nil)),
                "un-blanking shows what the device shows now")
        projection.isBlank = true
        #expect(projection.content == .black)
        projection.isBlank = false
        #expect(projection.content == .item(.photo(assetId: "Y", region: nil)))
    }

    /// Blank outlives a private context: leaving Hidden while blanked stays black.
    @Test func blankSurvivesPrivateRelease() {
        var projection = ExternalProjection()
        projection.show(x)
        projection.isBlank = true
        let hidden = UUID()
        projection.enterPrivateContext(hidden)
        projection.leavePrivateContext(hidden)
        #expect(projection.content == .black)
    }

    /// Hiding or deleting the photo on screen takes it off; other ids do not.
    @Test func withdrawDropsOnlyTheShownPhoto() {
        var projection = ExternalProjection()
        projection.show(x)
        projection.withdraw(["Y"])
        #expect(projection.content == .item(x))
        projection.withdraw(["X", "Z"])
        #expect(projection.content == .black)
        #expect(projection.lastShown == nil)

        projection.show(.compare(a: "A", b: "B"))
        projection.withdraw(["B"])
        #expect(projection.content == .black, "either photo of a pair")

        let studio = ExternalProjectionItem.videoStudio(projectId: UUID().uuidString)
        projection.show(studio)
        projection.withdraw(["A"])
        #expect(projection.content == .item(studio), "a project holds no library photo")
    }

    /// Every kind of item a later row reports is projected the same way.
    @Test(arguments: [
        ExternalProjectionItem.photo(assetId: "A", region: nil),
        .video(assetId: "V"),
        .edit(assetId: "E"),
        .compare(a: "A", b: "B"),
        .slideshow(assetId: "S"),
        .videoStudio(projectId: UUID().uuidString),
    ])
    func everyItemKindProjects(_ item: ExternalProjectionItem) {
        var projection = ExternalProjection()
        projection.show(item)
        #expect(projection.content == .item(item))
    }
}

struct ExternalProjectionGeometryTests {
    /// AC-1: a 6000×4000 photo on a 3840×2160 panel is 3240×2160, centred.
    @Test func fitsAC1Photo() {
        let rect = ExternalProjectionGeometry.fit(CGSize(width: 6000, height: 4000),
                                                  in: CGRect(x: 0, y: 0, width: 3840, height: 2160))
        #expect(rect == CGRect(x: 300, y: 0, width: 3240, height: 2160))
    }

    /// Portrait photo on 16:9, and a 21:9 panel: fit, never fill.
    @Test func fitsPortraitAndUltrawide() {
        let portrait = ExternalProjectionGeometry.fit(CGSize(width: 4000, height: 6000),
                                                      in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(portrait == CGRect(x: 600, y: 0, width: 720, height: 1080))
        let wide = ExternalProjectionGeometry.fit(CGSize(width: 1600, height: 900),
                                                  in: CGRect(x: 0, y: 0, width: 3440, height: 1440))
        #expect(wide.height == 1440)
        #expect(abs(wide.width - 2560) < 0.001)
        #expect(abs(wide.minX - 440) < 0.001)
    }

    @Test func degenerateSizesAreZero() {
        #expect(ExternalProjectionGeometry.fit(.zero, in: CGRect(x: 0, y: 0, width: 10, height: 10)) == .zero)
        #expect(ExternalProjectionGeometry.fit(CGSize(width: 100, height: 0),
                                               in: CGRect(x: 0, y: 0, width: 10, height: 10)) == .zero)
        #expect(ExternalProjectionGeometry.fit(CGSize(width: 3, height: 2), in: .zero) == .zero)
        #expect(ExternalProjectionGeometry.fit(CGSize(width: 3, height: 2),
                                               in: CGRect(x: 0, y: 0, width: 10, height: 0)) == .zero)
        #expect(ExternalProjectionGeometry.decodeSize(for: CGSize(width: 6000, height: 4000),
                                                      displayPixels: .zero) == .zero)
    }

    /// The fit is centred in the bounds given, wherever they sit (a safe
    /// area inset), and scales a small photo up to fill its fit.
    @Test func fitHonoursOriginAndUpscales() {
        let rect = ExternalProjectionGeometry.fit(CGSize(width: 1200, height: 800),
                                                  in: CGRect(x: 100, y: 50, width: 3840, height: 2160))
        #expect(rect == CGRect(x: 400, y: 50, width: 3240, height: 2160))
        let same = ExternalProjectionGeometry.fit(CGSize(width: 16, height: 9),
                                                  in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        #expect(same == CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }

    /// FS-26 §7: decode at the fitted display size, never above the photo.
    @Test func decodeSizeIsCappedByThePhoto() {
        let display = CGSize(width: 3840, height: 2160)
        #expect(ExternalProjectionGeometry.decodeSize(for: CGSize(width: 6000, height: 4000),
                                                      displayPixels: display)
                == CGSize(width: 3240, height: 2160))
        #expect(ExternalProjectionGeometry.decodeSize(for: CGSize(width: 1200, height: 800),
                                                      displayPixels: display)
                == CGSize(width: 1200, height: 800))
        // Fractional fits round to whole pixels.
        #expect(ExternalProjectionGeometry.decodeSize(for: CGSize(width: 5000, height: 3333),
                                                      displayPixels: CGSize(width: 1920, height: 1080))
                == CGSize(width: 1620, height: 1080))
        // A photo exactly the fitted size decodes at that size.
        #expect(ExternalProjectionGeometry.decodeSize(for: CGSize(width: 3240, height: 2160),
                                                      displayPixels: display)
                == CGSize(width: 3240, height: 2160))
    }
}

/// The app-side model: connection, leases, Stage Manager routing.
@MainActor
struct ExternalDisplayModelTests {
    private let display = ExternalDisplayModel.Display(bounds: CGSize(width: 1920, height: 1080),
                                                       pixelSize: CGSize(width: 3840, height: 2160))

    /// AC-11: blank, unplug, re-plug → still blank; the photo is still the
    /// one shown before. AC-13 (model half): the background disconnect and
    /// the reconnect on return bring back the same content.
    @Test func blankAndContentSurviveUnplug() {
        let model = ExternalDisplayModel()
        model.displayConnected(display, session: "S")
        model.show(.photo(assetId: "X", region: nil))
        model.isBlank = true
        model.displayDisconnected(session: "S")
        #expect(!model.isProjecting)
        model.displayConnected(display, session: "S")
        #expect(model.isProjecting)
        #expect(model.content == .black)
        model.toggleBlank()
        #expect(model.content == .item(.photo(assetId: "X", region: nil)))
    }

    /// AC-13: ShotDex to the background disconnects the scene; back in
    /// front it reconnects with the same photo, no blank involved.
    @Test func contentSurvivesBackgroundRoundTrip() {
        let model = ExternalDisplayModel()
        model.displayConnected(display, session: "S")
        model.show(.photo(assetId: "X", region: nil))
        model.displayDisconnected(session: "S")
        model.displayConnected(display, session: "S2")
        #expect(model.content == .item(.photo(assetId: "X", region: nil)))
    }

    /// AC-11: Blank pressed while unplugged is still on when plugged in.
    @Test func blankSetWhileDisconnectedHolds() {
        let model = ExternalDisplayModel()
        model.show(.photo(assetId: "X", region: nil))
        model.isBlank = true
        model.displayConnected(display, session: "S")
        #expect(model.content == .black)
    }

    /// A size update replaces the display; unplugging one of two displays
    /// leaves the other projecting.
    @Test func displaysAreTrackedPerSession() {
        let model = ExternalDisplayModel()
        let hd = ExternalDisplayModel.Display(bounds: CGSize(width: 1920, height: 1080),
                                              pixelSize: CGSize(width: 1920, height: 1080))
        model.displayConnected(display, session: "S")
        model.displayConnected(hd, session: "S")
        #expect(model.display == hd)
        model.displayConnected(display, session: "T")
        model.displayDisconnected(session: "T")
        #expect(model.isProjecting)
        #expect(model.display == hd)
        model.displayDisconnected(session: "S")
        #expect(!model.isProjecting)
        #expect(model.display == nil)
    }

    /// The newest display leaving falls back to the one still connected;
    /// each scene reads its own display.
    @Test func newestDisconnectFallsBackToTheOther() {
        let model = ExternalDisplayModel()
        let hd = ExternalDisplayModel.Display(bounds: CGSize(width: 1920, height: 1080),
                                              pixelSize: CGSize(width: 1920, height: 1080))
        model.displayConnected(display, session: "S")
        model.displayConnected(hd, session: "T")
        #expect(model.display == hd)
        #expect(model.display(for: "S") == display)
        model.displayDisconnected(session: "T")
        #expect(model.display == display)
        #expect(model.display(for: "T") == nil)
    }

    /// Hide / delete from any surface goes through `withdraw`.
    @Test func withdrawThroughTheModel() {
        let model = ExternalDisplayModel()
        model.show(.photo(assetId: "X", region: nil))
        model.withdraw(["X"])
        #expect(model.content == .black)
    }

    /// AC-21: a relaunch is a new model, black whatever the last one showed.
    @Test func newModelAfterAnotherShowedIsBlack() {
        let first = ExternalDisplayModel()
        first.show(.photo(assetId: "X", region: nil))
        let relaunched = ExternalDisplayModel()
        #expect(relaunched.content == .black)
    }

    /// Reports while no display is connected still count: plugging in later
    /// shows the photo open now (AC-1 when the viewer opened first).
    @Test func reportsWithoutDisplayAreKept() {
        let model = ExternalDisplayModel()
        model.show(.photo(assetId: "X", region: nil))
        model.displayConnected(display, session: "S")
        #expect(model.content == .item(.photo(assetId: "X", region: nil)))
        #expect(model.display?.pixelSize == CGSize(width: 3840, height: 2160))
    }

    /// AC-15 through the lease the Hidden screen and its viewer hold.
    @Test func leaseHoldsBlackUntilEnded() {
        let model = ExternalDisplayModel()
        model.show(.photo(assetId: "X", region: nil))
        let lease = model.privateContextLease()
        #expect(model.content == .item(.photo(assetId: "X", region: nil)), "a lease does nothing until begun")
        lease.begin()
        lease.begin()
        #expect(model.content == .black)
        model.show(.photo(assetId: "H", region: nil))
        lease.end()
        #expect(model.content == .item(.photo(assetId: "X", region: nil)))
        lease.end()
        #expect(model.projection.privateContexts.isEmpty)
    }

    /// AC-15: the Hidden grid's lease and its viewer's, released in either order.
    @Test(arguments: [true, false])
    func twoLeasesHoldBlackTogether(gridFirst: Bool) {
        let model = ExternalDisplayModel()
        model.show(.photo(assetId: "X", region: nil))
        let grid = model.privateContextLease(), viewer = model.privateContextLease()
        grid.begin()
        viewer.begin()
        (gridFirst ? grid : viewer).end()
        #expect(model.content == .black)
        (gridFirst ? viewer : grid).end()
        #expect(model.content == .item(.photo(assetId: "X", region: nil)))
    }

    /// A lease that outlives its model does nothing and does not crash.
    @Test func leaseOutlivingModel() {
        var model: ExternalDisplayModel? = ExternalDisplayModel()
        let lease = model!.privateContextLease()
        model = nil
        lease.begin()
        lease.end()
    }

    /// A screen that goes away without `onDisappear` still releases.
    @Test func releasedLeaseEndsItself() async {
        let model = ExternalDisplayModel()
        model.show(.photo(assetId: "X", region: nil))
        var lease: ExternalPrivacyLease? = model.privateContextLease()
        lease?.begin()
        #expect(model.content == .black)
        lease = nil
        // The release hops to the main actor; give it ample turns.
        for _ in 0..<1000 where model.projection.isInPrivateContext {
            await Task.yield()
        }
        #expect(model.content == .item(.photo(assetId: "X", region: nil)))
    }

    /// AC-12: only the non-interactive external role is projected onto;
    /// a Stage Manager Extend window is an ordinary application scene.
    @Test func onlyTheNonInteractiveExternalRoleProjects() {
        #expect(ExternalDisplaySceneRouting.projects(onto: .windowExternalDisplayNonInteractive))
        #expect(!ExternalDisplaySceneRouting.projects(onto: .windowApplication))
    }

    /// The app delegate hands the external role its own scene delegate and
    /// leaves every other role to SwiftUI.
    @Test func appDelegateConfiguresOnlyTheExternalRole() {
        let delegate = ShotDexAppDelegate()
        let external: AnyClass? = delegate.sceneDelegateClass(for: .windowExternalDisplayNonInteractive)
        #expect(external.map(ObjectIdentifier.init) == ObjectIdentifier(ExternalDisplaySceneDelegate.self))
        #expect(delegate.sceneDelegateClass(for: .windowApplication) == nil)
    }
}

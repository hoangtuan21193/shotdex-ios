import AVFoundation
import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import ShotDex

/// FS-26 §4 Viewer row, AC-3: Match iPad Zoom — the Viewer's visible part of
/// the photo, and where the external screen draws it.
struct ExternalZoomMappingTests {
    /// The AC-1 photo, 3:2, in a Viewer stage of the same shape (no bars).
    private let photo = CGSize(width: 6000, height: 4000)
    private let stage = CGSize(width: 1200, height: 800)
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func region(zoom: CGFloat, offset: CGPoint, image: CGSize? = nil, viewport: CGSize? = nil) -> CGRect? {
        ExternalZoomMapping.visibleRegion(imageSize: image ?? photo, viewport: viewport ?? stage,
                                          zoomScale: zoom, contentOffset: offset)
    }

    private func expectClose(_ a: CGRect?, _ b: CGRect, within e: CGFloat = 0.0005,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        guard let a else { Issue.record("no region", sourceLocation: sourceLocation); return }
        #expect(abs(a.minX - b.minX) < e && abs(a.minY - b.minY) < e
                && abs(a.width - b.width) < e && abs(a.height - b.height) < e,
                "\(a) ≠ \(b)", sourceLocation: sourceLocation)
    }

    /// AC-3: 3× into the top-left corner, then panned right by one screen.
    @Test func threeTimesTopLeftThenPanRight() {
        expectClose(region(zoom: 3, offset: .zero), CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3))
        expectClose(region(zoom: 3, offset: CGPoint(x: 1200, y: 0)),
                    CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1.0 / 3))
    }

    /// At Fit (and inside the scroll view's 1 % tolerance) the whole photo.
    @Test(arguments: [1.0, 1.005, 1.01])
    func fitIsTheWholePhoto(zoom: CGFloat) {
        #expect(region(zoom: zoom, offset: .zero) == nil)
    }

    /// The letterbox is not part of the photo: a 3:2 photo in a square stage
    /// has bars top and bottom; zoomed into the top, only the photo counts.
    @Test func letterboxIsCutAway() {
        let square = CGSize(width: 1000, height: 1000)
        // Photo 1000×666.7 at y 166.7; 3× from the top-left sees y 0…333.3.
        expectClose(region(zoom: 3, offset: .zero, viewport: square),
                    CGRect(x: 0, y: 0, width: 1.0 / 3, height: 0.25))
    }

    /// Zoomed into the bars only: nothing of the photo, so the whole photo.
    @Test func onlyBarsVisibleIsWhole() {
        let square = CGSize(width: 1000, height: 1000)
        #expect(region(zoom: 10, offset: .zero, viewport: square) == nil)
    }

    @Test func degenerateInputsAreWhole() {
        #expect(region(zoom: 3, offset: .zero, image: .zero) == nil)
        #expect(region(zoom: 3, offset: .zero, viewport: .zero) == nil)
    }

    /// No region: the photo fitted, as AC-1 (3:2 in 16:9 → 1620×1080 at 150).
    @Test func wholePhotoPlacementIsTheFit() {
        let placement = ExternalZoomMapping.placement(photoSize: photo, region: nil, in: screen)
        #expect(placement.clip == CGRect(x: 150, y: 0, width: 1620, height: 1080))
        #expect(placement.imageFrame == placement.clip)
    }

    /// The 3× top-left region fills the same 1620×1080 (same 3:2 shape) and
    /// the whole photo is scaled 3× behind it, anchored at the clip.
    @Test func zoomedPlacement() {
        let third = CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3)
        let placement = ExternalZoomMapping.placement(photoSize: photo, region: third, in: screen)
        #expect(abs(placement.clip.minX - 150) < 0.01 && abs(placement.clip.width - 1620) < 0.01)
        #expect(abs(placement.imageFrame.width - 4860) < 0.01)
        #expect(abs(placement.imageFrame.minX - 150) < 0.01 && abs(placement.imageFrame.minY) < 0.01)
    }

    /// AC-3's tolerance end to end: what the iPad shows is what the external
    /// screen shows, within 1 % of the photo's width, for regions of any
    /// shape (a wide one gets black above and below, "thừa → đen").
    @Test(arguments: [
        (CGFloat(3), CGPoint(x: 0, y: 0), CGSize(width: 1200, height: 800)),
        (CGFloat(3), CGPoint(x: 1200, y: 0), CGSize(width: 1200, height: 800)),
        (CGFloat(2.2), CGPoint(x: 500, y: 300), CGSize(width: 968, height: 645)),
        (CGFloat(4), CGPoint(x: 2000, y: 100), CGSize(width: 1376, height: 1032)),
        (CGFloat(1.5), CGPoint(x: 0, y: 200), CGSize(width: 1032, height: 1376)),
    ])
    func externalShowsWhatTheIPadShows(zoom: CGFloat, offset: CGPoint, viewport: CGSize) throws {
        let seen = try #require(region(zoom: zoom, offset: offset, viewport: viewport))
        let placement = ExternalZoomMapping.placement(photoSize: photo, region: seen, in: screen)
        // Back from the screen to the photo: the part under the clip.
        let shown = CGRect(x: (placement.clip.minX - placement.imageFrame.minX) / placement.imageFrame.width,
                           y: (placement.clip.minY - placement.imageFrame.minY) / placement.imageFrame.height,
                           width: placement.clip.width / placement.imageFrame.width,
                           height: placement.clip.height / placement.imageFrame.height)
        expectClose(shown, seen, within: 0.01)
        // Fitted inside the screen, never cropped by it.
        #expect(screen.insetBy(dx: -0.01, dy: -0.01).contains(placement.clip))
    }

    /// AC-3: off → the whole photo whatever the iPad's zoom; on again → the
    /// same region, because the model kept it.
    @Test func matchZoomOffShowsWholeOnAgainSameRegion() {
        let third = CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3)
        var projection = ExternalProjection()
        projection.show(.photo(assetId: "X", region: third))
        guard case .item(.photo(_, let kept)) = projection.content else { Issue.record("no photo"); return }
        #expect(ExternalZoomMapping.drawnRegion(kept, matchesZoom: false) == nil)
        #expect(ExternalZoomMapping.drawnRegion(kept, matchesZoom: true) == third)
    }

    /// The scroll view's rubber band past an edge: only the photo counts.
    @Test func overscrollIsClippedToThePhoto() {
        expectClose(region(zoom: 3, offset: CGPoint(x: -100, y: -50)),
                    CGRect(x: 0, y: 0, width: (400 - 33.333) / 1200, height: (266.667 - 16.667) / 800), within: 0.001)
    }

    @Test func degenerateAndNearlyWholePlacement() {
        let zero = ExternalZoomMapping.placement(photoSize: photo, region: CGRect(x: 0.5, y: 0.5, width: 0, height: 0.2), in: screen)
        #expect(zero == .init(clip: .zero, imageFrame: .zero))
        let near = ExternalZoomMapping.placement(photoSize: photo, region: CGRect(x: 0, y: 0, width: 0.996, height: 0.997), in: screen)
        #expect(near.clip == CGRect(x: 150, y: 0, width: 1620, height: 1080) && near.imageFrame == near.clip)
    }

    @Test func sharpenIsCappedAtTheRegionsOwnPixels() throws {
        let target = try #require(ExternalZoomMapping.sharpenTarget(
            photoPixels: photo, region: CGRect(x: 0, y: 0, width: 0.05, height: 0.05),
            displayPixels: CGSize(width: 3840, height: 2160), decodedPixels: CGSize(width: 100, height: 67)))
        #expect(target == CGSize(width: 300, height: 200), "the region's own 300×200, not upscaled")
        #expect(ExternalZoomMapping.sharpenTarget(photoPixels: photo, region: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                                                  displayPixels: CGSize(width: 3840, height: 2160), decodedPixels: .zero) == nil)
    }

    @Test func pillarboxIsCutAway() {
        // A 2:3 photo in a 1200×800 stage: 533.3 wide at x 333.3.
        expectClose(region(zoom: 3, offset: .zero, image: CGSize(width: 4000, height: 6000)),
                    CGRect(x: 0, y: 0, width: (400 - 333.333) / 533.333, height: 1.0 / 3), within: 0.001)
    }

    @Test func bottomRightPanReachesTheEdge() {
        expectClose(region(zoom: 3, offset: CGPoint(x: 2400, y: 1600)),
                    CGRect(x: 2.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3))
    }

    /// Any region fills the screen on its limiting axis, centred.
    @Test func placementFillsItsLimitingAxisAndIsCentred() {
        for r in [CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.3),
                  CGRect(x: 0.4, y: 0.0, width: 0.1, height: 0.9),
                  CGRect(x: 0.0, y: 0.4, width: 0.9, height: 0.1)] {
            let p = ExternalZoomMapping.placement(photoSize: photo, region: r, in: screen)
            #expect(abs(p.clip.width - screen.width) < 0.01 || abs(p.clip.height - screen.height) < 0.01, "\(r): \(p.clip)")
            #expect(abs(p.clip.midX - screen.midX) < 0.01 && abs(p.clip.midY - screen.midY) < 0.01, "centred, \(r)")
        }
    }

    @Test(arguments: [(0.994, false), (0.995, true), (1.0, true)])
    func wholeThresholdIsHalfAPercent(side: Double, whole: Bool) {
        #expect(ExternalZoomMapping.isWhole(CGRect(x: 0, y: 0, width: side, height: side)) == whole)
    }

    @Test func sharpenBoundaryIsNinetyPercent() {
        let third = CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3)  // wants 2000 across
        let k4 = CGSize(width: 3840, height: 2160)
        #expect(ExternalZoomMapping.sharpenTarget(photoPixels: photo, region: third, displayPixels: k4,
                                                  decodedPixels: CGSize(width: 5400, height: 3600)) == nil, "1800 = 90 %")
        #expect(ExternalZoomMapping.sharpenTarget(photoPixels: photo, region: third, displayPixels: k4,
                                                  decodedPixels: CGSize(width: 5340, height: 3560)) != nil, "1780 < 90 %")
    }

    @Test func regionOutsideThePhotoIsClamped() {
        let clamped = ExternalZoomMapping.clamped(CGRect(x: 0.8, y: -0.1, width: 0.4, height: 0.5))
        expectClose(clamped, CGRect(x: 0.8, y: 0, width: 0.2, height: 0.4))
        #expect(ExternalZoomMapping.clamped(CGRect(x: 2, y: 2, width: 1, height: 1)) == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// Sharpen on release (FS-26 §9): the AC-1 decode (3240×2160 on 4K) has
    /// 1080 px across a third of the photo, the screen wants 2000 → decode
    /// the third at 2000×1333 (its own pixels, not upscaled).
    @Test func sharpenAThirdOnA4KScreen() throws {
        let target = try #require(ExternalZoomMapping.sharpenTarget(
            photoPixels: photo, region: CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3),
            displayPixels: CGSize(width: 3840, height: 2160), decodedPixels: CGSize(width: 3240, height: 2160)))
        #expect(target == CGSize(width: 2000, height: 1333))
    }

    @Test func noSharpenWhenTheDecodeIsEnough() {
        // A small photo decoded whole at its own size has every pixel there is.
        #expect(ExternalZoomMapping.sharpenTarget(
            photoPixels: CGSize(width: 1600, height: 1067), region: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            displayPixels: CGSize(width: 3840, height: 2160), decodedPixels: CGSize(width: 1600, height: 1067)) == nil)
        // The whole photo needs no crop.
        #expect(ExternalZoomMapping.sharpenTarget(
            photoPixels: photo, region: CGRect(x: 0, y: 0, width: 1, height: 1),
            displayPixels: CGSize(width: 3840, height: 2160), decodedPixels: CGSize(width: 3240, height: 2160)) == nil)
    }
}

/// FS-26 §4 Show Info, AC-4.
struct ExternalInfoLineTests {
    @Test func fullLine() {
        let line = ExternalInfoLine.text(camera: "Sony A7 IV", lens: "FE 35mm F1.4 GM", shutter: "1/250",
                                         aperture: 2.8, iso: 400, filename: "DSC04211.ARW")
        #expect(line == "Sony A7 IV · FE 35mm F1.4 GM · 1/250 s · f/2.8 · ISO 400")
    }

    @Test func onlyThePartsThePhotoHas() {
        #expect(ExternalInfoLine.text(camera: "iPhone 17 Pro", lens: nil, shutter: "1/60s",
                                      aperture: 8, iso: nil, filename: "IMG_0001.HEIC") == "iPhone 17 Pro · 1/60 s · f/8")
    }

    /// No EXIF → only the file name.
    @Test func noExifIsTheFileName() {
        #expect(ExternalInfoLine.text(camera: nil, lens: "  ", shutter: nil, aperture: 0, iso: 0,
                                      filename: "scan-042.tif") == "scan-042.tif")
    }

    /// Not the locale's comma: f/2.8 on every device; f/0.95 keeps both.
    @Test(arguments: [(2.8, "f/2.8"), (8.0, "f/8"), (0.95, "f/0.95"), (11.0, "f/11")])
    func apertureFormatting(value: Double, expected: String) {
        #expect(ExternalInfoLine.text(camera: nil, lens: nil, shutter: nil, aperture: value, iso: nil, filename: "f") == expected)
    }

    @Test func partsAreTrimmedAndTheFileNameOnlyWithoutExif() {
        #expect(ExternalInfoLine.text(camera: "  Leica Q3\n", lens: "", shutter: "", aperture: nil, iso: 100,
                                      filename: "n.jpg") == "Leica Q3 · ISO 100")
    }

    @Test func nothingAtAllIsNoLine() {
        #expect(ExternalInfoLine.text(camera: nil, lens: nil, shutter: nil, aperture: nil, iso: nil, filename: nil) == nil)
    }
}

/// Fast paging (28d review): only the photo paging stops on goes out.
struct ExternalPagingPaceTests {
    @Test func oneSwipeGoesOutAtOnce() {
        var pace = ExternalPagingPace()
        #expect(pace.delay(forChangeAt: 10) == 0)
        #expect(pace.delay(forChangeAt: 12) == 0, "a second swipe after a pause is not fast paging")
    }

    @Test func flickingWaitsForTheStop() {
        var pace = ExternalPagingPace(quiet: 0.6, settle: 0.4)
        #expect(pace.delay(forChangeAt: 10) == 0)
        #expect(pace.delay(forChangeAt: 10.2) == 0.4)
        #expect(pace.delay(forChangeAt: 10.5) == 0.4)
        #expect(pace.delay(forChangeAt: 11.2) == 0, "0.7 s after the last change")
    }

    /// Every change counts as the last one, delayed or not: a steady flick
    /// stays delayed the whole way.
    @Test func steadyFlickStaysDelayed() {
        var pace = ExternalPagingPace()
        #expect(pace.delay(forChangeAt: 10) == 0)
        for t in stride(from: 10.5, through: 13.0, by: 0.5) {
            #expect(pace.delay(forChangeAt: t) == 0.4, "change at \(t)")
        }
    }

    @Test func gapOfExactlyQuietIsNotFast() {
        var pace = ExternalPagingPace(quiet: 0.5, settle: 1.25)
        _ = pace.delay(forChangeAt: 1)
        #expect(pace.delay(forChangeAt: 1.5) == 0)
        #expect(pace.delay(forChangeAt: 1.9) == 1.25)
    }
}

/// The model's side of paging and zoom reports. A 10 ms settle and
/// `waitForPendingPage` instead of a real-clock sleep.
@MainActor
struct ExternalDisplayPagingTests {
    private let x = ExternalProjectionItem.photo(assetId: "X", region: nil)
    private let y = ExternalProjectionItem.photo(assetId: "Y", region: nil)
    private let z = ExternalProjectionItem.photo(assetId: "Z", region: nil)
    private let half = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)

    private func model() -> ExternalDisplayModel {
        ExternalDisplayModel(pagingPace: ExternalPagingPace(quiet: 0.6, settle: 0.01))
    }

    @Test func fastPagingShowsOnlyWherePagingStops() async {
        let model = model()
        model.showPage(x, now: 100)
        #expect(model.content == .item(x))
        model.showPage(y, now: 100.2)
        model.showPage(z, now: 100.3)
        #expect(model.content == .item(x), "Y and Z are flicked past, not shown")
        await model.waitForPendingPage()
        #expect(model.content == .item(z))
    }

    @Test func swipeAfterAPauseIsImmediate() {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 105)
        #expect(model.content == .item(y))
    }

    /// A zoom on the page still waiting goes out with it, at its region.
    @Test func regionWhilePendingRidesWithThePage() async {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 100.1)
        let yZoomed = ExternalProjectionItem.photo(assetId: "Y", region: half)
        model.showRegion(yZoomed)
        #expect(model.content == .item(x))
        await model.waitForPendingPage()
        #expect(model.content == .item(yZoomed))
    }

    /// A late report from the page being left does not replace the page
    /// paging stopped on.
    @Test func staleRegionForTheLeftPageIsIgnored() async {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 100.1)
        model.showRegion(.photo(assetId: "X", region: half))
        await model.waitForPendingPage()
        #expect(model.content == .item(y))
    }

    @Test func regionWithNothingPendingGoesOutAtOnce() async {
        let model = model()
        model.showPage(x, now: 100)
        let zoomed = ExternalProjectionItem.photo(assetId: "X", region: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3))
        model.showRegion(zoomed)
        #expect(model.content == .item(zoomed))
        // And after a page went out: at once as well.
        model.showPage(y, now: 100.1)
        await model.waitForPendingPage()
        let yZoomed = ExternalProjectionItem.photo(assetId: "Y", region: half)
        model.showRegion(yZoomed)
        #expect(model.content == .item(yZoomed))
    }

    /// A page after a pause goes out at once and drops one still waiting.
    @Test func immediatePageDropsAStalePendingOne() async {
        let model = ExternalDisplayModel(pagingPace: ExternalPagingPace(quiet: 0.6, settle: 5))
        model.showPage(x, now: 100)
        model.showPage(y, now: 100.1)
        model.showPage(z, now: 101)
        #expect(model.content == .item(z))
        await model.waitForPendingPage()
        #expect(model.content == .item(z), "Y never goes out")
    }

    /// A late zoom report from the page just left never replaces the photo
    /// out now.
    @Test func lateRegionForTheLeftPageIsIgnored() {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 105)
        model.showRegion(.photo(assetId: "X", region: half))
        #expect(model.content == .item(y))
    }

    @Test func directShowCancelsThePendingPage() async {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 100.1)
        model.show(z)
        await model.waitForPendingPage()
        #expect(model.content == .item(z))
    }

    /// A page waiting to go out that is hidden or deleted never goes out.
    @Test func withdrawnPendingPageNeverShows() async {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 100.1)
        model.withdraw(["Y"])
        await model.waitForPendingPage()
        #expect(model.content == .item(x))
        model.showPage(z, now: 100.2)
        await model.waitForPendingPage()
        #expect(model.content == .item(z), "paging goes on after a withdraw")
    }

    @Test func withdrawingAnotherPhotoKeepsThePendingPage() async {
        let model = model()
        model.showPage(x, now: 100)
        model.showPage(y, now: 100.1)
        model.withdraw(["Q"])
        await model.waitForPendingPage()
        #expect(model.content == .item(y))
    }
}

/// FS-26 §5: one menu list for every device (AC-16 builds the phone's
/// submenu from it), every item once, in the board's order.
struct ExternalDisplayMenuItemTests {
    @Test func sectionsHoldEveryItemOnceInBoardOrder() {
        let flat = ExternalDisplayMenuItem.sections.flatMap { $0 }
        #expect(flat == [.showInfo, .matchZoom, .startSlideshow, .blankDisplay])
        #expect(Set(flat.map { "\($0)" }).count == ExternalDisplayMenuItem.allCases.count)
        #expect(ExternalDisplayMenuItem.sections.count == 2, "one divider, between the view and the actions")
    }

    /// AC-16: iterating the one source, every device gets every row — the
    /// phone's submenu is not a hand-written second list (the
    /// phone-has-every-iPad-feature rule) — and only the zoom row's device
    /// word differs.
    @Test func everyDeviceGetsEveryRowFromTheOneList() {
        for item in ExternalDisplayMenuItem.allCases {
            #expect(ExternalDisplayMenuItem.sections.flatMap { $0 }.filter { $0 == item }.count == 1)
            let iPad = item.title(on: .iPad)
            let iPhone = item.title(on: .iPhone)
            #expect(!iPad.isEmpty && !iPhone.isEmpty)
            if item == .matchZoom {
                #expect(iPad == "Match iPad Zoom")
                #expect(iPhone == "Match iPhone Zoom")
            } else {
                #expect(iPad == iPhone, "\(item): only the zoom row names the device")
            }
        }
        #expect(ExternalDisplayMenuItem.allCases.map { $0.title(on: .iPhone) }
                == ["Show Info", "Match iPhone Zoom", "Start Slideshow", "Blank Display"])
    }

    /// AC-16, §7: one setting per toggle whatever the device — Match iPad
    /// Zoom and Match iPhone Zoom are one key; Blank Display is never saved.
    @Test func oneSettingKeyPerToggle() {
        #expect(ExternalDisplayMenuItem.matchZoom.settingsKey == SettingsKeys.externalDisplayMatchesZoom)
        #expect(ExternalDisplayMenuItem.showInfo.settingsKey == SettingsKeys.externalDisplayShowsInfo)
        #expect(ExternalDisplayMenuItem.blankDisplay.settingsKey == nil, "session state (AC-11)")
        #expect(ExternalDisplayMenuItem.startSlideshow.settingsKey == nil)
        let keys = ExternalDisplayMenuItem.allCases.compactMap(\.settingsKey)
        #expect(Set(keys).count == keys.count)
    }

    /// §5: the toolbar button in the iPad frame, ⋯ › External Display on a
    /// cover (iPhone, Duo, an iPad viewer outside the frame); neither with
    /// no display or in Hidden.
    @Test(arguments: [
        (true, false, true, ExternalDisplayMenuPlacement.toolbarButton),
        (true, false, false, .moreSubmenu),
        (false, false, true, .none),
        (false, false, false, .none),
        (true, true, true, .none),
        (true, true, false, .none),
        (false, true, true, .none),
        (false, true, false, .none),
    ])
    func placement(isProjecting: Bool, isPrivate: Bool, isInFrame: Bool, expected: ExternalDisplayMenuPlacement) {
        #expect(ExternalDisplayMenuPlacement.resolve(isProjecting: isProjecting, isPrivate: isPrivate,
                                                     isInFrame: isInFrame) == expected)
    }
}

/// FS-26 §4 Viewer video row (row 28f): the Viewer's own player plays on the
/// external scene; the device shows the still.
@MainActor
struct ExternalDisplayVideoTests {
    private func connectedModel() -> ExternalDisplayModel {
        let model = ExternalDisplayModel()
        model.displayConnected(.init(bounds: CGSize(width: 1920, height: 1080),
                                     pixelSize: CGSize(width: 1920, height: 1080)), session: "s")
        return model
    }

    @Test func handedPlayerPlaysWhileTheClipIsShown() {
        let model = connectedModel()
        let player = AVPlayer()
        model.show(.video(assetId: "v"))
        model.attachVideo(player, assetId: "v")
        #expect(model.player(for: "v") === player)
        #expect(model.playsVideoExternally("v"))
        #expect(model.player(for: "x") == nil)
    }

    /// The Viewer may hand the player over before paging lets the clip out.
    @Test func playerHandedBeforeTheClipIsShownIsKept() {
        let model = connectedModel()
        let player = AVPlayer()
        model.show(.photo(assetId: "p", region: nil))
        model.attachVideo(player, assetId: "v")
        #expect(model.player(for: "v") == nil, "the photo is on screen")
        model.show(.video(assetId: "v"))
        #expect(model.player(for: "v") === player)
    }

    /// Q2: the Viewer closes and lets go — the screen stays on the clip's
    /// last frame; showing anything else releases it.
    @Test func heldUntilSomethingElseIsShown() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        #expect(model.video != nil, "kept for the last frame")
        model.show(.photo(assetId: "p", region: nil))
        #expect(model.video == nil, "released")
    }

    /// Blank: black on the screen, so the device plays the clip itself.
    @Test func blankHandsTheClipBackToTheDevice() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        model.isBlank = true
        #expect(!model.playsVideoExternally("v"))
        #expect(model.player(for: "v") == nil)
        model.isBlank = false
        #expect(model.playsVideoExternally("v"), "the player was kept through Blank")
    }

    /// AC-15: no player is taken from Hidden.
    @Test func privateContextRefusesThePlayer() {
        let model = connectedModel()
        let lease = model.privateContextLease()
        lease.begin()
        model.attachVideo(AVPlayer(), assetId: "h")
        #expect(model.video == nil)
        lease.end()
    }

    /// A hidden or deleted clip goes, black on the screen.
    @Test func withdrawingTheClipReleasesIt() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        model.withdraw(["v"])
        #expect(model.video == nil)
        #expect(model.content == .black)
    }

    @Test func withdrawingAnotherPhotoKeepsTheClip() {
        let model = connectedModel()
        let player = AVPlayer()
        model.show(.video(assetId: "v"))
        model.attachVideo(player, assetId: "v")
        model.withdraw(["other"])
        #expect(model.player(for: "v") === player)
    }

    /// Opening Hidden lets the held clip's player go; the clip itself is
    /// still what comes back when Hidden closes (its still, until the
    /// Viewer plays it again).
    @Test func openingHiddenReleasesTheHeldPlayer() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        let lease = model.privateContextLease()
        lease.begin()
        model.show(.photo(assetId: "hidden", region: nil))
        #expect(model.video == nil)
        #expect(model.content == .black)
        lease.end()
        #expect(model.content == .item(.video(assetId: "v")))
    }

    @Test func noDisplayNoHandover() {
        let model = ExternalDisplayModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        #expect(model.video == nil)
        #expect(!model.playsVideoExternally("v"))
    }

    /// Unplugged, the player goes; the clip stays what was shown last, and
    /// the Viewer hands a player over again on re-plug.
    @Test func unplugReleasesAndReplugTakesAgain() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        model.attachVideo(AVPlayer(), assetId: "v")
        model.displayDisconnected(session: "s")
        #expect(model.video == nil)
        #expect(model.content == .item(.video(assetId: "v")))
        model.displayConnected(.init(bounds: CGSize(width: 1920, height: 1080),
                                     pixelSize: CGSize(width: 1920, height: 1080)), session: "s")
        let fresh = AVPlayer()
        model.attachVideo(fresh, assetId: "v")
        #expect(model.player(for: "v") === fresh)
    }

    @Test func disconnectingOneOfTwoDisplaysKeepsTheClip() {
        let model = connectedModel()
        model.displayConnected(.init(bounds: CGSize(width: 1920, height: 1080),
                                     pixelSize: CGSize(width: 1920, height: 1080)), session: "t")
        let player = AVPlayer()
        model.show(.video(assetId: "v"))
        model.attachVideo(player, assetId: "v")
        model.displayDisconnected(session: "s")
        #expect(model.player(for: "v") === player, "the other screen still plays it")
        model.displayDisconnected(session: "t")
        #expect(model.video == nil)
    }

    @Test func showingAnotherClipReleasesTheFirst() {
        let model = connectedModel()
        let a = AVPlayer(), b = AVPlayer()
        model.show(.video(assetId: "a"))
        model.attachVideo(a, assetId: "a")
        model.show(.video(assetId: "b"))
        #expect(model.video == nil, "a's player is not kept for b")
        model.attachVideo(b, assetId: "b")
        #expect(model.player(for: "b") === b)
        #expect(model.player(for: "a") == nil)
    }

    @Test func newPlayerForTheSameClipReplacesTheOld() {
        let model = connectedModel()
        let old = AVPlayer(), new = AVPlayer()
        model.show(.video(assetId: "v"))
        model.attachVideo(old, assetId: "v")
        model.show(.video(assetId: "v"))
        #expect(model.player(for: "v") === old, "showing the same clip again keeps its player")
        model.attachVideo(new, assetId: "v")
        #expect(model.player(for: "v") === new)
    }

    @Test func deviceKeepsPlayingWhenNothingWasHandedOver() {
        let model = connectedModel()
        model.show(.video(assetId: "v"))
        #expect(!model.playsVideoExternally("v"), "no player handed over")
        model.attachVideo(AVPlayer(), assetId: "v")
        model.show(.photo(assetId: "p", region: nil))
        #expect(!model.playsVideoExternally("v"), "another item is on screen")
    }
}

/// FS-26 §7: a preview is never taken as the final.
@MainActor
struct ExternalPhotoLoaderSharpnessTests {
    private func image(_ width: CGFloat, _ height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in }
    }

    @Test func displaySizeIsSharp() {
        #expect(ExternalPhotoLoader.isSharp(image(3240, 2160), target: CGSize(width: 3240, height: 2160)))
        #expect(ExternalPhotoLoader.isSharp(image(2970, 1980), target: CGSize(width: 3240, height: 2160)), "≥ 90 %")
    }

    /// An iCloud preview / Optimize Storage proxy at ~1024 px on a 4K screen.
    @Test func proxyIsNotSharp() {
        #expect(!ExternalPhotoLoader.isSharp(image(1024, 683), target: CGSize(width: 3240, height: 2160)))
    }

    /// Sorted axes: a portrait delivery of a landscape target is not "soft".
    @Test func rotationDoesNotSwapTheVerdict() {
        #expect(ExternalPhotoLoader.isSharp(image(2160, 3240), target: CGSize(width: 3240, height: 2160)))
    }
}

import CoreGraphics
import Foundation
import Testing
@testable import ShotDex
@testable import ShotDexKit

/// FS-01.09 AC-12: the alert says which step failed. A preview that could not
/// be built has nothing to save yet, so it must not say "Couldn't Save".
struct PhotoStackModelTests {

    @Test func aPreviewFailureIsNotCalledASaveFailure() {
        #expect(PhotoStackModel.Failure.load("x").title == "Couldn't Load Photos")
    }

    @Test func aSaveFailureSaysSave() {
        #expect(PhotoStackModel.Failure.save("x").title == "Couldn't Save")
    }

    @Test func theReasonIsShownAsIs() {
        #expect(PhotoStackModel.Failure.save("The disk is full.").message == "The disk is full.")
        #expect(PhotoStackModel.Failure.load("Pick at least two photos to combine.").message == "Pick at least two photos to combine.")
    }

    @Test func noAlertIsTitledCombine() {
        for failure in [PhotoStackModel.Failure.load(""), .save("")] {
            #expect(!failure.title.contains("Combine"))
        }
    }

    @MainActor
    @Test func pickingAMethodResetsItsSliders() {
        let dependencies = AppDependencies.preview()
        let model = PhotoStackModel(purpose: .focusStack, assets: [], photoLibrary: dependencies.photoLibrary,
                                    indexPipeline: dependencies.indexPipeline)
        #expect(model.focusOptions == .standard)
        model.focusOptions = FocusStackOptions(method: .weighted, radius: 9, smoothing: 7)
        model.selectFocusMethod(.depthMap)
        #expect(model.focusOptions == .defaults(for: .depthMap))
        model.selectFocusMethod(.weighted)
        #expect(model.focusOptions == .defaults(for: .weighted))
    }

    @MainActor
    @Test func aFocusStackOpensOnWeighted() {
        let dependencies = AppDependencies.preview()
        let model = PhotoStackModel(purpose: .focusStack, assets: [], photoLibrary: dependencies.photoLibrary,
                                    indexPipeline: dependencies.indexPipeline)
        #expect(model.focusOptions == FocusStackOptions(method: .weighted, radius: 4, smoothing: 4))
        #expect(model.mode == .focusStack)
    }

    @MainActor
    @Test func withNoStrokesNewOptionsApplyAtOnce() {
        let dependencies = AppDependencies.preview()
        let model = PhotoStackModel(purpose: .focusStack, assets: [], photoLibrary: dependencies.photoLibrary,
                                    indexPipeline: dependencies.indexPipeline)
        model.requestFocusOptions(FocusStackOptions(method: .weighted, radius: 5, smoothing: 1))
        #expect(model.focusOptions.radius == 5)
        #expect(model.pendingFocusOptions == nil)
    }

    @MainActor
    @Test func retouchStartsOnAutoAndAFramePickTurnsItOff() {
        let dependencies = AppDependencies.preview()
        let model = PhotoStackModel(purpose: .focusStack, assets: [], photoLibrary: dependencies.photoLibrary,
                                    indexPipeline: dependencies.indexPipeline)
        #expect(model.picksFrameAutomatically)
        #expect(!model.canRetouch)   // nothing stacked yet
        model.pickRetouchFrame(3)
        #expect(!model.picksFrameAutomatically && model.retouchFrame == 3)
        model.pickRetouchFrame(nil)
        #expect(model.picksFrameAutomatically)
        #expect(!model.canUndoRetouch)
    }
}

/// A frame of another shape is left out of a stack, not stretched onto the
/// first frame (it smeared a bright sliver down one edge).
struct PhotoStackShapeTests {

    @Test func framesOfTheFirstFramesShapeAreKept() {
        let sizes = [CGSize(width: 4000, height: 3000), CGSize(width: 2000, height: 1500), CGSize(width: 4010, height: 3000)]
        #expect(PhotoStackModel.matchingShape(sizes) == [0, 1, 2])
    }

    @Test func aPortraitAmongLandscapesIsLeftOut() {
        let sizes = [CGSize(width: 4000, height: 3000), CGSize(width: 3000, height: 4000), CGSize(width: 4000, height: 3000)]
        #expect(PhotoStackModel.matchingShape(sizes) == [0, 2])
    }

    @Test func anOddFramePickedFirstDoesNotSetTheShape() {
        let sizes = [CGSize(width: 3000, height: 4000), CGSize(width: 4000, height: 3000), CGSize(width: 4000, height: 3000)]
        #expect(PhotoStackModel.matchingShape(sizes) == [1, 2])
    }

    @Test func aTieGoesToTheEarliestShape() {
        let sizes = [CGSize(width: 3000, height: 4000), CGSize(width: 4000, height: 3000)]
        #expect(PhotoStackModel.matchingShape(sizes) == [0])
    }

    @Test func aCropIsLeftOut() {
        let sizes = [CGSize(width: 4000, height: 3000), CGSize(width: 4000, height: 2250)]
        #expect(PhotoStackModel.matchingShape(sizes) == [0])
    }

    @Test func anEmptyFrameMatchesNothing() {
        let sizes = [CGSize.zero, CGSize(width: 4000, height: 3000), CGSize(width: 2000, height: 1500)]
        #expect(PhotoStackModel.matchingShape(sizes) == [1, 2])
    }
}

/// FS-01.09 §3b: the Frames list — what became of each frame, and a tap that
/// takes one out or puts it back.
@MainActor
struct PhotoStackFramesTests {
    private func model(_ names: [String], run: ServerComposeToolTests.Run) throws -> PhotoStackModel {
        let photos = try run.photos(names, width: 320, height: 200)
        let dependencies = AppDependencies.preview()
        return PhotoStackModel(
            purpose: .stackExposures, photos: photos.map(PhotoEditOrigin.serverFile),
            photoLibrary: dependencies.photoLibrary, indexPipeline: dependencies.indexPipeline,
            serverWorkDirectory: run.directory
        )
    }

    /// AC-17: a used frame goes out and comes back; the preview follows.
    @Test func aFrameIsLeftOutAndPutBack() async throws {
        let run = ServerComposeToolTests.Run()
        defer { try? FileManager.default.removeItem(at: run.directory) }
        let model = try model(["A.JPG", "B.JPG", "C.JPG"], run: run)
        await model.loadFrames()
        #expect(model.frameRows.map(\.status) == [.used, .used, .used])
        #expect(model.usedFrameCount == 3)

        let second = model.frameRows[1].id
        model.toggleFrame(second)
        await model.settle()
        #expect(model.frameRows.map(\.status) == [.used, .leftOut, .used])
        #expect(model.loadedPhotos.map(\.filename) == ["A.JPG", "C.JPG"])
        #expect(model.preview != nil)

        model.toggleFrame(second)
        await model.settle()
        #expect(model.loadedPhotos.count == 3)
    }

    /// AC-18: the last two frames in use stay in.
    @Test func theLastTwoFramesCannotBeLeftOut() async throws {
        let run = ServerComposeToolTests.Run()
        defer { try? FileManager.default.removeItem(at: run.directory) }
        let model = try model(["A.JPG", "B.JPG", "C.JPG"], run: run)
        await model.loadFrames()
        model.toggleFrame(model.frameRows[0].id)
        await model.settle()
        #expect(!model.canToggleFrame(model.frameRows[1].id))
        model.toggleFrame(model.frameRows[1].id)
        #expect(model.loadedPhotos.count == 2)
        #expect(model.canToggleFrame(model.frameRows[0].id))   // putting back is always allowed
    }

    /// AC-16: a frame that did not load is a row of its own, not dropped.
    @Test func aMissingFrameIsARow() async throws {
        let run = ServerComposeToolTests.Run()
        defer { try? FileManager.default.removeItem(at: run.directory) }
        var photos = try run.photos(["A.JPG", "B.JPG"], width: 320, height: 200).map(PhotoEditOrigin.serverFile)
        let gone = RemoteEntry(name: "GONE.JPG", isDirectory: false, size: 1, modified: nil)
        photos.append(.serverFile(FetchedServerPhoto(
            serverId: "S1", folder: "Trip", photo: ServerPhoto(files: [gone]),
            files: [FetchedFile(file: gone, url: run.directory.appendingPathComponent("GONE.JPG"), sha256: "")]
        )))
        let dependencies = AppDependencies.preview()
        let model = PhotoStackModel(purpose: .stackExposures, photos: photos, photoLibrary: dependencies.photoLibrary,
                                    indexPipeline: dependencies.indexPipeline, serverWorkDirectory: run.directory)
        await model.loadFrames()
        #expect(model.frameRows.first { $0.name == "GONE.JPG" }?.status == .missing)
        #expect(model.missingFrameCount == 1)
        #expect(!model.canToggleFrame(model.frameRows.first { $0.name == "GONE.JPG" }!.id))
    }
}

/// AC-23: an HDR row says how far its exposure is from the middle frame's.
struct StackFrameExposureTests {
    @Test func aBracketReadsMinusTwoZeroPlusTwo() {
        let details = [0.25, 1.0, 4.0].map { StackFrameDetail(shutterSeconds: $0, aperture: 11, iso: 100) }
        let reference = StackFrameExposure.reference(details)
        #expect(details.map { StackFrameExposure.text($0, reference: reference) }
            == ["1/4s · f/11 · \u{2212}2 EV", "1s · f/11 · 0 EV", "4s · f/11 · +2 EV"])
    }

    @Test func withoutAReferenceThereIsNoEV() {
        #expect(StackFrameExposure.text(StackFrameDetail(shutterSeconds: 1.0 / 250, aperture: 2.8), reference: nil) == "1/250s · f/2.8")
        #expect(StackFrameExposure.text(StackFrameDetail(name: "X.JPG"), reference: nil) == nil)
    }

    @Test func thirdsOfAStopKeepOneDecimal() {
        #expect(StackFrameExposure.evText(-1.333) == "\u{2212}1.3 EV")
        #expect(StackFrameExposure.evText(0.02) == "0 EV")
    }
}

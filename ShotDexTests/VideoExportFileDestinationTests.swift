import Foundation
import Testing
@testable import ShotDex

/// FS-18.04 §5j: the Mac's Save To › Movies Folder writes a file under a
/// safe name, and a model that may not reach Photos (the demo library)
/// refuses an export with nowhere else to go.
@MainActor
struct VideoExportFileDestinationTests {
    @Test func fileNameDropsPathCharactersAndHiddenDots() {
        #expect(VideoStudioModel.exportFileName("Oct 3, 2026 at 13:10") == "Oct 3, 2026 at 13.10")
        #expect(VideoStudioModel.exportFileName("a/b") == "a-b")
        #expect(VideoStudioModel.exportFileName("..hidden") == "hidden")
        #expect(VideoStudioModel.exportFileName("   ") == "ShotDex Video")
        #expect(VideoStudioModel.exportFileName(String(repeating: "x", count: 300)).count == 120)
    }

    @Test func freeFileNameNeverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = VideoStudioModel.freeFileURL(in: folder, name: "Trip", ext: "mp4")
        #expect(first.lastPathComponent == "Trip.mp4")
        try Data().write(to: first)
        #expect(VideoStudioModel.freeFileURL(in: folder, name: "Trip", ext: "mp4").lastPathComponent == "Trip 2.mp4")
    }

    @Test func noPhotosAndNoFolderRefusesBeforeWriting() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(2))
        model.allowsPhotosExport = false
        model.export()
        #expect(model.exportState == .failed(VideoStudioCopy.cantSaveToPhotos))
    }

    @Test func folderIsForOneExportOnly() {
        let model = VideoStudioModelFixture.model(clips: VideoStudioModelFixture.photoClips(2))
        model.allowsPhotosExport = false
        model.exportFileDestination = FileManager.default.temporaryDirectory
        model.export()
        model.cancelExport()
        #expect(model.exportFileDestination == nil)
    }
}

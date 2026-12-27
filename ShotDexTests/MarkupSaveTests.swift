import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Photos
import ShotDexKit
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import ShotDex

/// FS-05.05 — what Markup leaves in Photos, and what the viewer then shows.
///
/// Against the simulator's own photo library, like `ResizeShownPictureTests`:
/// what PhotoKit hands back after a save is the whole question. Each test
/// leaves one or two 40×20 pictures.
@MainActor
@Suite(.serialized) struct MarkupSaveTests {
    private static let taken = Date(timeIntervalSince1970: 1_600_000_000)

    /// A photo in Photos in four corner colours, dated and placed; with
    /// `edit`, its picture turned half round as the edit of that app.
    private static func makePhoto(edit identifier: String? = nil, data: Data? = nil, original bytes: Data? = nil,
                                  raw: URL? = nil) async throws -> PHAsset {
        try #require(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, "no photo access on this simulator")
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("IMG_MARKUP.jpg"), edited = folder.appendingPathComponent("edited.jpg")
        try PhotoTurnsTests.write(.jpeg, to: original)
        try bytes?.write(to: original)
        try PhotoTurnsTests.write(.jpeg, to: edited, picture: QuarterTurn.image(PhotoTurnsTests.picture(), turns: 2))
        var id: String?, failure: Error?
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, fileURL: original, options: nil)
            if let raw { creation.addResource(with: .alternatePhoto, fileURL: raw, options: nil) }
            creation.creationDate = taken
            creation.location = CLLocation(latitude: 35.6, longitude: 139.7)
            guard let placeholder = creation.placeholderForCreatedAsset else { return }
            id = placeholder.localIdentifier
            guard let identifier else { return }
            let output = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
            do {
                try FileManager.default.copyItem(at: edited, to: output.renderedContentURL(for: .jpeg))
                output.adjustmentData = PHAdjustmentData(formatIdentifier: identifier, formatVersion: PhotoEditRecipe.formatVersion,
                                                         data: data ?? Data("theirs".utf8))
                creation.contentEditingOutput = output
            } catch { failure = error }
        }
        if let failure { throw failure }
        return try asset(try #require(id))
    }

    private static func asset(_ id: String) throws -> PHAsset {
        try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
    }

    /// The photo as Photos shows it now.
    private static func shown(_ id: String) async throws -> CGImage {
        let asset = try asset(id), options = PHImageRequestOptions()
        options.version = .current
        options.deliveryMode = .highQualityFormat
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).img")
        defer { try? FileManager.default.removeItem(at: url) }
        try #require(data).write(to: url)
        return try PhotoTurnsTests.shown(url)
    }

    private static func corners(_ id: String) async throws -> [String] { PhotoTurnsTests.corners(try await shown(id)) }

    private static func open(_ asset: PHAsset, _ service: PhotoEditingService, turns: Int = 0) async -> MarkupModel {
        let model = MarkupModel(origin: .asset(asset), service: service, metadata: MarkupModelTests.metadata, shotDexTurns: turns)
        await model.load()
        return model
    }

    /// A white box over the top left quarter of the photo as shown.
    private static func addBox(_ model: MarkupModel, isTall: Bool = false) {
        model.addShape(.rectangle)
        model.updateSelectedLayer {
            $0.center = NormalizedPoint(x: 0.25, y: 0.25)
            $0.size = isTall ? 0.5 : 1
            $0.heightRatio = isTall ? 2 : 0.5
            $0.isFilled = true
            $0.fill = .white
        }
    }

    /// AC-74, AC-80, AC-81, AC-82: the same photo, date and place, changed;
    /// opened again its layers are there with their tokens, the earlier turn
    /// under them; Revert brings the original back.
    @Test func saveChangesKeepsThePhotoAndItsLayers() async throws {
        var earlier = PhotoEditRecipe.identity
        earlier.crop.quarterTurns = 2
        let photo = try await Self.makePhoto(edit: PhotoEditRecipe.formatIdentifier, data: JSONEncoder().encode(earlier))
        let service = PhotoEditingService(), model = await Self.open(photo, service)
        #expect(model.loadFailure == nil && model.canChangePhoto && !model.hasChanges)
        Self.addBox(model)
        model.addText()
        model.commitText("{camera}")
        let saved = await model.saveChanges()
        #expect(saved?.result == .changed(assetID: photo.localIdentifier), "\(model.errorMessage ?? "-")")
        model.close()

        // Turned half round, with the box on what is now the top left.
        #expect(try await Self.corners(photo.localIdentifier) == ["white", "white", "red", "green"])
        let after = try Self.asset(photo.localIdentifier)
        #expect(after.creationDate == Self.taken)
        #expect(abs(try #require(after.location).coordinate.latitude - 35.6) < 0.001)

        // From the list's copy of the photo, fetched before the save.
        let again = await Self.open(photo, service)
        #expect(again.recipe.overlays.map(\.kind) == [.shape, .text])
        #expect(again.recipe.overlays.last?.text == "{camera}")
        #expect(again.recipe.crop == earlier.crop)
        again.deleteAll()
        #expect(await again.saveChanges() != nil)
        again.close()
        #expect(try await Self.corners(photo.localIdentifier) == PhotoTurnsTests.turned(2))

        try await PhotoReverter.PhotosEdits.live.revert(photo.localIdentifier)
        #expect(try await Self.corners(photo.localIdentifier) == PhotoTurnsTests.turned(0))
    }

    /// AC-74: cropped to 1:1 before, still 1:1 with the new layer on it.
    @Test func anEarlierCropSurvivesSaveChanges() async throws {
        var earlier = PhotoEditRecipe.identity
        earlier.crop.quarterTurns = 2
        earlier.crop.rect = NormalizedRect(x: 0, y: 0, width: 0.5, height: 1)
        let photo = try await Self.makePhoto(edit: PhotoEditRecipe.formatIdentifier, data: JSONEncoder().encode(earlier))
        let model = await Self.open(photo, PhotoEditingService())
        #expect(model.aspect == 1 && model.shortEdgePixels == 20)
        model.addShape(.rectangle)
        model.updateSelectedLayer {
            $0.center = NormalizedPoint(x: 0.5, y: 0.25)
            $0.size = 1
            $0.heightRatio = 0.5
            $0.isFilled = true
            $0.fill = .white
        }
        #expect(await model.saveChanges() != nil, "\(model.errorMessage ?? "-")")
        model.close()
        let shown = try await Self.shown(photo.localIdentifier)
        #expect(shown.width == 20 && shown.height == 20)
        #expect(PhotoTurnsTests.corners(shown) == ["white", "white", "green", "green"])
    }

    /// A look made in the photo editor before it was removed: Photos hands
    /// back the original and the recipe, so Save Changes and Rotate draw the
    /// look again and keep it, and Revert still brings the original back.
    @Test func anEarlierLookSurvivesSaveChangesRotateAndRevert() async throws {
        var earlier = PhotoEditRecipe.identity
        earlier.adjustments.blackAndWhite = 1
        earlier.filter = .mono
        let photo = try await Self.makePhoto(edit: PhotoEditRecipe.formatIdentifier, data: JSONEncoder().encode(earlier))
        let id = photo.localIdentifier, dependencies = AppDependencies.preview()
        try MetadataStore(database: dependencies.database).saveBatch([PhotoMarksStoreTests.record(id)], cursorAssetId: nil)

        let model = await Self.open(photo, dependencies.photoEditing)
        #expect(model.loadFailure == nil && model.recipe.adjustments == earlier.adjustments && model.recipe.filter == .mono)
        Self.addBox(model)
        #expect(await model.saveChanges() != nil, "\(model.errorMessage ?? "-")")
        model.close()
        let marked = try await Self.shown(id)
        #expect(Self.colorfulness(marked) < 24 && marked.width == 40)
        #expect(PhotoTurnsTests.corners(marked).first == "white")

        dependencies.photoRotator.rotate([id], .clockwise)
        await dependencies.photoRotator.settle()
        let turned = try await Self.shown(id)
        #expect(Self.colorfulness(turned) < 24 && turned.width == 20 && turned.height == 40)
        #expect(PhotoTurnsTests.corners(turned)[1] == "white")
        let saved = try #require(await dependencies.photoEditing.savedRecipe(of: try Self.asset(id)))
        #expect(saved.adjustments == earlier.adjustments && saved.filter == .mono && saved.overlays.count == 1)
        #expect(saved.crop.quarterTurns == 1)

        #expect(await dependencies.photoReverter.revert(id) == .reverted)
        #expect(try await Self.corners(id) == PhotoTurnsTests.turned(0))
    }

    /// How far the most coloured pixel is from grey, 0…255.
    private static func colorfulness(_ image: CGImage) -> Int {
        let bytes = KeptOriginalTests.bytes(of: image)
        return stride(from: 0, to: bytes.count, by: 4).map { i in
            Int(max(bytes[i], bytes[i + 1], bytes[i + 2])) - Int(min(bytes[i], bytes[i + 1], bytes[i + 2]))
        }.max() ?? 0
    }

    /// The viewer asked for a photo again after Save Changes and got the
    /// picture it had: decoded copies are kept by the photo's id, and nothing
    /// told the library this one had changed. Through the app's own wiring,
    /// with the photo a list fetched before the save.
    @Test func theViewerShowsTheNewLayersAtOnce() async throws {
        let photo = try await Self.makePhoto(), dependencies = AppDependencies.preview()
        let library = dependencies.photoLibrary
        let size = CGSize(width: 40, height: 20)
        let ask = { () async throws -> [[String]] in
            var pictures: [UIImage?] = []
            pictures.append(await withCheckedContinuation { done in
                _ = library.requestDetailImage(for: photo, targetSize: size, progress: { _ in }) { image, isDegraded in
                    if !isDegraded { done.resume(returning: image) }
                }
            })
            pictures.append(await withCheckedContinuation { done in
                _ = library.requestBestLocalImage(for: photo, targetSize: size) { done.resume(returning: $0) }
            })
            pictures.append(await withCheckedContinuation { done in
                _ = library.requestLocalOriginalScreenImage(for: photo, targetSize: size) { done.resume(returning: $0) }
            })
            return try pictures.map { PhotoTurnsTests.corners(try #require($0?.cgImage)) }
        }
        #expect(try await ask() == Array(repeating: PhotoTurnsTests.turned(0), count: 3))

        var told: [String] = []
        let observer = NotificationCenter.default.addObserver(forName: .photoPictureChanged, object: nil, queue: nil) { note in
            if let id = note.object as? String { told.append(id) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let model = await Self.open(photo, dependencies.photoEditing)
        Self.addBox(model)
        #expect(await model.saveChanges() != nil)
        model.close()
        #expect(told == [photo.localIdentifier])
        #expect(try await ask() == Array(repeating: ["white", "green", "blue", "white"], count: 3))
    }

    /// AC-77…AC-79: a new flat photo of the same size, the original as it
    /// was. Date, place and EXIF follow the metadata choice.
    @Test(arguments: MetadataLevel.allCases) func saveAsCopyMakesAFlatPhoto(_ metadata: MetadataLevel) async throws {
        let photo = try await Self.makePhoto(), service = PhotoEditingService(), model = await Self.open(photo, service)
        Self.addBox(model)
        let saved = await model.saveCopy(format: .jpeg, metadata: metadata)
        model.close()
        guard case .copy(let id) = saved?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        #expect(id != photo.localIdentifier)
        #expect(try await Self.corners(id) == ["white", "green", "blue", "white"])
        #expect(try await Self.corners(photo.localIdentifier) == PhotoTurnsTests.turned(0))
        let copy = try Self.asset(id)
        #expect(copy.pixelWidth == 40 && copy.pixelHeight == 20 && !copy.hasAdjustments)
        #expect((copy.creationDate == Self.taken) == (metadata != .noMetadata))
        #expect((copy.location != nil) == (metadata == .all))
        #expect(PHAssetResource.assetResources(for: copy).map(\.type) == [.photo])

        // Nothing left to edit: the layers are in the picture.
        let opened = await Self.open(copy, service)
        #expect(opened.loadFailure == nil && opened.recipe.overlays.isEmpty)
        opened.close()
    }

    /// Also in a folder and turned there: Markup shows the photo as the
    /// viewer does. Save Changes writes to the Photos copy without that turn,
    /// which the viewer goes on adding; a copy has it.
    @Test(arguments: 1..<4) func aTurnKeptInShotDexIsShownOnce(_ turns: Int) async throws {
        let photo = try await Self.makePhoto(), service = PhotoEditingService()
        let model = await Self.open(photo, service, turns: turns)
        #expect(PhotoTurnsTests.corners(try #require(model.preview)) == PhotoTurnsTests.turned(turns))
        Self.addBox(model, isTall: turns != 2)
        let expected = ["white"] + PhotoTurnsTests.turned(turns).dropFirst()
        guard case .copy(let copy) = await model.saveCopy(format: .jpeg, metadata: .all)?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        #expect(try await Self.corners(copy) == expected)

        #expect(await model.saveChanges() != nil)
        model.close()
        #expect(PhotoTurnsTests.corners(QuarterTurn.image(try await Self.shown(photo.localIdentifier), turns: turns)) == expected)
        let again = await Self.open(photo, service, turns: turns)
        #expect(again.recipe.crop.quarterTurns == turns)
        #expect(abs(try #require(again.recipe.overlays.first).center.x - 0.25) < 1e-9)
        #expect(again.recipe.overlays.first?.rotationDegrees == 0)
        again.close()
    }

    /// AC-98: first met in a folder, matched to its Photos copy later — one
    /// photo that keeps the folder's id. Markup still opens the Photos copy
    /// and Save Changes writes there; the viewer, which knows the photo by the
    /// folder's id, is told to draw it again and can revert it.
    @Test func aFolderPhotoAlsoInPhotosSavesToItsPhotosCopy() async throws {
        let photo = try await Self.makePhoto(), dependencies = AppDependencies.preview(), id = photo.localIdentifier
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("F.JPG")
        try PhotoTurnsTests.write(.jpeg, to: file)
        let before = try Data(contentsOf: file)
        try MetadataStore(database: dependencies.database).saveBatch([PhotoMarksStoreTests.record(id)], cursorAssetId: nil)
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "INSERT INTO photos (id, createdAt) VALUES ('F', 1)")
            try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey) VALUES ('c-F', 'F', 's', 'file', 'F.JPG', 'f.jpg')")
        }
        #expect(try PhotoIdentityStore(database: dependencies.database).merge("F", id).winnerId == "F")
        dependencies.photoLibrary.filePhotoURL = { $0 == "F" ? file : nil }

        let request = try #require(await MarkupRequest.make(photoId: "F", dependencies: dependencies) { _ in })
        #expect(request.origin.asset?.localIdentifier == id)
        var told: Set<String> = []
        let observer = NotificationCenter.default.addObserver(forName: .photoPictureChanged, object: nil, queue: nil) { note in
            if let id = note.object as? String { told.insert(id) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let model = MarkupModel(origin: request.origin, service: dependencies.photoEditing)
        await model.load()
        #expect(model.canChangePhoto)
        Self.addBox(model)
        #expect(await model.saveChanges()?.result == .changed(assetID: id), "\(model.errorMessage ?? "-")")
        model.close()
        #expect(try await Self.corners(id) == ["white", "green", "blue", "white"])
        #expect(try Data(contentsOf: file) == before)
        #expect(told == [id, "F"])
        #expect(dependencies.photoLibrary.photosCopyToShow(of: "F")?.localIdentifier == id, "the file has no layers")
        // Share sends the picture on screen, not the file without the layers.
        let shared = await PhotoShareSheet.gather(of: ["F"], photoLibrary: dependencies.photoLibrary, queries: dependencies.libraryQueries)
        let sharedFile = try #require(shared.items.first as? URL)
        #expect(shared.failed.isEmpty && sharedFile != file)
        #expect(try Data(contentsOf: sharedFile) != before)
        shared.removeFiles()
        #expect(!FileManager.default.fileExists(atPath: sharedFile.path))

        #expect(await dependencies.photoReverter.edits(of: "F") == .init(inPhotos: true, inShotDex: false))
        #expect(await dependencies.photoReverter.revert("F") == .reverted)
        #expect(try await Self.corners(id) == PhotoTurnsTests.turned(0))
        #expect(dependencies.photoLibrary.photosCopyToShow(of: "F") == nil)
        dependencies.photoLibrary.filePhotoURL = { _ in nil }
        #expect(dependencies.photoLibrary.photosCopyToShow(of: "F")?.localIdentifier == id, "the drive is away")
    }

    /// AC-98 in the grid: the tile of a photo that goes by its folder copy's
    /// id draws the Photos copy, and draws it again after Save Changes.
    @Test func theTileOfAPhotoInBothPlacesShowsTheSavedMarkup() async throws {
        let photo = try await Self.makePhoto(), dependencies = AppDependencies.preview(), id = photo.localIdentifier
        try MetadataStore(database: dependencies.database).saveBatch([PhotoMarksStoreTests.record(id)], cursorAssetId: nil)
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "INSERT INTO photos (id, createdAt) VALUES ('F', 1)")
            try db.execute(sql: "INSERT INTO sources (id, kind, name, createdAt) VALUES ('s', 'folder', 'Shoot', 1)")
            try db.execute(sql: "INSERT INTO photo_copies (id, photoId, sourceId, kind, relativePath, relativePathKey) VALUES ('c-F', 'F', 's', 'file', 'F.JPG', 'f.jpg')")
        }
        #expect(try PhotoIdentityStore(database: dependencies.database).merge("F", id).winnerId == "F")
        let library = dependencies.photoLibrary
        library.fileThumbnails.reload(dependencies.database)

        let cell = PhotoGridCell(frame: CGRect(x: 0, y: 0, width: 40, height: 20))
        cell.configure(
            item: PhotoMarksStoreTests.record("F"), asset: nil, cellWidth: 40, targetSize: CGSize(width: 40, height: 20),
            isSelecting: false, isSelected: false, photoLibrary: library, displayOptions: .load()
        )
        #expect(try await Self.tile(cell, becomes: PhotoTurnsTests.turned(0)))

        let model = MarkupModel(origin: .asset(photo), service: dependencies.photoEditing)
        await model.load()
        Self.addBox(model)
        #expect(await model.saveChanges() != nil, "\(model.errorMessage ?? "-")")
        model.close()
        #expect(try await Self.tile(cell, becomes: ["white", "green", "blue", "white"]))
    }

    /// Waits until the tile's picture has these corners; false after 10 s.
    private static func tile(_ cell: PhotoGridCell, becomes corners: [String]) async throws -> Bool {
        for _ in 0..<100 {
            let picture = cell.contentView.subviews.compactMap { ($0 as? UIImageView)?.image?.cgImage }.first
            if let picture, PhotoTurnsTests.corners(picture) == corners { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Edited in Photos or another app: Markup starts from that picture, and
    /// it is still under the layers after a second save.
    @Test func anotherAppsEditStaysUnderTheLayers() async throws {
        let photo = try await Self.makePhoto(edit: "com.example.otherapp"), service = PhotoEditingService()
        for expected in [["white", "white", "red", "green"], PhotoTurnsTests.turned(2)] {
            let model = await Self.open(photo, service)
            if model.recipe.overlays.isEmpty { Self.addBox(model) } else { model.deleteAll() }
            #expect(await model.saveChanges() != nil, "\(model.errorMessage ?? "-")")
            model.close()
            #expect(try await Self.corners(photo.localIdentifier) == expected)
        }
    }

    /// AC-94: a RAW + JPEG pair edited in Photos: its edit is a picture, which
    /// the RAW does not have. Markup starts from it whichever file was asked
    /// for, and nobody is asked.
    @Test(.enabled(if: RAWFixtures.has(RAWFixtures.fuji))) func anotherAppsEditOfAPairStaysUnderTheLayers() async throws {
        let raw = try #require(RAWFixtures.available(RAWFixtures.fuji))
        let photo = try await Self.makePhoto(edit: "com.example.otherapp", raw: raw), service = PhotoEditingService()
        #expect(PHAssetResource.assetResources(for: photo).contains { $0.type == .alternatePhoto })
        #expect(await service.isEditedElsewhere(photo))
        let request = await MarkupRequest.make(photoId: photo.localIdentifier, dependencies: AppDependencies.preview()) { _ in }
        #expect(request != nil && request?.source == nil)
        let model = MarkupModel(origin: .asset(photo), service: service, requestedSource: .raw)
        await model.load()
        #expect(model.recipe.source == .rendered)
        Self.addBox(model)
        #expect(await model.saveChanges() != nil, "\(model.errorMessage ?? "-")")
        model.close()
        #expect(try await Self.corners(photo.localIdentifier) == ["white", "white", "red", "green"])
        // Now the edit is ShotDex's: the pair is asked about again.
        #expect(await service.isEditedElsewhere(try Self.asset(photo.localIdentifier)) == false)
        #expect(await service.isEditedElsewhere(try await Self.makePhoto()) == false)
    }

    /// AC-96: edited again while Markup was open — in Photos beside it, or in
    /// another window. Save Changes would put the photo back to what Markup
    /// opened: it says so instead, and Save as Copy still works.
    @Test func anEditMadeMeanwhileIsNotWrittenOver() async throws {
        let photo = try await Self.makePhoto()
        let model = await Self.open(photo, PhotoEditingService()), other = await Self.open(photo, PhotoEditingService())
        other.addShape(.rectangle)
        other.updateSelectedLayer {
            $0.center = NormalizedPoint(x: 0.75, y: 0.75)
            $0.size = 1
            $0.heightRatio = 0.5
            $0.isFilled = true
            $0.fill = .white
        }
        #expect(await other.saveChanges() != nil)
        other.close()
        let theirs = try await Self.corners(photo.localIdentifier)
        #expect(theirs.last == "white")

        Self.addBox(model)
        #expect(await model.saveChanges() == nil)
        #expect(model.errorMessage == PhotoEditingService.ChangedMeanwhile().localizedDescription)
        #expect(model.recipe.overlays.count == 1 && model.hasChanges)
        #expect(try await Self.corners(photo.localIdentifier) == theirs)
        #expect(await model.saveCopy(format: .jpeg, metadata: .all) != nil)
        model.close()

        // A heart is no edit: that photo still saves.
        let hearted = try await Self.makePhoto(), again = await Self.open(hearted, PhotoEditingService())
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: hearted).isFavorite = true }
        Self.addBox(again)
        #expect(await again.saveChanges() != nil, "\(again.errorMessage ?? "-")")
        again.close()
    }

    /// AC-77 at 24MP: the copy has every pixel.
    @Test func a24MPCopyKeepsItsSize() async throws {
        let photo = try await Self.makePhoto(original: ServerEditHandoffTests.jpeg(width: 6000, height: 4000, gps: true))
        let model = await Self.open(photo, PhotoEditingService())
        Self.addBox(model)
        guard case .copy(let id) = await model.saveCopy(format: .jpeg, metadata: .all)?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        model.close()
        let copy = try Self.asset(id)
        #expect(copy.pixelWidth == 6000 && copy.pixelHeight == 4000)
        #expect(copy.creationDate == Self.taken && copy.location != nil)
        #expect(try Self.asset(photo.localIdentifier).hasAdjustments == false)
    }

    /// AC-83, AC-84: a Live Photo's copy is a still with the layer; Save
    /// Changes leaves it a Live Photo whose moving picture has the layer.
    @Test func aLivePhotoIsCopiedStillAndChangedMoving() async throws {
        let photo = try await Self.makeLivePhoto()
        #expect(photo.mediaSubtypes.contains(.photoLive))
        let model = await Self.open(photo, PhotoEditingService())
        #expect(model.loadFailure == nil)
        model.addShape(.rectangle)
        model.updateSelectedLayer {
            $0.center = NormalizedPoint(x: 0.25, y: 0.25)
            $0.size = 1
            $0.heightRatio = 0.5
            $0.isFilled = true
            $0.fill = .white
        }
        guard case .copy(let id) = await model.saveCopy(format: .jpeg, metadata: .all)?.result else {
            Issue.record("not saved: \(model.errorMessage ?? "-")")
            return
        }
        let copy = try Self.asset(id)
        #expect(!copy.mediaSubtypes.contains(.photoLive))
        #expect(PHAssetResource.assetResources(for: copy).map(\.type) == [.photo])
        #expect(try await Self.corners(id)[0] == "white")
        #expect(try Self.asset(photo.localIdentifier).hasAdjustments == false)

        #expect(await model.saveChanges() != nil, "\(model.errorMessage ?? "-")")
        model.close()
        let changed = try Self.asset(photo.localIdentifier)
        #expect(changed.mediaSubtypes.contains(.photoLive) && changed.hasAdjustments)
        #expect(try await Self.corners(photo.localIdentifier)[0] == "white")
        let video = try #require(PHAssetResource.assetResources(for: changed).first { $0.type == .fullSizePairedVideo })
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: file) }
        try await PHAssetResourceManager.default().writeData(for: video, toFile: file, options: nil)
        let frames = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        frames.requestedTimeToleranceBefore = .zero
        frames.requestedTimeToleranceAfter = .zero
        for time in [0.1, 0.8] {
            let frame = try await frames.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
            #expect(PhotoTurnsTests.corners(frame)[0] == "white")
        }
    }

    /// One second of the four corner colours, paired as a Live Photo is: one
    /// content identifier in the still's maker note and in the movie.
    private static func makeLivePhoto() async throws -> PHAsset {
        try #require(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, "no photo access on this simulator")
        let folder = try PhotoTurnsTests.folder(), pair = UUID().uuidString
        defer { try? FileManager.default.removeItem(at: folder) }
        let still = folder.appendingPathComponent("IMG_LIVE.jpg"), movie = folder.appendingPathComponent("IMG_LIVE.mov")
        let size = CGSize(width: 640, height: 480), context = CIContext()
        let small = CIImage(cgImage: PhotoTurnsTests.picture())
        let picture = small.samplingNearest().transformed(by: CGAffineTransform(
            scaleX: size.width / small.extent.width, y: size.height / small.extent.height
        ))
        let image = try #require(context.createCGImage(picture, from: CGRect(origin: .zero, size: size)))
        let destination = try #require(CGImageDestinationCreateWithURL(still as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyMakerAppleDictionary: ["17": pair]] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))

        let writer = try AVAssetWriter(outputURL: movie, fileType: .mov)
        let identifier = AVMutableMetadataItem()
        identifier.identifier = .quickTimeMetadataContentIdentifier
        identifier.dataType = kCMMetadataBaseDataType_UTF8 as String
        identifier.value = pair as NSString
        writer.metadata = [identifier]
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
        ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        var format: CMFormatDescription?
        let key = "mdta/com.apple.quicktime.still-image-time"
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: nil, metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [[kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: key,
                                      kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: kCMMetadataBaseDataType_SInt8]] as CFArray,
            formatDescriptionOut: &format
        )
        let marks = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
        let markTrack = AVAssetWriterInputMetadataAdaptor(assetWriterInput: marks)
        writer.add(video)
        writer.add(marks)
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let mark = AVMutableMetadataItem()
        mark.identifier = AVMetadataIdentifier(key)
        mark.dataType = kCMMetadataBaseDataType_SInt8 as String
        mark.value = 0 as NSNumber
        markTrack.append(AVTimedMetadataGroup(items: [mark], timeRange: CMTimeRange(
            start: CMTime(value: 15, timescale: 30), duration: CMTime(value: 1, timescale: 30)
        )))
        marks.markAsFinished()
        for index in 0..<30 {
            while !video.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(frames.pixelBufferPool), &buffer)
            let frame = try #require(buffer)
            context.render(picture, to: frame)
            frames.append(frame, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30))
        }
        video.markAsFinished()
        await writer.finishWriting()
        try #require(writer.status == .completed, "\(String(describing: writer.error))")

        var id: String?
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, fileURL: still, options: nil)
            creation.addResource(with: .pairedVideo, fileURL: movie, options: nil)
            creation.creationDate = taken
            id = creation.placeholderForCreatedAsset?.localIdentifier
        }
        return try asset(try #require(id))
    }

    /// A ShotDex edit that does not read is not opened: the picture would
    /// come back without it, and a save would drop it for good.
    @Test func anUnreadableShotDexEditIsNotOpened() async throws {
        let photo = try await Self.makePhoto(edit: PhotoEditRecipe.formatIdentifier)
        let model = await Self.open(photo, PhotoEditingService())
        #expect(model.loadFailure == .other(MarkupModel.UnreadableEdit().localizedDescription))
        #expect(await model.saveChanges() == nil)
        model.close()
    }

    /// AC-84, the drawing half: each frame of a Live Photo has the layers,
    /// and a magnifier shows that frame, not a bare ring.
    @Test func everyLiveFrameHasTheLayers() throws {
        var recipe = PhotoEditRecipe.identity
        var box = PhotoOverlay.shape(.rectangle)
        box.center = NormalizedPoint(x: 0.25, y: 0.25)
        box.size = 1
        box.heightRatio = 0.5
        box.isFilled = true
        var loupe = PhotoOverlay.magnifier()
        loupe.center = NormalizedPoint(x: 0.6, y: 0.75)
        loupe.size = 0.5
        loupe.magnification = 4
        loupe.strokeWidth = 0
        recipe.overlays = [box, loupe]
        let folder = try PhotoTurnsTests.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("frame.jpg")
        try PhotoTurnsTests.write(.jpeg, to: url)
        let source = PhotoRenderSourceInfo(url: url, type: .jpeg, pixelWidth: 40, pixelHeight: 20, orientation: .up, isRAW: false, properties: [:])
        let renderer = LivePhotoFrameRenderer(recipe: recipe, source: source, automaticMasks: [:])
        let context = CIContext(options: [.useSoftwareRenderer: true])
        for turns in [0, 2] {
            let frame = CIImage(cgImage: QuarterTurn.image(PhotoTurnsTests.picture(), turns: turns))
            let live = try #require(context.createCGImage(renderer.render(frame), from: frame.extent))
            let still = try #require(context.createCGImage(PhotoRenderService.applyOverlays(recipe.overlays, to: frame), from: frame.extent))
            #expect(PhotoTurnsTests.corners(live)[0] == "white")
            #expect(live.dataProvider?.data == still.dataProvider?.data)
        }
    }
}

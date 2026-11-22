import Foundation
import Testing
@testable import ShotDex

/// Stands in for Photos: records which change ran when, and how many ran at once.
actor FakePhotoLibrary {
    private(set) var log: [String] = []
    private(set) var inFlight = 0
    private(set) var maxInFlight = 0

    func change(_ name: String) async {
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        log.append(name)
        // Long enough for the other writer to try to get in.
        try? await Task.sleep(for: .milliseconds(2))
        inFlight -= 1
    }
}

@Suite struct PhotoLibraryWriteQueueTests {
    /// Waits until `count` changes are in line — ordering by state, not by sleeping.
    func waitUntil(_ queue: PhotoLibraryWriteQueue, waiting count: Int) async {
        while await queue.waitingCount() < count { await Task.yield() }
    }

    @Test func twoWritersNeverOverlapAndKeepTheirOwnOrder() async throws {
        let queue = PhotoLibraryWriteQueue()
        let photos = FakePhotoLibrary()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for writer in PhotoLibraryWriteQueue.Writer.allCases {
                group.addTask {
                    for index in 0..<20 {
                        try await queue.run(writer) { await photos.change("\(writer)-\(index)") }
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(await photos.maxInFlight == 1)
        let log = await photos.log
        #expect(log.count == 40)
        for writer in PhotoLibraryWriteQueue.Writer.allCases {
            let own = log.filter { $0.hasPrefix("\(writer)-") }
            #expect(own == (0..<20).map { "\(writer)-\($0)" })
        }
    }

    @Test func turnsAlternateWhileBothWait() async throws {
        let queue = PhotoLibraryWriteQueue()
        let photos = FakePhotoLibrary()
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        // Hold the queue so every later change has to wait in line.
        let holder = Task {
            try await queue.run(.photosAlbums) {
                didStart.yield()
                for await _ in held { break }
            }
        }
        for await _ in started { break }
        // Each writer lines up three changes, all photo-album ones first.
        var tasks: [Task<Void, Error>] = []
        for writer in [PhotoLibraryWriteQueue.Writer.photosAlbums, .eventAlbums] {
            for index in 0..<3 {
                tasks.append(Task { try await queue.run(writer) { await photos.change("\(writer)-\(index)") } })
                await waitUntil(queue, waiting: tasks.count)
            }
        }
        release.yield()
        try await holder.value
        for task in tasks { try await task.value }
        // The holder was a photo-albums turn, so Event Albums goes next.
        #expect(await photos.log == [
            "eventAlbums-0", "photosAlbums-0", "eventAlbums-1", "photosAlbums-1", "eventAlbums-2", "photosAlbums-2",
        ])
    }

    @Test func cancelledWaitingChangeNeverRuns() async throws {
        let queue = PhotoLibraryWriteQueue()
        let photos = FakePhotoLibrary()
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        let (started, didStart) = AsyncStream.makeStream(of: Void.self)
        let holder = Task {
            try await queue.run(.eventAlbums) {
                didStart.yield()
                for await _ in held { break }
            }
        }
        for await _ in started { break }
        let dropped = Task { try await queue.run(.photosAlbums) { await photos.change("dropped") } }
        await waitUntil(queue, waiting: 1)
        let kept = Task { try await queue.run(.photosAlbums) { await photos.change("kept") } }
        await waitUntil(queue, waiting: 2)
        dropped.cancel()
        await #expect(throws: CancellationError.self) { try await dropped.value }
        release.yield()
        try await holder.value
        try await kept.value
        #expect(await photos.log == ["kept"])
    }

    @Test func alreadyCancelledCallerDoesNotRun() async throws {
        let queue = PhotoLibraryWriteQueue()
        let photos = FakePhotoLibrary()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await queue.run(.eventAlbums) { await photos.change("never") }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await photos.log.isEmpty)
        // The queue is free afterwards.
        try await queue.run(.photosAlbums) { await photos.change("next") }
        #expect(await photos.log == ["next"])
    }
}

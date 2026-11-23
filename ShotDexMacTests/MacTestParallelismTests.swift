import AppKit
import Foundation
import Testing

/// The ShotDexMacTests scheme's Test action keeps the same cap as the iOS
/// schemes (`SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH`, see
/// `ShotDexTests/TestParallelismTests.swift`): renders and ImageIO calls block
/// their thread until a pool thread is free, so an uncapped run can starve the
/// pool and hang.
struct MacTestParallelismTests {
    @Test func fewerTestsRunAtOnceThanThePoolIsWide() throws {
        let value = ProcessInfo.processInfo.environment["SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH"]
        let width = try #require(value.flatMap(Int.init), "the ShotDexMacTests scheme's Test action lost the parallelism cap")
        #expect(width < ProcessInfo.processInfo.activeProcessorCount)
    }

    /// The host is the bare application (`MacUnitTestHost`), never the real app
    /// with the user's library: no window, no Library model.
    @Test @MainActor func theHostOpensNoWindow() {
        #expect(NSApplication.shared.windows.filter(\.isVisible).isEmpty)
    }
}

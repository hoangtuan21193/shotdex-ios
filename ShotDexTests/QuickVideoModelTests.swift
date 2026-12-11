import Foundation
import Testing
@testable import ShotDex

/// FS-12.19 Quick Video, the model's side of AC-16 and of Back. Items are
/// handed in already read (no PhotoKit in tests); an empty album builds
/// nothing to play, which is all these need — what is counted is the
/// builds, not the video.
@MainActor
struct QuickVideoModelTests {
    /// Waits out the 0.3 s debounce and the build it starts.
    private func settled(_ model: QuickVideoModel) async -> Bool {
        await eventually { !model.isChangePending }
    }

    /// AC-16: Length twice and Aspect in one go — one build for all three,
    /// after the last; every choice lands.
    @Test func choicesInARowBuildOnce() async {
        let model = QuickVideoModel(title: "Trip", items: [], dependencies: .preview())
        await model.start()
        #expect(model.buildCount == 1)

        model.setLength(.oneMinute)
        model.setLength(.threeMinutes)
        model.setAspect(.r16x9)
        #expect(model.isChangePending)
        #expect(await settled(model))

        #expect(model.buildCount == 2)
        #expect(model.length == .threeMinutes)
        #expect(model.effectiveAspect == .r16x9)
    }

    /// Choosing what is already chosen starts no build.
    @Test func keptChoiceBuildsNothing() async {
        let model = QuickVideoModel(title: "Trip", items: [], dependencies: .preview())
        await model.start()
        model.setLength(.oneMinute)
        #expect(await settled(model))
        #expect(model.buildCount == 2)

        model.setLength(.oneMinute)
        await model.setMusic(.none)
        #expect(!model.isChangePending)
        #expect(model.buildCount == 2)
    }

    /// Back while a choice waits for its build: nothing is left waiting,
    /// and no build starts.
    @Test func backDropsAWaitingChoice() async {
        let model = QuickVideoModel(title: "Trip", items: [], dependencies: .preview())
        await model.start()
        model.setLength(.threeMinutes)
        #expect(model.isChangePending)
        model.close()
        #expect(!model.isChangePending)
        try? await Task.sleep(for: .milliseconds(600))
        #expect(model.buildCount == 1)
    }
}

import Foundation
import Testing
@testable import ShotDex

/// An ordinary iPhone runs ShotDex portrait only: the lock is the app's own,
/// the iPhone orientation list in the built Info.plist, which the unit tests
/// read from the host app's bundle.
struct AppOrientationTests {
    @Test func anIPhoneRunsPortraitOnly() throws {
        let orientations = try #require(
            Bundle.main.object(forInfoDictionaryKey: "UISupportedInterfaceOrientations~iphone") as? [String]
        )
        #expect(orientations == ["UIInterfaceOrientationPortrait"])
    }
}

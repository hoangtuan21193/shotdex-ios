import Foundation
import Photos
import Testing
@testable import ShotDexKit
@testable import ShotDex

/// FS-03.15d AC-47, AC-48 — People. Vision separating real people needs a
/// device (and a photo of mannequins, not faces); what is tested here is
/// everything around it.
struct PeopleMaskTests {

    /// AC-47. People are ordered by area, four at most.
    @Test func peopleAreOrderedByArea() {
        #expect(PhotoRenderService.peopleByArea([0: 900, 1: 120, 2: 480]) == [2, 1])
        #expect(PhotoRenderService.peopleByArea([1: 5, 2: 9, 3: 7, 4: 1, 5: 3]) == [2, 3, 1, 5])
    }

    /// AC-48. Hair needs the semantic matte; Eyes does not.
    @Test func onlySomePartsNeedTheMatte() {
        #expect(PhotoPersonPart.hair.needsSemanticMatte && !PhotoPersonPart.eyes.needsSemanticMatte)
    }
}

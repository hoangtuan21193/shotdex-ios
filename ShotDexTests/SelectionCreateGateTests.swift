import Foundation
import Testing
@testable import ShotDex

/// Create Collage / Create Video never do nothing in silence (row 22i9):
/// they open, ask before leaving items out, or say why they cannot open.
struct SelectionCreateGateTests {
    @Test func collageOpensWithoutAskingWhenEveryPickIsInPhotos() {
        #expect(SelectionCreateGate.notice(.collage, picked: 3, usable: 3) == nil)
        #expect(SelectionCreateGate.notice(.collage, picked: 9, usable: 9) == nil)
    }

    @Test func collageAsksBeforeLeavingOutOtherSources() throws {
        let notice = try #require(SelectionCreateGate.notice(.collage, picked: 5, usable: 3))
        #expect(notice.continueTitle == "Create Collage")
        #expect(notice.title == "Create Collage with 3 Photos?")
        #expect(notice.message.contains("2 photos from other sources"))
    }

    @Test func collageWithOnePhotoLeftOutSaysPhotoSingular() throws {
        let notice = try #require(SelectionCreateGate.notice(.collage, picked: 3, usable: 2))
        #expect(notice.message.contains("1 photo from other sources"))
        #expect(notice.title == "Create Collage with 2 Photos?")
    }

    @Test func collageRefusesBelowTwoPhotosInPhotosAndSaysWhy() throws {
        let notice = try #require(SelectionCreateGate.notice(.collage, picked: 4, usable: 1))
        #expect(notice.continueTitle == nil)
        #expect(notice.title == "Can't Create Collage")
        #expect(notice.message.contains("Photos Library"))
        // Nothing from other sources: the plain reason, no word of sources.
        let plain = try #require(SelectionCreateGate.notice(.collage, picked: 1, usable: 1))
        #expect(plain.continueTitle == nil)
        #expect(!plain.message.contains("servers"))
    }

    @Test func collageRefusesAboveNine() throws {
        let notice = try #require(SelectionCreateGate.notice(.collage, picked: 10, usable: 10))
        #expect(notice.continueTitle == nil)
        #expect(notice.message.contains("9"))
    }

    @Test func videoOpensAsksOrRefuses() throws {
        #expect(SelectionCreateGate.notice(.video, picked: 1, usable: 1) == nil)
        #expect(SelectionCreateGate.notice(.video, picked: 200, usable: 200) == nil)
        let ask = try #require(SelectionCreateGate.notice(.video, picked: 4, usable: 1))
        #expect(ask.continueTitle == "Create Video")
        #expect(ask.title == "Create Video with 1 Item?")
        #expect(ask.message.contains("3 items from other sources"))
        let refuse = try #require(SelectionCreateGate.notice(.video, picked: 2, usable: 0))
        #expect(refuse.continueTitle == nil)
        #expect(refuse.title == "Can't Create Video")
    }

    @Test func skippedRAWsAreTheReasonWhenNothingCameFromElsewhere() throws {
        let collage = try #require(SelectionCreateGate.notice(.collage, picked: 1, usable: 1, skippedUnreadable: 2))
        #expect(collage.continueTitle == nil)
        #expect(collage.message.contains("iOS can read"))
        let video = try #require(SelectionCreateGate.notice(.video, picked: 0, usable: 0, skippedUnreadable: 1))
        #expect(video.message.contains("iOS can read"))
        // Other sources stay the reason when they are one.
        let mixed = try #require(SelectionCreateGate.notice(.collage, picked: 3, usable: 1, skippedUnreadable: 1))
        #expect(mixed.message.contains("servers"))
    }

    @Test func otherSourcesAreBareUUIDsThatDidNotComeBack() {
        let photos = "A3844ADE-074F-41DF-8CFF-DED736AEE349/L0/001"
        let gone = "4BC23D2C-924B-4FCC-8E6C-59FC67C2FC73/L0/001"
        let folder = "52F11680-0FDC-4082-810C-E26246FCDA6E"
        // A Photos id that is not there (deleted, limited) is not "another source".
        #expect(SelectionCreateGate.otherSourceCount(pickedIds: [photos, gone, folder], usableIds: [photos]) == 1)
        #expect(SelectionCreateGate.otherSourceCount(pickedIds: [photos], usableIds: [photos]) == 0)
    }
}

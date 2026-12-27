import Foundation
import Testing
@testable import ShotDex

/// Create Collage never does nothing in silence (row 22i9): it opens, asks
/// before leaving photos out, or says why it cannot open.
struct SelectionCreateGateTests {
    @Test func collageOpensWithoutAskingWhenEveryPickIsInPhotos() {
        #expect(SelectionCreateGate.notice(picked: 3, usable: 3) == nil)
        #expect(SelectionCreateGate.notice(picked: 9, usable: 9) == nil)
    }

    @Test func collageAsksBeforeLeavingOutOtherSources() throws {
        let notice = try #require(SelectionCreateGate.notice(picked: 5, usable: 3))
        #expect(notice.continueTitle == "Create Collage")
        #expect(notice.title == "Create Collage with 3 Photos?")
        #expect(notice.message.contains("2 photos from other sources"))
    }

    @Test func collageWithOnePhotoLeftOutSaysPhotoSingular() throws {
        let notice = try #require(SelectionCreateGate.notice(picked: 3, usable: 2))
        #expect(notice.message.contains("1 photo from other sources"))
        #expect(notice.title == "Create Collage with 2 Photos?")
    }

    @Test func collageRefusesBelowTwoPhotosInPhotosAndSaysWhy() throws {
        let notice = try #require(SelectionCreateGate.notice(picked: 4, usable: 1))
        #expect(notice.continueTitle == nil)
        #expect(notice.title == "Can't Create Collage")
        #expect(notice.message.contains("Photos Library"))
        // Nothing from other sources: the plain reason, no word of sources.
        let plain = try #require(SelectionCreateGate.notice(picked: 1, usable: 1))
        #expect(plain.continueTitle == nil)
        #expect(!plain.message.contains("servers"))
    }

    @Test func collageRefusesAboveNine() throws {
        let notice = try #require(SelectionCreateGate.notice(picked: 10, usable: 10))
        #expect(notice.continueTitle == nil)
        #expect(notice.message.contains("9"))
    }

    @Test func skippedRAWsAreTheReasonWhenNothingCameFromElsewhere() throws {
        let collage = try #require(SelectionCreateGate.notice(picked: 1, usable: 1, skippedUnreadable: 2))
        #expect(collage.continueTitle == nil)
        #expect(collage.message.contains("iOS can read"))
        // Other sources stay the reason when they are one.
        let mixed = try #require(SelectionCreateGate.notice(picked: 3, usable: 1, skippedUnreadable: 1))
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

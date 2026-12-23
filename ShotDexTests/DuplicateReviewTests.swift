import Foundation
import Testing
import UIKit
@testable import ShotDex

/// The decision card's rules (FS-06.06 §6–§7, FS-06.06b).
struct DuplicateReviewTests {

    private func photo(
        _ id: String,
        width: Int? = 6000,
        height: Int? = 4000,
        size: Int? = 10_000_000,
        created: Int? = 1_700_000_000,
        favorite: Bool = false
    ) -> HashedPhoto {
        HashedPhoto(
            assetId: id,
            hash: PerceptualHash(bits: 0),
            width: width,
            height: height,
            fileSize: size,
            creationDate: created,
            isFavorite: favorite
        )
    }

    @Test func overviewCountsFramesButExcludesMergeInputsFromSavings() {
        let pair = DuplicateGroup(members: [photo("a", size: 500), photo("b", size: 300)], kind: .similar)
        let bracket = DuplicateGroup(members: [photo("c"), photo("d"), photo("e")], kind: .burst,
                                     sourceSet: .init(kind: .bracket, frameCount: 3, evRange: -2...2))
        let totals = DuplicatesSummary(groups: [pair, bracket])
        #expect(totals.photos == 5)
        #expect(totals.bytes == 300)
        #expect(DuplicatesSummary(groups: []).bytes == 0)
    }

    @Test func duoPairsFillOneSectionAndWiderWindowsFitTwo() {
        let duo = DuplicateCardMetrics(innerWidth: 637, copyColumns: 3).fitting(photoCount: 2)
        #expect(duo.gridColumns == 2)
        #expect(duo.tile == 316)
        #expect(DuplicateCardMetrics.cardColumns(contentWidth: 637, isRegular: true) == 1)
        #expect(DuplicateCardMetrics.cardColumns(contentWidth: 880, isRegular: true) == 2)
    }

    /// AC-5: edited beats favourite beats file size beats pixels.
    @Test func keeperIsEditedThenFavoriteThenLargerFile() {
        let a = photo("a", size: 3_200_000)
        let b = photo("b", size: 4_000_000, favorite: true)
        let c = photo("c", size: 4_500_000)
        let edited: [String: DuplicateMemberTraits] = ["a": .init(isEdited: true)]
        #expect(DuplicateReview.keeper(of: [c, b, a], traits: edited)?.assetId == "a")
        #expect(DuplicateReview.keeper(of: [c, b, a], traits: [:])?.assetId == "b")
        let plainB = photo("b", size: 4_000_000)
        #expect(DuplicateReview.keeper(of: [plainB, a, c], traits: [:])?.assetId == "c")
    }

    @Test func keeperTieOnSizeGoesToMorePixels() {
        let small = photo("s", width: 3000, height: 2000, size: 5_000_000)
        let big = photo("b", width: 6000, height: 4000, size: 5_000_000)
        #expect(DuplicateReview.keeper(of: [small, big], traits: [:])?.assetId == "b")
    }

    /// AC-I10 (§14.4, from Immich): file sizes within 1% are a tie, and the
    /// copy with more photo info wins it — a messenger copy that lost its EXIF
    /// never beats the original on a few bytes.
    @Test func fullerInfoBreaksASizeTie() {
        var original = photo("K", size: 5_000_000)
        original.infoFieldCount = 14
        var stripped = photo("C", size: 4_990_000)
        stripped.infoFieldCount = 9
        #expect(DuplicateReview.keeper(of: [stripped, original], traits: [:])?.assetId == "K")
        #expect(DuplicateReview.reasons(keeper: original, members: [original, stripped], traits: [:]) == [.moreInfo])

        // The stripped copy 0.2% bigger: still a tie, still the original.
        stripped.fileSize = 5_010_000
        #expect(DuplicateReview.keeper(of: [stripped, original], traits: [:])?.assetId == "K")
        #expect(DuplicateReview.reasons(keeper: original, members: [original, stripped], traits: [:]) == [.moreInfo])

        // Past 1% the bigger file wins again, and says so.
        stripped.fileSize = 5_200_000
        #expect(DuplicateReview.keeper(of: [stripped, original], traits: [:])?.assetId == "C")
        #expect(DuplicateReview.reasons(keeper: stripped, members: [original, stripped], traits: [:]) == [.biggestFile])
    }

    /// Equal size and equal info: no chip claims a reason that is not there.
    @Test func sizeTieWithEqualInfoNamesNothing() {
        var a = photo("a", size: 5_000_000)
        a.infoFieldCount = 10
        var b = photo("b", size: 4_995_000)
        b.infoFieldCount = 10
        let keeper = DuplicateReview.keeper(of: [a, b], traits: [:])!
        #expect(DuplicateReview.reasons(keeper: keeper, members: [a, b], traits: [:]).isEmpty)
    }

    /// Review 2026-11-15: a 1% band is not transitive (5.00 / 4.97 / 4.94 MB
    /// with info 10 / 11 / 12), so the keeper must not depend on the order the
    /// members arrive in.
    @Test func sizeBandKeeperIgnoresMemberOrder() {
        var x = photo("x", size: 5_000_000); x.infoFieldCount = 10
        var y = photo("y", size: 4_940_000); y.infoFieldCount = 12
        var z = photo("z", size: 4_970_000); z.infoFieldCount = 11
        let orders = [[x, y, z], [x, z, y], [y, x, z], [y, z, x], [z, x, y], [z, y, x]]
        let keepers = Set(orders.map { DuplicateReview.keeper(of: $0, traits: [:])?.assetId })
        // The band anchors on the largest file (x, 5.00 MB): z is in it, y is not.
        #expect(keepers == ["z"])
        let grouped = Set(orders.map { DuplicateGrouper.bestFirst($0.sorted(by: DuplicateGrouper.oldestFirst)).map(\.assetId) })
        #expect(grouped == [["z", "x", "y"]])
    }

    /// The favourite tier decided it: no chip claims photo info did.
    @Test func moreInfoIsNotClaimedWhenAnEarlierTierDecided() {
        var keeper = photo("k", size: 5_000_000, favorite: true); keeper.infoFieldCount = 12
        var copy = photo("c", size: 4_990_000); copy.infoFieldCount = 4
        #expect(DuplicateReview.keeper(of: [copy, keeper], traits: [:])?.assetId == "k")
        #expect(DuplicateReview.reasons(keeper: keeper, members: [keeper, copy], traits: [:]) == [.favorite])
    }

    /// Every other copy must tie on size for info to be the reason.
    @Test func moreInfoNeedsEveryCopyToTieOnSize() {
        var keeper = photo("k", size: 5_000_000); keeper.infoFieldCount = 10
        var tied = photo("t", size: 4_990_000); tied.infoFieldCount = 3
        var small = photo("s", size: 2_000_000); small.infoFieldCount = 3
        #expect(!DuplicateReview.reasons(keeper: keeper, members: [keeper, tied, small], traits: [:]).contains(.moreInfo))
    }

    @Test func sizesTieBoundaries() {
        let cases: [(Int, Int, Bool)] = [
            (0, 0, true), (5_000_000, 5_000_000, true),
            (10_000, 9_900, true), (10_000, 9_899, false),
            (0, 100, false),
        ]
        for (a, b, expected) in cases {
            #expect(DuplicateReview.sizesTie(a, b) == expected, "\(a) vs \(b)")
            #expect(DuplicateReview.sizesTie(b, a) == expected, "\(b) vs \(a)")
        }
    }

    /// A reason chip only appears when it sets the keeper apart.
    @Test func reasonsOnlyNameWhatTheCopiesLack() {
        let keeper = photo("k", size: 18_900_000)
        let copy = photo("c", size: 4_400_000)
        let traits: [String: DuplicateMemberTraits] = [
            "k": .init(isEdited: true, hasRAW: true),
            "c": .init(isEdited: true, hasRAW: false),
        ]
        let reasons = DuplicateReview.reasons(keeper: keeper, members: [keeper, copy], traits: traits)
        #expect(reasons == [.raw, .biggestFile])
    }

    /// AC-C6: an export of an edit is the keeper; every other copy says in
    /// words what it lacks and where it lives — never "6240×4160".
    @Test func exportOfAnEditIsTheKeeper() {
        var original = photo("K", width: 6240, height: 4160, size: 24_000_000)
        original.originalFilename = "DSC01234.ARW"
        var whatsapp = photo("C1", width: 1600, height: 1067, size: 300_000)
        whatsapp.originalFilename = "IMG-20260101-WA0007.jpg"
        whatsapp.hasCameraEXIF = false
        var export = photo("C2", width: 2048, height: 1365, size: 1_200_000)
        export.software = "Adobe Photoshop Lightroom Classic 14.0"
        let inAlbum = photo("C3", width: 6240, height: 4160, size: 23_000_000)
        let members = [original, whatsapp, export, inAlbum]
        let traits: [String: DuplicateMemberTraits] = ["C3": .init(albums: ["Client"])]

        let keeper = DuplicateReview.keeper(of: members, traits: traits)
        #expect(keeper?.assetId == "C2")
        func caption(_ copy: HashedPhoto) -> [String] {
            DuplicateReview.caption(of: copy, keeper: export, members: members, traits: traits)
        }
        #expect(caption(original) == ["Not edited"])
        #expect(caption(whatsapp) == ["Not edited", "WhatsApp"])
        #expect(caption(inAlbum) == ["Not edited", "In album: Client"])
        for copy in [original, whatsapp, inAlbum] {
            #expect(!caption(copy).joined().contains("×"))
        }
    }

    @Test func captionSaysWhatTheCopyLacksInWords() {
        let keeper = photo("k")
        let traits: [String: DuplicateMemberTraits] = [
            "k": .init(isEdited: true, hasRAW: true, isLive: true),
            "e": .init(isEdited: false, hasRAW: true, isLive: true),
            "r": .init(isEdited: true, hasRAW: false, isLive: true),
            "l": .init(isEdited: true, hasRAW: true, isLive: false),
            "f": .init(isEdited: true, hasRAW: true, isLive: true, isFavorite: true),
            "d": .init(isEdited: true, hasRAW: true, isLive: true),
        ]
        func caption(_ id: String, width: Int = 6000, height: Int = 4000) -> [String] {
            let copy = photo(id, width: width, height: height)
            return DuplicateReview.caption(of: copy, keeper: keeper, members: [keeper, copy], traits: traits)
        }
        #expect(caption("e") == ["Not edited"])
        #expect(caption("r") == ["JPEG only"])
        #expect(caption("l") == ["Still photo"])
        #expect(caption("f") == ["Favorite"])
        #expect(caption("d", width: 3000, height: 2000) == ["Smaller copy"])
        // Nothing worth saying: a clean tile.
        #expect(caption("d") == [])
    }

    /// AC-C7: −1 / 0 / +1 EV 40 s apart — not a bracket, but each copy says
    /// how it was shot differently; what all share is not said.
    @Test func settingsThatDifferAreNamed() {
        func shot(_ id: String, ev: Double) -> HashedPhoto {
            var photo = photo(id)
            photo.exposureBias = ev
            photo.focalLength = 35
            photo.shutterDisplay = "1/60s"
            return photo
        }
        let members = [shot("a", ev: -1), shot("b", ev: 0), shot("c", ev: 1)]
        #expect(DuplicateReview.settings(of: members[0], members: members) == "−1 EV")
        #expect(DuplicateReview.settings(of: members[2], members: members) == "+1 EV")
        var slow = members[2]
        slow.shutterDisplay = "1/15s"
        #expect(DuplicateReview.settings(of: slow, members: [members[0], slow]) == "+1 EV · 1/15 s")
    }

    @Test func freeBytesLeaveTheKeeperOut() {
        let members = [photo("k", size: 18_900_000), photo("a", size: 4_400_000), photo("b", size: 2_200_000)]
        #expect(DuplicateReview.freeBytes(members: members, keeper: members[0]) == 6_600_000)
    }

    @Test func spanReadsSecondsMinutesHoursDays() {
        let base = 1_700_000_000
        #expect(DuplicateReview.spanText([photo("a", created: base), photo("b", created: base + 4)]) == "within 4 seconds")
        #expect(DuplicateReview.spanText([photo("a", created: base), photo("b", created: base + 180)]) == "within 3 minutes")
        #expect(DuplicateReview.spanText([photo("a", created: base), photo("b", created: base + 7200)]) == "within 2 hours")
        #expect(DuplicateReview.spanText([photo("a", created: base), photo("b", created: base + 3 * 86_400)]) == "3 days apart")
        #expect(DuplicateReview.spanText([photo("a", created: base), photo("b", created: nil)]) == nil)
        #expect(DuplicateReview.spanText([photo("a", created: base), photo("b", created: base)]) == nil)
    }

    @Test func sortOrdersBySpaceThenDate() {
        let old = DuplicateGroup(members: [photo("o1", size: 1, created: 100), photo("o2", size: 9_000, created: 100)], kind: .similar)
        let new = DuplicateGroup(members: [photo("n1", size: 1, created: 900), photo("n2", size: 10, created: 900)], kind: .similar)
        let free: (DuplicateGroup) -> Int = { group in
            group.members.compactMap(\.fileSize).reduce(0, +) - (group.members.compactMap(\.fileSize).max() ?? 0)
        }
        #expect(DuplicateReview.sorted([new, old], by: .oldest, freeBytes: free).map(\.id) == ["o1", "n1"])
        #expect(DuplicateReview.sorted([old, new], by: .newest, freeBytes: free).map(\.id) == ["n1", "o1"])
        let bigFree = DuplicateGroup(members: [photo("x1", size: 9_000, created: 50), photo("x2", size: 9_000, created: 50)], kind: .similar)
        #expect(DuplicateReview.sorted([new, bigFree], by: .mostSpace, freeBytes: free).map(\.id) == ["x1", "n1"])
    }

    /// Card geometry: iPhone 3 photos per row, iPad 4, every cell the same.
    @Test func cardMetricsMatchTheBoards() {
        let phone = DuplicateCardMetrics(innerWidth: 370 - 24, copyColumns: 2)
        #expect(phone.gridColumns == 3)
        #expect(phone.tile == 112)
        // iPad landscape: 1344pt content → 3 cards of 437pt.
        #expect(DuplicateCardMetrics.cardColumns(contentWidth: 1344, isRegular: true) == 3)
        #expect(Int(DuplicateCardMetrics.cardWidth(contentWidth: 1344, columns: 3)) == 437)
        // iPad portrait 1000 → 2 × 492; Duo inner 835 → 2 × 409.5.
        #expect(DuplicateCardMetrics.cardColumns(contentWidth: 1000, isRegular: true) == 2)
        #expect(DuplicateCardMetrics.cardColumns(contentWidth: 835, isRegular: true) == 2)
        #expect(DuplicateCardMetrics.cardColumns(contentWidth: 370, isRegular: false) == 1)
        let ipad = DuplicateCardMetrics(innerWidth: 437 - 24, copyColumns: 3)
        #expect(ipad.gridColumns == 4)
        #expect(ipad.tile == 100)
    }

    /// Every photo the same size, in a fixed order: the kept one is not
    /// bigger, so nothing swaps places when the suggestion changes.
    @Test func everyPhotoGetsTheSameCell() {
        let metrics = DuplicateCardMetrics(innerWidth: 346, copyColumns: 2)
        let step = metrics.tile + DuplicateCardMetrics.copyGap
        #expect(metrics.origin(at: 0) == .zero)
        #expect(metrics.origin(at: 2) == CGPoint(x: 2 * step, y: 0))
        #expect(metrics.origin(at: 3) == CGPoint(x: 0, y: metrics.rowStep))
        #expect((0..<7).allSatisfy { metrics.origin(at: $0).x + metrics.tile <= 346 })
        // Tiles of 112pt carry the file name and size lines underneath.
        #expect(metrics.showsInfo)
        let withInfo = metrics.tile + DuplicateCardMetrics.infoGap + DuplicateCardMetrics.infoHeight
        #expect(metrics.gridHeight(photoCount: 3) == withInfo)
        #expect(metrics.gridHeight(photoCount: 4) == metrics.rowStep + withInfo)
        // Small tiles (pinched to 6 per row): no lines, rows touch as before.
        let dense = DuplicateCardMetrics(innerWidth: 346, copyColumns: 5)
        #expect(!dense.showsInfo)
        #expect(dense.gridHeight(photoCount: 7) == dense.tile * 2 + DuplicateCardMetrics.copyGap)
    }

    /// The usual two-photo group fills the card: two half-width tiles, not
    /// two thirds of a three-column row (user, 2026-11-16).
    @Test func twoPhotosFillTheCard() {
        let phone = DuplicateCardMetrics(innerWidth: 346, copyColumns: 2)
        let pair = phone.fitting(photoCount: 2)
        #expect(pair.gridColumns == 2)
        #expect(pair.tile == 171)
        #expect(pair.origin(at: 1).x + pair.tile <= 346)
        #expect(phone.fitting(photoCount: 5) == phone)
        // A pinched density below the count still wins.
        let wide = DuplicateCardMetrics(innerWidth: 346, copyColumns: 1)
        #expect(wide.fitting(photoCount: 4).gridColumns == 2)
    }

    /// AC-Q2: not scored yet → the file rule, and the chip says so honestly.
    @Test func unscoredGroupSaysBiggestFile() {
        let sharp = photo("P", size: 3_000_000)
        let blurred = photo("Q", size: 5_000_000)
        let members = [sharp, blurred]
        // P is scored, Q is not: the group is not fully scored.
        let scores: [String: DuplicateQualityScore] = ["P": .init(sharpness: 900)]
        let keeper = DuplicateReview.keeper(of: members, traits: [:], scores: scores)
        #expect(keeper?.assetId == "Q")
        let reasons = DuplicateReview.reasons(keeper: blurred, members: members, traits: [:], scores: scores)
        #expect(reasons == [.biggestFile])
        #expect(!reasons.contains(.sharpest))
    }

    /// AC-Q4 (simulated scores): closed eyes lose to open ones before sharpness.
    @Test func eyesClosedRanksBelowEyesOpen() {
        let closed = photo("closed", size: 9_000_000)
        let open = photo("open", size: 1_000_000)
        let scores: [String: DuplicateQualityScore] = [
            "closed": .init(sharpness: 1200, eyesOpen: 0.05, eyeConfidence: 0.95),
            "open": .init(sharpness: 800, eyesOpen: 0.9, eyeConfidence: 0.95),
        ]
        let members = [closed, open]
        #expect(DuplicateReview.keeper(of: members, traits: [:], scores: scores)?.assetId == "open")
        #expect(DuplicateReview.reasons(keeper: open, members: members, traits: [:], scores: scores).first == .eyesOpen)
        #expect(DuplicateReview.weakness(of: closed, keeper: open, traits: [:], scores: scores, groupSharpest: nil) == "Eyes closed")
    }

    /// Below the confidence bar nothing is said about eyes.
    @Test func unsureEyesSayNothing() {
        let a = photo("a", size: 9_000_000)
        let b = photo("b", size: 1_000_000)
        let scores: [String: DuplicateQualityScore] = [
            "a": .init(sharpness: 1000, eyesOpen: 0.05, eyeConfidence: 0.4),
            "b": .init(sharpness: 1000, eyesOpen: 0.9, eyeConfidence: 0.4),
        ]
        #expect(DuplicateReview.keeper(of: [a, b], traits: [:], scores: scores)?.assetId == "a")
        #expect(!DuplicateReview.reasons(keeper: a, members: [a, b], traits: [:], scores: scores).contains(.eyesOpen))
    }

    /// AC-M6: Remove the other … skips a favorite and an album photo.
    @Test func removeOtherSkipsProtected() {
        let members = [photo("K", size: 9), photo("C1", size: 1, favorite: true), photo("C2", size: 1), photo("C3", size: 1)]
        let traits: [String: DuplicateMemberTraits] = ["C2": .init(albums: ["Client"])]
        let removal = DuplicateRemoval.plan(members: members, keeper: members[0], traits: traits)
        #expect(removal.remove == ["C3"])
        #expect(DuplicateProtection.keptLine(removal.kept, namingAlbums: false) == "2 kept: favorite, in album")
    }

    /// Row 13b: the R note says how many it marked and how many A2 kept,
    /// with the plural the count asks for; nothing when A2 kept nothing.
    @Test func markOthersNoteCountsWhatWasKept() {
        let members = [photo("K", size: 9), photo("C1", size: 1, favorite: true), photo("C2", size: 1), photo("C3", size: 1)]
        let traits: [String: DuplicateMemberTraits] = ["C2": .init(albums: ["Client"])]
        let removal = DuplicateRemoval.plan(members: members, keeper: members[0], traits: traits)
        #expect(DuplicateMarkOthersNote.text(marked: removal.remove.count, kept: removal.kept.count, others: 3)
                == "1 marked for Trash. Kept 2 that are favorites, edited or in albums.")
        #expect(DuplicateMarkOthersNote.text(marked: 2, kept: 1, others: 3)
                == "2 marked for Trash. Kept 1 that is a favorite, edited or in an album.")
        #expect(DuplicateMarkOthersNote.text(marked: 0, kept: 2, others: 2)
                == "Nothing marked for Trash. The other photos are favorites, edited or in albums.")
        #expect(DuplicateMarkOthersNote.text(marked: 0, kept: 1, others: 1)
                == "Nothing marked for Trash. The other photo is a favorite, edited or in an album.")
        // Some protected, the rest unread: never "the other photos are favorites".
        #expect(DuplicateMarkOthersNote.text(marked: 0, kept: 1, unread: 2, others: 3)
                == "Nothing marked for Trash. Kept 1 that is a favorite, edited or in an album.")
        #expect(DuplicateMarkOthersNote.text(marked: 0, kept: 0, unread: 2, others: 2)
                == "Nothing marked for Trash. ShotDex couldn't check whether the other photos are favorites or in albums.")
        // The red rings say it all.
        #expect(DuplicateMarkOthersNote.text(marked: 3, kept: 0, others: 3) == nil)
        #expect(DuplicateMarkOthersNote.text(marked: 2, kept: 0, unread: 1, others: 3)
                == "2 marked for Trash. ShotDex couldn't check whether the other photos are favorites or in albums.")
    }

    /// AC-S2 (domain): 212 groups, 230 removable photos of which 3 are
    /// protected; 5 unticked groups hold 6 more — 221 get marked.
    @Test func quickCleanNeverPicksProtectedPhotos() {
        var groups: [DuplicateGroup] = []
        var traits: [String: DuplicateMemberTraits] = [:]
        // 194 pairs (194 copies) + 18 triples (36 copies) = 212 groups, 230 copies.
        for index in 0..<212 {
            let copies = index < 194 ? 1 : 2
            let members = [photo("k\(index)", size: 9)] + (0..<copies).map { photo("c\(index)-\($0)", size: 1) }
            groups.append(DuplicateGroup(members: members, kind: .exact))
        }
        // Three protected copies, each in a triple, so their groups stay.
        traits["c194-0"] = .init(isFavorite: true)
        traits["c195-0"] = .init(isEdited: true)
        traits["c196-0"] = .init(albums: ["Client"])
        let items = QuickClean.items(groups: groups, keeper: { $0.members[0] }, traits: traits)
        #expect(items.count == 212)
        #expect(items.flatMap(\.removal.remove).count == 227)
        // Untick five groups holding six other copies: one triple, four pairs.
        let unticked = Set([197, 5, 6, 7, 8].map { groups[$0].id })
        let selected = QuickClean.selection(items, excluding: unticked)
        #expect(selected.count == 230 - 6 - 3)
        #expect(!selected.contains("c194-0") && !selected.contains("c195-0") && !selected.contains("c196-0"))
        let row = groups[196]
        let removal = DuplicateRemoval.plan(members: row.members, keeper: row.members[0], traits: traits)
        #expect(DuplicateProtection.keptLine(removal.kept, namingAlbums: true) == "1 kept: in album Client")
    }

    /// AC-L2: gaps 0.6 / 0.1 / 0.3 sort 0.6, 0.3, 0.1.
    @Test func easiestFirstOrdersByScoreGap() {
        func group(_ id: String) -> DuplicateGroup {
            DuplicateGroup(members: [photo(id + "1"), photo(id + "2")], kind: .similar)
        }
        let gaps = ["a1": 0.6, "b1": 0.1, "c1": 0.3]
        let sorted = DuplicateReview.sorted([group("a"), group("b"), group("c")], by: .easiestFirst,
                                            freeBytes: { _ in 0 }, scoreGap: { gaps[$0.id] ?? 0 })
        #expect(sorted.map(\.id) == ["a1", "c1", "b1"])
    }

    @Test func scoreGapReadsTheMeasures() {
        let a = photo("a"), b = photo("b")
        let group = DuplicateGroup(members: [a, b], kind: .similar)
        let sharpVsSoft: [String: DuplicateQualityScore] = ["a": .init(sharpness: 1000), "b": .init(sharpness: 400)]
        #expect(abs(DuplicateReview.scoreGap(group, keeper: a, scores: sharpVsSoft) - 0.24) < 0.001)
        #expect(DuplicateReview.scoreGap(group, keeper: a, scores: [:]) == 0)
        #expect(DuplicateReview.scoreGap(DuplicateGroup(members: [a, b], kind: .exact), keeper: a, scores: [:]) == 1)
    }
}

/// FS-06.06 §14.5 — Suggested picks: only groups whose keeper is clearly better.
struct SuggestedPicksTests {
    private func photo(_ id: String, size: Int, favorite: Bool = false) -> HashedPhoto {
        HashedPhoto(assetId: id, hash: PerceptualHash(bits: 0), width: 4000, height: 3000, fileSize: size,
                    creationDate: 1_700_000_000, isFavorite: favorite)
    }

    private func score(_ sharpness: Double) -> DuplicateQualityScore {
        var score = DuplicateQualityScore()
        score.sharpness = sharpness
        return score
    }

    /// AC-I11 (review 2026-11-16: the rule the keeper is picked by): sharper
    /// past the tie ratio is clear; within it is a coin flip.
    @Test func measuredWinDecides() {
        let k = photo("k", size: 5_000_000), c = photo("c", size: 5_000_000)
        let group = DuplicateGroup(members: [k, c], kind: .similar)
        #expect(SuggestedPicks.isClear(group, keeper: k, traits: [:], scores: ["k": score(100), "c": score(40)]))
        #expect(!SuggestedPicks.isClear(group, keeper: k, traits: [:], scores: ["k": score(100), "c": score(95)]))
    }

    /// Not measured: a file more than 1% bigger is clear, a size tie is not.
    @Test func unmeasuredNeedsAClearFileRule() {
        let k = photo("k", size: 5_000_000)
        let group = DuplicateGroup(members: [k, photo("c", size: 3_000_000)], kind: .similar)
        #expect(SuggestedPicks.isClear(group, keeper: k, traits: [:], scores: [:]))
        let tie = DuplicateGroup(members: [k, photo("c", size: 4_990_000)], kind: .similar)
        #expect(!SuggestedPicks.isClear(tie, keeper: k, traits: [:], scores: [:]))
    }

    /// AC-I11: ties left out, protected copies never marked, bursts never.
    @Test func itemsSkipTiesProtectedAndBursts() {
        let clear = DuplicateGroup(members: [photo("a", size: 5_000_000), photo("b", size: 2_000_000)], kind: .similar)
        let tie = DuplicateGroup(members: [photo("c", size: 5_000_000), photo("d", size: 4_999_000)], kind: .similar)
        let guarded = DuplicateGroup(members: [photo("e", size: 5_000_000), photo("f", size: 2_000_000, favorite: true),
                                               photo("g", size: 1_000_000)], kind: .similar)
        let burst = DuplicateGroup(members: [photo("h", size: 5_000_000), photo("i", size: 1_000_000),
                                             photo("j", size: 900_000)], kind: .burst)
        let groups = [clear, tie, guarded, burst]
        let traits: [String: DuplicateMemberTraits] = ["g": .init(albums: ["Client"], albumIds: ["a1"])]
        let items = SuggestedPicks.items(groups: groups, keeper: { DuplicateReview.keeper(of: $0.members, traits: traits) },
                                         traits: traits, scores: [:])
        // The favourite f keeps its group; g stays for its album.
        #expect(items.map(\.keeperId) == ["a", "f"])
        #expect(QuickClean.selection(items, excluding: []) == ["b", "e"])
        #expect(items.last?.removal.kept == [.album("Client")])
    }

    // MARK: Duo rows D1, D4, File (2026-12-01)

    /// A photo the check hashed before the index read it has no file name
    /// in its row: the card falls back to the asset's, never shows "—"
    /// when either knows it.
    @Test func fileNameFallsBackToTheAssetsResource() {
        var unread = HashedPhoto(assetId: "u", hash: PerceptualHash(bits: 0), width: 6000, height: 4000,
                                 fileSize: nil, creationDate: nil, isFavorite: false)
        let traits = DuplicateMemberTraits(fileName: "IMG_0042.HEIC", fileSize: 2_400_000)
        #expect(DuplicateReview.fileName(of: unread, traits: traits) == "IMG_0042.HEIC")
        #expect(DuplicateReview.fileSize(of: unread, traits: traits) == 2_400_000)
        #expect(DuplicateReview.fileName(of: unread, traits: nil) == nil)
        unread.originalFilename = "  "
        #expect(DuplicateReview.fileName(of: unread, traits: DuplicateMemberTraits()) == nil)
        var indexed = HashedPhoto(assetId: "i", hash: PerceptualHash(bits: 0), width: 6000, height: 4000,
                                  fileSize: 10_000_000, creationDate: nil, isFavorite: false)
        indexed.originalFilename = "DSC04512.ARW"
        #expect(DuplicateReview.fileName(of: indexed, traits: traits) == "DSC04512.ARW")
        #expect(DuplicateReview.fileSize(of: indexed, traits: traits) == 10_000_000)
    }

    /// The filter is centred only where the bar can never put it under the
    /// title or the buttons: iPad full screen. The Duo inner (951, or 867
    /// beside the rail) puts it after the title; a narrow window gets the band.
    @Test func filterPlacementByWidth() {
        #expect(DuplicatesFilterPlacement.placement(width: 1376, isRegular: true) == .principal)
        #expect(DuplicatesFilterPlacement.placement(width: 1032, isRegular: true) == .principal)
        #expect(DuplicatesFilterPlacement.placement(width: 951, isRegular: true) == .leading)
        #expect(DuplicatesFilterPlacement.placement(width: 867, isRegular: true) == .leading)
        #expect(DuplicatesFilterPlacement.placement(width: 694, isRegular: true) == .band)
        #expect(DuplicatesFilterPlacement.placement(width: 951, isRegular: false) == .band)
        #expect(DuplicatesFilterPlacement.placement(width: 0, isRegular: true) == .principal)
    }

    /// A group shrinks to fit its row down to 150pt; past that it keeps
    /// 150 and scrolls (the cut third photo on the Duo).
    @Test func wideRowTilesFitThenScroll() {
        // Duo inner: 951 − 2×16 margins − 2×12 padding.
        let row: CGFloat = 951 - 32 - 24
        #expect(DuplicateRowLayout.tile(preferred: 174, count: 3, rowWidth: row) == 174)
        let five = DuplicateRowLayout.tile(preferred: 174, count: 5, rowWidth: row)
        #expect(five == 171)
        let nine = DuplicateRowLayout.tile(preferred: 174, count: 9, rowWidth: row)
        #expect(nine == DuplicateRowLayout.minimumTile)
        // A small preferred size is never grown to the minimum.
        #expect(DuplicateRowLayout.tile(preferred: 120, count: 9, rowWidth: row) == 120)
    }

    /// D3: the top group keeps its place when it only lost a photo (new id),
    /// hands it to the next group when it left, to the one above at the end.
    @Test func scrollAnchorFollowsTheGroup() {
        func g(_ ids: String...) -> DuplicateGroup {
            DuplicateGroup(members: ids.map { HashedPhoto(assetId: $0, hash: PerceptualHash(bits: 0), width: 1, height: 1,
                                                          fileSize: 1, creationDate: 1, isFavorite: false) }, kind: .similar)
        }
        let a = g("a1", "a2", "a3"), b = g("b1", "b2"), c = g("c1", "c2")
        #expect(a.id == "a1")
        // a lost a1: same group, new id a2.
        #expect(DuplicateScrollAnchor.next(anchor: "a1", old: [a, b, c], new: [g("a2", "a3"), b, c]) == "a2")
        // b left: c takes its place.
        #expect(DuplicateScrollAnchor.next(anchor: "b1", old: [a, b, c], new: [a, c]) == "c1")
        // c (the last) left: b above it.
        #expect(DuplicateScrollAnchor.next(anchor: "c1", old: [a, b, c], new: [a, b]) == "b1")
        // Nothing changed for the anchor, or no anchor yet.
        #expect(DuplicateScrollAnchor.next(anchor: "b1", old: [a, b, c], new: [b, c]) == "b1")
        #expect(DuplicateScrollAnchor.next(anchor: nil, old: [a, b], new: [b]) == nil)
    }

    // MARK: Duo rows D7, D10, D11 (2026-12-01)

    /// D10, D24: the capture date fits the 150pt tile's value column at the
    /// smallest scale the row allows, in the regions where it did not
    /// ("11/30/26, 8:47 PM" in en-US, "30.11.26, 20:47" beside "Datum") —
    /// both this year's form ("Nov 30, 8:47 PM") and another year's.
    @Test func factDateFitsTheSmallestTile() {
        // As drawn: the label in .footnote, the value in .footnote with monospaced digits.
        let footnote = UIFont.preferredFont(forTextStyle: .footnote)
        let digits = UIFont.monospacedDigitSystemFont(ofSize: footnote.pointSize, weight: .regular)
        func width(_ text: String, _ font: UIFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }
        // 30 Nov 2026, 20:47 — two-digit day and month, a PM hour with two digits.
        let date = Date(timeIntervalSince1970: 1_796_071_620)
        let thisYear = Date(timeIntervalSince1970: 1_796_071_620 + 86_400)
        let nextYear = Date(timeIntervalSince1970: 1_796_071_620 + 40 * 86_400)
        let utc = TimeZone(identifier: "UTC")!
        // The label in the app's languages (en, vi) and the longest a region could pair it with.
        // "Datum" stands in for a longer label; the app has no German, so it
        // only ever meets a 24-hour region's date — and with en-US's other-year
        // "11/30/26, 8:47 PM" (86pt at 0.75 vs 78) it cannot occur.
        for label in ["Date", "Ngày", "Datum"] {
            let room = DuplicateRowLayout.factValueWidth(tile: DuplicateRowLayout.minimumTile, labelWidth: width(label, footnote))
            for id in ["en_US", "en_GB", "de_DE", "fr_FR", "ja_JP", "vi_VN", "zh_Hans_CN"] {
                for now in [thisYear, nextYear] where !(label == "Datum" && id == "en_US" && now == nextYear) {
                    let text = DuplicateRowLayout.factDate(date, now: now, locale: Locale(identifier: id), timeZone: utc)
                    #expect(width(text, digits) * DuplicateRowLayout.factMinimumScale <= room, "\(id) \(label): \(text) in \(room)pt")
                }
            }
        }
        let us = Locale(identifier: "en_US")
        // This year: no year, the full PM (D24).
        let current = DuplicateRowLayout.factDate(date, now: thisYear, locale: us, timeZone: utc)
        #expect(current.contains("Nov") && current.contains("PM") && !current.contains("26"), "\(current)")
        // Another year: a two-digit year and the full PM, never a lone "p" (D24).
        let older = DuplicateRowLayout.factDate(date, now: nextYear, locale: us, timeZone: utc)
        #expect(older.contains("/26") && older.hasSuffix("PM"), "\(older)")
    }

    /// D7: Stop leaves the step and its count; a step with no count, or
    /// grouping (which cannot stop), leaves nothing.
    @Test func stoppedCheckKeepsItsStepAndCount() {
        let comparing = DuplicatesModel.stoppedCheck(at: .comparing(DuplicateScoringProgress(processed: 72, total: 21_096)))
        #expect(comparing == DuplicatesStoppedCheck(stage: .comparing, processed: 72, total: 21_096))
        let reading = DuplicatesModel.stoppedCheck(at: .reading(DuplicateScanProgress(processed: 1_200, total: 38_000)))
        #expect(reading?.stage == .reading)
        #expect(reading?.processed == 1_200)
        #expect(DuplicatesModel.stoppedCheck(at: .reading(DuplicateScanProgress(processed: 0, total: 0))) == nil)
        #expect(DuplicatesModel.stoppedCheck(at: .grouping) == nil)
        #expect(DuplicatesModel.stoppedCheck(at: nil) == nil)
        #expect(DuplicatesStoppedCheck(stage: .reading, processed: 30, total: 20)?.processed == 20)
    }

    /// D7: Stop with nothing running leaves no note and holds nothing.
    @MainActor @Test func stopWithNothingRunningHoldsNothing() {
        let model = DuplicatesModel(dependencies: AppDependencies.preview())
        // cancelScan also ends the DEBUG demo progress; leave the flag as found.
        let demoStopped = DuplicatesModel.isDemoProgressStopped
        defer { DuplicatesModel.isDemoProgressStopped = demoStopped }
        model.cancelScan()
        #expect(model.stoppedCheck == nil)
        #expect(!model.holdsCheckAgain)
    }

    /// D30: Stop is final. After a user Stop no reload starts the comparing
    /// pass again (every reload goes through `startScoring`); Check Again does.
    @MainActor @Test func stopHoldsScoringUntilCheckAgain() {
        let model = DuplicatesModel(dependencies: AppDependencies.preview())
        let demoStopped = DuplicatesModel.isDemoProgressStopped
        defer { DuplicatesModel.isDemoProgressStopped = demoStopped }
        // Not a user Stop (leaving for a pushed screen): scoring carries on.
        model.startScoring()
        #expect(model.isScoringRunning)
        model.stopScoring()
        #expect(!model.holdsScoring)
        model.startScoring()
        #expect(model.isScoringRunning)
        // The user's Stop: held, and every automatic start is refused.
        model.cancelScan()
        #expect(model.holdsScoring)
        #expect(!model.isScoringRunning)
        model.startScoring()
        #expect(!model.isScoringRunning)
        // Check Again lifts it.
        model.startScan()
        #expect(!model.holdsScoring)
        model.cancelScan()
    }

    /// Round-2 review: what a Stop leaves, by step. The pass reports "0 of
    /// n" (its pending photos, the same denominator as its batches) before
    /// the first batch, so that stop is a comparing step like any other;
    /// grouping and a pass with nothing to do hold nothing and say nothing;
    /// a pass that has not counted yet is held without a note.
    @Test func stopOutcomeByStep() {
        let early = DuplicatesModel.stopOutcome(step: .comparing(DuplicateScoringProgress(processed: 0, total: 37)),
                                                isScoringRunning: true, scoringPending: 37)
        #expect(early.holdsScoring)
        #expect(early.note == DuplicatesStoppedCheck(stage: .comparing, processed: 0, total: 37))
        let reading = DuplicatesModel.stopOutcome(step: .reading(DuplicateScanProgress(processed: 5, total: 9)),
                                                  isScoringRunning: false, scoringPending: nil)
        #expect(reading.holdsScoring && reading.note?.stage == .reading)
        let grouping = DuplicatesModel.stopOutcome(step: .grouping, isScoringRunning: false, scoringPending: nil)
        #expect(!grouping.holdsScoring && grouping.note == nil)
        let nothingToDo = DuplicatesModel.stopOutcome(step: nil, isScoringRunning: true, scoringPending: 0)
        #expect(!nothingToDo.holdsScoring && nothingToDo.note == nil)
        let uncounted = DuplicatesModel.stopOutcome(step: nil, isScoringRunning: true, scoringPending: nil)
        #expect(uncounted.holdsScoring && uncounted.note == nil)
        let idle = DuplicatesModel.stopOutcome(step: nil, isScoringRunning: false, scoringPending: nil)
        #expect(!idle.holdsScoring && idle.note == nil)
        // A count of 0 is never a note ("0 of 0").
        #expect(DuplicatesStoppedCheck(stage: .comparing, processed: 0, total: 0) == nil)
    }

    /// D30 on the Mac, whose model outlives the screen: leaving ends the
    /// visit — the hold and the note go with it.
    @MainActor @Test func endingTheVisitLiftsTheStop() {
        let model = DuplicatesModel(dependencies: AppDependencies.preview())
        let demoStopped = DuplicatesModel.isDemoProgressStopped
        defer { DuplicatesModel.isDemoProgressStopped = demoStopped }
        model.startScoring()
        model.cancelScan()
        #expect(model.holdsScoring)
        model.endVisit()
        #expect(!model.holdsScoring)
        #expect(model.stoppedCheck == nil)
        model.startScoring()
        #expect(model.isScoringRunning)
        model.stopScoring()
    }

    /// D11: the wide rows' caption leaves the album out (the facts name
    /// it); the phone card still says it.
    @Test func wideCaptionLeavesTheAlbumToTheFacts() {
        func photo(_ id: String) -> HashedPhoto {
            HashedPhoto(assetId: id, hash: PerceptualHash(bits: 0), width: 4000, height: 3000,
                        fileSize: 2_000_000, creationDate: 1, isFavorite: false)
        }
        let keeper = photo("k"), copy = photo("c")
        let traits: [String: DuplicateMemberTraits] = ["c": .init(albums: ["On NAS · Shared"], albumIds: ["a"])]
        let phone = DuplicateReview.caption(of: copy, keeper: keeper, members: [keeper, copy], traits: traits)
        #expect(phone.contains { $0.contains("On NAS") })
        let wide = DuplicateReview.caption(of: copy, keeper: keeper, members: [keeper, copy], traits: traits, includesAlbum: false)
        #expect(!wide.contains { $0.contains("On NAS") })
    }
}

import CoreGraphics
import Testing
@testable import ShotDex

/// Video Studio layout metrics shared by every window: lane tiers, the top
/// band, the timeline's drawing helpers. The phone's stack is
/// `VideoPhoneLayoutTests`.
struct VideoStudioLayoutTests {
    /// FS-12.03b §4, AC-8 (lanes): one lane tier per window class. The
    /// Duo's inner display is wide but 669pt short, so it keeps the Duo's
    /// 34/66/40 under a 100pt badge column; the iPad gets 44/104/52 under
    /// its 104pt headers and opens at 70pt a second in landscape, 60 in
    /// portrait. The phone draws its own `Lanes.phone` since its fixed-frame
    /// stack (tools plan task 43); the Duo's cover keeps the Duo's.
    @Test func eachWindowClassGetsItsLaneTier() {
        typealias Lanes = VideoStudioMetrics.Lanes
        for windowClass in VideoStudioWindowClass.allCases {
            let lanes = Lanes.for(windowClass)
            switch windowClass {
            case .phone:
                #expect(lanes == .phone)
                #expect(lanes.transitionChip == 26)
                #expect(lanes.gutterStyle == .glyphs)
            case .duoCover:
                #expect(lanes == .duo, "\(windowClass)")
                #expect(lanes.transitionChip == 22)
                #expect(lanes.gutterStyle == .glyphs)
            case .duoInner:
                #expect([lanes.overlay, lanes.video, lanes.music] == [34, 66, 40])
                #expect(lanes.gutterStyle == .badges)
                #expect(lanes.gutter == 100)
                #expect(lanes.pointsPerSecond == 55)
            case .iPadLandscape:
                #expect(lanes == .desk)
                #expect(lanes.pointsPerSecond == 70)
            case .iPadPortrait:
                #expect([lanes.overlay, lanes.video, lanes.music] == [44, 104, 52])
                #expect(lanes.gutterStyle == .headers)
                #expect(lanes.pointsPerSecond == 60)
            }
        }
        #expect([Lanes.phone.overlay, Lanes.phone.video, Lanes.phone.music] == [40, 80, 46])
        #expect(Lanes.phone.ruler == 33 && Lanes.phone.clipCell == 60)
        // Lanes 37 under the timeline's top, as boards P1/P8 draw them.
        #expect(Lanes.phone.topPadding + Lanes.phone.ruler + Lanes.phone.rulerGap == 37)
        #expect(Lanes.duo.ruler == 33 && Lanes.duo.clipCell == 54)
        #expect(Lanes.desk.ruler == 28 && Lanes.desk.clipCell == 88)
    }

    /// The top band has to hold Back, the read-out and Export beside the
    /// command row on a regular-width window, which the phone's 48pt cannot.
    @Test func theTopBandGrowsWhereItCarriesTheProjectActions() {
        let phone = VideoStudioMetrics.topBandHeight(usesToolRail: false, safeAreaTop: 59)
        let tablet = VideoStudioMetrics.topBandHeight(usesToolRail: true, safeAreaTop: 24)
        #expect(phone == 59, "the phone's band is its safe-area inset")
        #expect(tablet >= 66)
        #expect(tablet > VideoStudioMetrics.topBandHeight(usesToolRail: false, safeAreaTop: 24))
    }

}

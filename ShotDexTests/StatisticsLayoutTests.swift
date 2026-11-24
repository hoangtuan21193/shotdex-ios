import CoreGraphics
import Testing
@testable import ShotDex

/// The Statistics dashboard's columns on a wide screen (FS-21 AC-43, task 6).
struct StatisticsLayoutTests {
    /// 13" landscape with the sidebar pinned: 1048 of content gives three
    /// columns of 328 under an Insights card 1016 wide (1048 less the 16pt
    /// margins).
    @Test func threeColumnsAt1016() {
        let content: CGFloat = 1048
        #expect(StatisticsScreen.columnCount(forWidth: content) == 3)
        #expect(abs(StatisticsScreen.cardWidth(forWidth: content) - 328) <= 1)
        #expect(content - StatisticsScreen.cardSpacing * 2 == 1016)
    }

    /// Never under the 320 floor, never past three, never under two.
    @Test func columnsKeepTheirFloorAndCeiling() {
        for width in stride(from: CGFloat(700), through: 1400, by: 4) {
            let count = StatisticsScreen.columnCount(forWidth: width)
            #expect((2...StatisticsScreen.maximumColumnCount).contains(count))
            if count == 3 {
                #expect(StatisticsScreen.cardWidth(forWidth: width) >= StatisticsScreen.minimumCardWidth)
            }
        }
        // Portrait 13" (1032 with the sidebar laid over) stays at three.
        #expect(StatisticsScreen.columnCount(forWidth: 1032) == 3)
    }
}

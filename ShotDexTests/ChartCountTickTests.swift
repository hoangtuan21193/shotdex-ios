import Testing
@testable import ShotDex

struct ChartCountTickTests {
    @Test func smallCountsTickEveryPhoto() {
        #expect(ChartContentView.countTickStep(largest: 0) == 1)
        #expect(ChartContentView.countTickStep(largest: 2) == 1)
        #expect(ChartContentView.countTickStep(largest: 4) == 1)
    }

    @Test func largerCountsTickOnRoundSteps() {
        #expect(ChartContentView.countTickStep(largest: 7) == 2)
        #expect(ChartContentView.countTickStep(largest: 18) == 5)
        #expect(ChartContentView.countTickStep(largest: 40) == 10)
        #expect(ChartContentView.countTickStep(largest: 1234) == 500)
        #expect(ChartContentView.countTickStep(largest: 55_000) == 20_000)
    }
}

struct ChartCountTicksTests {
    @Test func ticksRunFromZeroPastTheLargest() {
        #expect(ChartContentView.countTicks(largest: 0) == [0, 1])
        #expect(ChartContentView.countTicks(largest: 2) == [0, 1, 2])
        #expect(ChartContentView.countTicks(largest: 7) == [0, 2, 4, 6, 8])
        #expect(ChartContentView.countTicks(largest: 1234) == [0, 500, 1000, 1500])
    }
}

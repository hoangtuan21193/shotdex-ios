import Testing
import UIKit
@testable import ShotDex

/// `Image(systemName:)` draws nothing for a name that is not a symbol, with
/// no warning: the empty cut's chip shipped as a blank white square that way.
@Test func everyTransitionChipGlyphIsARealSymbol() {
    for kind in VideoTransitionKind.allCases {
        #expect(UIImage(systemName: kind.timelineGlyph) != nil, "\(kind): \(kind.timelineGlyph)")
    }
}

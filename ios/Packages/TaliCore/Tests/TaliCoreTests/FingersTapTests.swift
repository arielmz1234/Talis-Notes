import Testing
@testable import TaliCore

struct FingersTapTests {
  private let down = [Pt(100, 100), Pt(160, 140)]

  @Test func aTapWithALittleWobbleIsATap() {
    #expect(FingersTap(down).stillTap(down))
    #expect(FingersTap(down).stillTap([Pt(103, 98), Pt(158, 143)]))
    // Each finger slips about 4 points, both outwards: a quick real tap does that.
    #expect(FingersTap([Pt(1024, 58), Pt(58, 974)]).stillTap([Pt(1027, 55), Pt(55, 977)]))
  }

  /// Each finger moves under 10 points (which UIKit still calls a tap), but together they pinch.
  @Test func aSmallQuickPinchIsNotATap() {
    #expect(!FingersTap(down).stillTap([Pt(107.5, 105), Pt(152.5, 135)]))
    #expect(!FingersTap(down).stillTap([Pt(92.5, 95), Pt(167.5, 145)]))
  }

  @Test func aSlideIsNotATap() {
    #expect(!FingersTap(down).stillTap([Pt(109, 100), Pt(169, 140)]))
  }

  @Test func threeFingersToo() {
    let three = down + [Pt(220, 100)]
    #expect(FingersTap(three).stillTap([Pt(102, 101), Pt(161, 139), Pt(219, 102)]))
    #expect(!FingersTap(three).stillTap([Pt(116, 100), Pt(160, 140), Pt(204, 100)]))
  }
}

import Testing
@testable import TaliCore

struct FingersTapTests {
  private let down = [Pt(100, 100), Pt(160, 140)]

  @Test func aTapWithALittleWobbleIsATap() {
    #expect(FingersTap(down).stillTap(down))
    #expect(FingersTap(down).stillTap([Pt(103, 98), Pt(158, 143)]))
  }

  /// Each finger moves under 10 points (which UIKit still calls a tap), but together they pinch.
  @Test func aSmallQuickPinchIsNotATap() {
    #expect(!FingersTap(down).stillTap([Pt(106, 104), Pt(154, 136)]))
    #expect(!FingersTap(down).stillTap([Pt(94, 96), Pt(166, 144)]))
  }

  @Test func aSlideIsNotATap() {
    #expect(!FingersTap(down).stillTap([Pt(109, 100), Pt(169, 140)]))
  }

  @Test func threeFingersToo() {
    let three = down + [Pt(220, 100)]
    #expect(FingersTap(three).stillTap([Pt(102, 101), Pt(161, 139), Pt(219, 102)]))
    #expect(!FingersTap(three).stillTap([Pt(108, 100), Pt(160, 140), Pt(212, 100)]))
  }
}

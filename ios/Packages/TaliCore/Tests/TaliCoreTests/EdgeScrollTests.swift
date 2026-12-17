import Testing

@testable import TaliCore

struct EdgeScrollTests {
  private let screen = Pt(1000, 800)

  @Test func nothingScrollsAwayFromTheEdges() {
    #expect(EdgeScroll.selection.velocity(at: Pt(500, 400), screen: screen, topClearance: 0) == .zero)
    #expect(EdgeScroll.selection.velocity(at: Pt(131, 669), screen: screen, topClearance: 0) == .zero)
  }

  @Test func eachEdgeScrollsItsOwnWayFasterTheDeeperIn() {
    let s = EdgeScroll.selection
    #expect(abs(s.velocity(at: Pt(500, 735), screen: screen, topClearance: 0).y - 440) < 0.01, "half way into the bottom zone: 0.4 of the fastest")
    #expect(s.velocity(at: Pt(500, 800), screen: screen, topClearance: 0) == Pt(0, 1100))
    #expect(abs(s.velocity(at: Pt(500, 65), screen: screen, topClearance: 0).y + 440) < 0.01)
    #expect(s.velocity(at: Pt(0, 400), screen: screen, topClearance: 0) == Pt(-1100, 0))
    #expect(abs(s.velocity(at: Pt(935, 400), screen: screen, topClearance: 0).x - 440) < 0.01)
    #expect(s.velocity(at: Pt(500, 671), screen: screen, topClearance: 0).y > 1100 * 0.2 - 1, "just inside: already a fifth of the fastest")
  }

  @Test func theTopZoneReachesBelowTheToolbars() {
    // Toolbars down to 160: the zone is 180 deep there, so 150 from the top already scrolls up.
    #expect(EdgeScroll.selection.velocity(at: Pt(500, 150), screen: screen, topClearance: 160).y < 0)
    #expect(EdgeScroll.selection.velocity(at: Pt(500, 150), screen: screen, topClearance: 0).y == 0)
  }

  @Test func aMemoScrollsFromFurtherIn() {
    #expect(EdgeScroll.memo.velocity(at: Pt(500, 660), screen: screen, topClearance: 0).y > 0)
    #expect(EdgeScroll.selection.velocity(at: Pt(500, 660), screen: screen, topClearance: 0).y == 0)
  }

  @Test func aPhoneKeepsRoomInTheMiddle() {
    // 390 across: side zones of 78, not 130.
    let phone = Pt(390, 844)
    #expect(EdgeScroll.selection.velocity(at: Pt(80, 400), screen: phone, topClearance: 0) == .zero)
    #expect(EdgeScroll.selection.velocity(at: Pt(60, 400), screen: phone, topClearance: 0).x < 0)
  }

  @Test func pagesScrollFromTheFingerNearEitherEnd() {
    #expect(EdgeScroll.pages(at: 300, height: 600) == 0)
    #expect(EdgeScroll.pages(at: 111, height: 600) == 0)
    #expect(abs(EdgeScroll.pages(at: 545, height: 600) - 480) < 0.5, "half way in")
    #expect(abs(EdgeScroll.pages(at: 55, height: 600) + 480) < 0.5)
    #expect(EdgeScroll.pages(at: 640, height: 600) == 1200, "past the bottom: full speed")
    #expect(EdgeScroll.pages(at: 130, height: 400) == 0 && EdgeScroll.pages(at: 90, height: 400) < 0, "a short grid: a quarter of it")
  }

  @Test func itScrollsOnlyAfterRestingAtTheEdge() {
    var s = EdgeScroll.selection
    let edge = Pt(500, 800)
    _ = s.step(now: 9.0, at: Pt(500, 600), screen: screen, topClearance: 0)
    #expect(s.step(now: 10.00, at: edge, screen: screen, topClearance: 0) == .zero)
    #expect(s.step(now: 10.05, at: edge, screen: screen, topClearance: 0) == .zero, "still within the wait")
    let moved = s.step(now: 10.13, at: edge, screen: screen, topClearance: 0)
    #expect(moved.y > 0, "after 0.08 s it scrolls")
    #expect(abs(moved.y - 1100 * 0.032) < 0.01, "a late frame scrolls no more than 32 ms' worth")
    #expect(abs(s.step(now: 10.146, at: edge, screen: screen, topClearance: 0).y - 1100 * 0.016) < 0.01)
  }

  @Test func aHardSwipeToAnEdgeDoesNotScroll() {
    var s = EdgeScroll.selection
    var y: Float = 300, t = 1.0
    while y < 790 {
      #expect(s.step(now: t, at: Pt(500, y), screen: screen, topClearance: 0) == .zero)
      y += 30
      t += 0.016
    }
    // Held there a moment before the finger lifts: still part of the swipe.
    let end = t
    while t < end + 0.2 {
      #expect(s.step(now: t, at: Pt(500, 790), screen: screen, topClearance: 0) == .zero)
      t += 0.016
    }
    #expect(s.step(now: end + 0.5, at: Pt(500, 790), screen: screen, topClearance: 0).y > 0, "kept there, it scrolls")
  }

  @Test func pickedUpAtAnEdgeThePageWaitsForItToMove() {
    var s = EdgeScroll.selection
    for i in 0..<60 { #expect(s.step(now: 1 + Double(i) * 0.016, at: Pt(500, 790), screen: screen, topClearance: 0) == .zero) }
  }

  @Test func passingAnEdgeDoesNotScroll() {
    var s = EdgeScroll.selection
    _ = s.step(now: 1.00, at: Pt(500, 790), screen: screen, topClearance: 0)
    _ = s.step(now: 1.10, at: Pt(500, 400), screen: screen, topClearance: 0)
    #expect(s.step(now: 1.20, at: Pt(500, 790), screen: screen, topClearance: 0) == .zero, "the wait starts again once it has left the zone")
  }
}

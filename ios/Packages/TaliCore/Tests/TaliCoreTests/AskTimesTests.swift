import Testing

@testable import TaliCore

@Suite struct AskTimesTests {
  /// Used on every day of [days], with a notebook closed each day.
  private func used(_ days: some Sequence<Int>) -> AskTimes {
    var t = AskTimes()
    for d in days {
      t.used(on: d)
      t.used(on: d)
      t.notebooks += 1
    }
    return t
  }

  @Test func ratingWaitsForRealUse() {
    #expect(!AskTimes().wantsRating(on: 100))
    // Five days in a row is still too soon; a week after the first is fine.
    #expect(!used(100...104).wantsRating(on: 104))
    #expect(used(100...104).wantsRating(on: 107))
    // Opened now and then: not until the fifth day.
    #expect(!used([100, 110, 120, 130]).wantsRating(on: 130))
    #expect(used([100, 110, 120, 130, 140]).wantsRating(on: 140))
  }

  @Test func ratingComesBackMonthsLater() {
    var t = used(100...107)
    t.ratedDay = 107
    #expect(!t.wantsRating(on: 200))
    #expect(t.wantsRating(on: 227))
  }

  @Test func helloComesOnceAndApartFromTheRating() {
    var t = used(100...121)
    #expect(t.wantsHello(on: 121))
    // Ten days of use and fifteen days since the first, both.
    #expect(!used(100...108).wantsHello(on: 200))
    #expect(!used(100...114).wantsHello(on: 114))
    #expect(used(100...115).wantsHello(on: 115))
    t.ratedDay = 118
    #expect(!t.wantsHello(on: 121))
    #expect(t.wantsHello(on: 125))
    t.helloDay = 125
    #expect(!t.wantsHello(on: 400))
    t.ratedDay = nil
    #expect(!t.wantsRating(on: 130))
    #expect(t.wantsRating(on: 132))
  }
}

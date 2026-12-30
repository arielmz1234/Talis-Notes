import Testing
@testable import TaliCore

struct EraserReturnTests {
  private func picked() -> EraserReturn {
    var r = EraserReturn()
    r.pickedWithPencil()
    return r
  }

  @Test func goesBackAWhileAfterErasing() {
    var r = picked()
    #expect(r.due == nil)
    r.began()
    r.ended(erased: true, at: 10)
    #expect(r.due == 10 + EraserReturn.wait)
  }

  @Test func eachPassStartsTheWaitAgain() {
    var r = picked()
    r.began()
    r.ended(erased: true, at: 10)
    r.began()
    #expect(r.due == nil, "never while the eraser is on the page")
    r.ended(erased: true, at: 14)
    #expect(r.due == 14 + EraserReturn.wait)
  }

  @Test func staysUntilSomethingIsErased() {
    var r = picked()
    r.began()
    r.ended(erased: false, at: 10)
    #expect(r.due == nil)
    r.busy(at: 11)
    #expect(r.due == nil)
    r.began()
    r.ended(erased: true, at: 12)
    r.began()
    r.ended(erased: false, at: 13)
    #expect(r.due == 13 + EraserReturn.wait, "a miss after erasing waits again")
  }

  @Test func theToolbarsEraserStays() {
    var r = EraserReturn()
    r.began()
    r.ended(erased: true, at: 10)
    #expect(r.due == nil)
  }

  @Test func scrollingPutsItOff() {
    var r = picked()
    r.ended(erased: true, at: 10)
    r.busy(at: 10.9)
    #expect(r.due == 10.9 + EraserReturn.wait)
  }

  @Test func anotherToolOrItsSettingsCallItOff() {
    var r = picked()
    r.ended(erased: true, at: 10)
    r.cancel()
    #expect(r.due == nil)
    r.ended(erased: true, at: 11)
    #expect(r.due == nil, "hers until the next gesture")
    r.pickedWithPencil()
    r.ended(erased: false, at: 12)
    #expect(r.due == nil, "what was erased before doesn't count")
  }
}

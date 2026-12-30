import Testing
@testable import TaliCore

/// The same cases as Android's `ColorCodeTest`.
struct ColourCodeTests {
  @Test func aColourReadsAsItsCode() {
    #expect(ColourCode.of(0xFF2F_6FE0) == "2F6FE0")
    #expect(ColourCode.of(0xFF00_000A) == "00000A")
  }

  @Test func onlyACodesOwnCharactersAreKept() {
    #expect(ColourCode.typed("#2f6fe0") == "2F6FE0")
    #expect(ColourCode.typed(" 2f 6f-e0 ") == "2F6FE0")
    #expect(ColourCode.typed("colour: #12ab34;") == "12AB34")
    #expect(ColourCode.typed("12ab34ff") == "12AB34")
    #expect(ColourCode.typed("xyz") == "")
    #expect(ColourCode.typed("") == "")
    // Full-width and Arabic digits aren't a code's.
    #expect(ColourCode.typed("１２٣٤") == "")
  }

  @Test func onlyAWholeCodeIsAColour() {
    #expect(ColourCode.colour("2F6FE0") == 0xFF2F_6FE0)
    #expect(ColourCode.colour("000000") == 0xFF00_0000)
    for unfinished in ["", "2", "2F6", "2F6FE"] { #expect(ColourCode.colour(unfinished) == nil) }
    #expect(ColourCode.whole("F0A") == "FF00AA")
    #expect(ColourCode.whole("F0A1") == "F0A1")
  }
}

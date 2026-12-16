import Foundation
import Testing
@testable import TaliCore

/// Android's `FunctionShapeTest`, ported: reading a typed function, editing it, and the curves drawn from it.
struct FunctionShapeTests {
  private func at(_ text: String, _ x: Double) throws -> Double { try MathReader.read(text).get().at(x) }

  @Test func readsWhatSheTypes() throws {
    let cases: [(Double, String, Double)] = [
      (9, "x^{2}", 3), (-9, "−x^{2}", 3), (7, "2x+1", 3), (3 * sin(3.0), "xsinx", 3), (sin(6.0), "sin(2x)", 3), (0.5, "\\f{1}{x}", 2),
      (5.0.squareRoot(), "\\r{}{x+2}", 3), (2, "\\r{3}{x}", 8), (-2, "\\r{3}{x}", -8), (exp(-2.0), "e^{−x}", 2), (log(4.0), "ln(x)", 4),
      (3, "\\l{2}(x)", 8), (2, "log(x)", 100), (4, "\\a{x}", -4), (.pi * 2, "2π", 1), (4, "y=x+1", 3), (4, "f(x)=x+1", 3),
    ]
    for (want, text, x) in cases { #expect(abs(try at(text, x) - want) < 1e-9, "\(text) at \(x)") }
    #expect(try at("\\r{}{x}", -1).isNaN)
  }

  @Test func saysWhatsWrong() {
    #expect(FunctionShape.problem("") == .empty)
    #expect(FunctionShape.problem("x+") == .unfinished)
    #expect(FunctionShape.problem("x^{}") == .unfinished)
    #expect(FunctionShape.problem("(x+1") == .bracket)
    #expect(FunctionShape.problem("x^{2}+y^{2}=1") == .equation)
    #expect(FunctionShape.problem("a+x") == .unknown("a"))
    #expect(FunctionShape.problem("\\r{}{−1−x^{2}}") == .nowhere)
    #expect(FunctionShape.problem("sin(x)") == nil)
  }

  @Test func keysWriteRealMath() {
    let e = MathEditor("")
    e.type("x")
    e.power("2")
    e.type("+")
    e.piece(.fraction())
    e.type("1")
    e.right()
    e.type("x")
    #expect(e.text == "x^{2}+\\f{1}{x}")
    // It reads back as it was written, and backspace takes it apart again.
    #expect(MathEditor(e.text).text == e.text)
    for _ in 0..<20 { e.backspace() }
    #expect(e.text == "")
  }

  @Test func pullingTheStretchDotShowsMoreOfTheAxisAtTheSameScale() {
    for k in FunctionKind.allCases {
      let s = k.create(Pt(0, 0), Pt(120, 100))
      let dot = s.handles()[0]
      // Outwards, whichever side the dot is on.
      let more = s.withHandle(0, Pt(dot.x + (dot.x < s.place.tx ? -12 : 12), dot.y))
      #expect(more.v[0] >= s.v[0], "\(k.id)")
      #expect(abs(s.kx - more.kx) < 1e-4 && abs(s.ky - more.ky) < 1e-4, "\(k.id)")
      #expect(s.place == more.place, "\(k.id): the origin stays")
      // Dropped where it is, nothing creeps.
      #expect(abs(s.withHandle(0, dot).v[0] - s.v[0]) <= s.v[0] * 1e-3, "\(k.id)")
    }
  }

  private func width(_ s: FunctionShape) throws -> Float { try #require(Rect.around(s.curve().joined())).width }

  @Test func wavesHaveAHeightAndAWavelength() throws {
    for k in FunctionKind.allCases where ["fn-sin", "fn-cos", "fn-tan"].contains(k.id) {
      let s = k.create(Pt(0, 0), Pt(200, 60)), hs = s.handles()
      #expect(hs.count == 3)
      let tall = s.withHandle(1, Pt(hs[1].x, hs[1].y - 20))
      #expect(abs(tall.ky) > abs(s.ky))
      let shorter = s.withHandle(2, Pt(s.place.tx + (hs[2].x - s.place.tx) * 0.6, hs[2].y))
      #expect(shorter.v[0] > s.v[0], "more waves in the same length")
      if k.id != "fn-tan" {
        let wide = try width(s)
        #expect(abs(try width(tall) - wide) < 1.5)
        #expect(abs(try width(shorter) - wide) < 1.5)
      }
    }
  }

  private func kind(_ id: String) throws -> FunctionKind { try #require(FunctionKind.allCases.first { $0.id == id }) }

  @Test func jumpsAreNeverJoined() throws {
    #expect(try kind("fn-inverse").create(Pt(0, 0), Pt(100, 100)).curve().count == 2)
    #expect(try kind("fn-tan").create(Pt(0, 0), Pt(100, 100)).curve().count == 3)
    #expect(try #require(FunctionShape.typed("\\f{1}{x}", center: .zero, width: 300)).curve().count == 2)
  }

  @Test func aPeakIsNeverCut() throws {
    for t in ["\\f{x}{x^{2}+1}", "sin(2x)", "3cos(x+1)", "e^{−(x−1)^{2}}"] {
      let s = try #require(FunctionShape.typed(t, center: Pt(300, 200), width: 300))
      for reach: Float in [1, 1.31, 1.79, 2.3] {
        var longer = s
        longer.v = [s.v[0] * reach]
        #expect(longer.curve().filter { $0.count > 1 }.count == 1, "\(t) × \(reach)")
      }
    }
  }

  @Test func aTypedFunctionIsStoredAndTypedAgainInPlace() throws {
    let drawn = try #require(FunctionShape.typed("x^{2}", center: Pt(300, 200), width: 300))
    let g = ShapeGeometry.function(drawn).transformed(.translate(10, 20))
    guard case let .function(s) = g else { return #expect(Bool(false)) }
    let back = try #require(ShapeRow(ShapeRow(geometry: g, pen: "FINELINER", color: -1, size: 2.4).row(id: "f", z: 1)))
    #expect(back.geometry == g)
    let again = try #require(s.retyped("x^{3}"))
    #expect(again.place == s.place && abs(again.kx - s.kx) < 1e-3)
    #expect(s.retyped("x+") == nil)
    #expect(again.handles().count == 1)
  }

  @Test func theScalesNumbersAreRound() {
    let made = [(1, 0), (-2, 1), (5, 3), (1, 6), (15, 7), (10, 7), (2, -1), (-5, -2), (15, -1), (1, -7)].map { AxisScale.round($0.0, $0.1) }
    #expect(made == ["1", "−20", "5000", "1000000", "1.5×10^{8}", "10^{8}", "0.2", "−0.05", "1.5", "10^{−7}"])
    #expect([(2, 4), (-3, 4), (2, 1), (-4, 4)].map { AxisScale.turn($0.0, $0.1) } == ["π/2", "−3π/4", "2π", "−π"])
  }

  /// The steps follow how high the curve goes, stay put as it's pulled, and more of them come in.
  @Test func theScaleFitsTheFunction() throws {
    let plain = try #require(FunctionShape.typed("x^{5}", center: .zero, width: 400))
    let s = try #require(FunctionShape.typed("x^{5}", center: .zero, width: 400, scale: true))
    #expect(plain.marks(2).isEmpty && !s.marks(2).isEmpty)
    #expect(abs(Double(s.ky / s.kx) - 5.0 / 3125) < 1e-6, "all of x⁵ shows")
    let dot = s.handles()[0]
    let longer = s.withHandle(0, Pt(dot.x + 120, dot.y))
    #expect(longer.ky == s.ky && longer.marks(2).count > s.marks(2).count)
    #expect(s.transformed(.scaleAround(.zero, 3)).marks(2).count > s.marks(2).count, "bigger: closer steps")
    #expect(try #require(s.retyped(s.text, scale: false)).marks(2).isEmpty)
    let steps = AxisScale.marks(-3125, 3125, unit: Double(s.ky), turns: false) { _ in 27 }.map { $0.at }
    #expect(steps.filter { $0 > 0 } == [500, 1000, 1500, 2000, 2500, 3000])
  }

  /// What Android writes for a typed function, and one this version doesn't know, kept as they are.
  @Test func readsAndroidsPayload() throws {
    for json in [
      #"{"type":"function","fn":"custom","place":{"tx":40.0,"ty":60.0},"kx":20.0,"ky":-20.0,"v":[5.0],"text":"x^{2}"}"#,
      #"{"type":"function","fn":"custom","place":{"tx":40.0,"ty":60.0},"kx":20.0,"ky":4.0,"v":[5.0],"text":"x^{2}","scale":true}"#,
      #"{"type":"function","fn":"fn-hologram","place":{"tx":40.0,"ty":60.0},"kx":20.0,"ky":-20.0,"v":[5.0]}"#,
    ] {
      let o = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
      let g = try #require(ShapeGeometry.decode(o))
      #expect(g.json as NSDictionary == o as NSDictionary)
    }
  }

  @Test func aDimensionsEndsKeepTheirSize() throws {
    func end(_ length: Float) throws -> Float {
      let paths = ShapeKind.DIMENSION.create(Pt(0, 0), Pt(length, 0)).paths(2)
      return try #require(Rect.around(paths.joined())).height
    }
    #expect(abs(try end(80) - end(600)) < 0.01)
  }
}

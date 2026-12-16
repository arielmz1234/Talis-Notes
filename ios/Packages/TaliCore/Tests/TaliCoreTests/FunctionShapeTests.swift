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
      let more = s.withHandle(0, Pt(dot.x + 12, dot.y))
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
      // (One cycle of tan is too short for its wavelength dot: it comes with the second.)
      #expect(hs.count == (k.id == "fn-tan" ? 2 : 3))
      let tall = s.withHandle(1, Pt(hs[1].x, hs[1].y - 20))
      #expect(abs(tall.ky) > abs(s.ky))
      let long = k.id == "fn-tan" ? s.withHandle(0, hs[0] + Pt(200, 0)) : s
      let length = long.handles()[2]
      let shorter = long.withHandle(2, Pt(s.place.tx + (length.x - s.place.tx) * 0.6, length.y))
      #expect(shorter.v[0] > long.v[0], "more waves in the same length")
      #expect(abs(shorter.handles()[0].x - long.handles()[0].x) < 0.01, "its right end stays")
      if k.id != "fn-tan" { #expect(abs(try width(tall) - width(s)) < 1.5) }
    }
  }

  private func kind(_ id: String) throws -> FunctionKind { try #require(FunctionKind.allCases.first { $0.id == id }) }

  private func box(_ s: FunctionShape) throws -> Rect { try #require(Rect.around(s.curve().joined())) }

  /// sin, cos and tan start at one cycle and only get longer at their right end; sin and cos go down to a quarter.
  @Test func wavesGrowAtOneEnd() throws {
    for (id, cycle) in [("fn-sin", 2 * Float.pi), ("fn-cos", 2 * .pi), ("fn-tan", .pi)] {
      let s = try kind(id).create(Pt(0, 0), Pt(200, 100))
      #expect(abs(s.v[0] - (s.from ?? -99) - cycle) < 1e-3, "\(id)")
      let more = s.withHandle(0, s.handles()[0] + Pt(400, 0))
      #expect(abs(try box(more).left - box(s).left) < 0.05, "\(id): its left end stays")
      #expect(try box(more).right > box(s).right + 350)
      let least = s.withHandle(0, s.handles()[0] + Pt(-900, 0))
      #expect(abs(least.v[0] - (least.from ?? -99) - (id == "fn-tan" ? .pi : .pi / 2)) < 1e-3)
      #expect(least.handles().count == 2 && least.handles()[0].dist(least.handles()[1]) > 24)
      for shape in [s, more, least] {
        for (i, d) in shape.handles().enumerated() { #expect(shape.withHandle(i, d).handles()[i].dist(d) < 0.2, "\(id) \(i)") }
      }
    }
  }

  /// eˣ and e⁻ˣ have a dot at each end, and each moves its own end only.
  @Test func exponentialsHaveADotAtEachEnd() throws {
    var all = [try kind("fn-exp"), try kind("fn-exp-down")].map { $0.create(Pt(0, 0), Pt(200, 200)) }
    for t in ["e^{x}", "2^{−x}", "3e^{x}+1"] { all.append(try #require(FunctionShape.typed(t, center: Pt(300, 200), width: 300))) }
    for s in all {
      let hs = s.handles()
      #expect(hs.count == 2 && hs[1].x < hs[0].x)
      let r = s.withHandle(0, hs[0] + Pt(20, 0)), l = s.withHandle(1, hs[1] + Pt(-20, 0))
      #expect(abs(r.handles()[1].x - hs[1].x) < 0.01 && abs(r.handles()[0].x - hs[0].x - 20) < 0.01)
      #expect(abs(l.handles()[0].x - hs[0].x) < 0.01 && abs(l.handles()[1].x - hs[1].x + 20) < 0.01)
      for d in 0...1 { #expect(s.withHandle(d, hs[d]).handles()[d].dist(hs[d]) < 0.2) }
      // The flat end never changes how high the steep one goes.
      let points = s.curve().flatMap { $0 }
      let flat = points[0].y < points[points.count - 1].y ? r : l
      #expect(abs(try box(flat).top - box(s).top) < 0.1)
      #expect(FunctionShape(json: s.json) == s)
    }
  }

  /// 1/x has a dot at the top of its steep side, which runs further up (and down) without changing how
  /// far it goes sideways.
  @Test func oneOverXIsPulledUpItsSteepSide() throws {
    let s = try kind("fn-inverse").create(Pt(0, 0), Pt(200, 200))
    let hs = s.handles()
    #expect(hs.count == 2)
    #expect(abs(hs[1].y) < 0.1 && hs[1].x < hs[0].x && hs[1].x > 100)
    let up = s.withHandle(1, hs[1] + Pt(0, -100))
    #expect(abs(up.handles()[1].y + 100) < 0.1 && abs(up.handles()[0].x - hs[0].x) < 0.01)
    let ys = up.curve().flatMap { $0 }.map(\.y)
    #expect(abs((ys.min() ?? 0) + 100) < 0.5 && abs((ys.max() ?? 0) - 300) < 0.5)
    let along = up.withHandle(0, hs[0] + Pt(50, 0))
    #expect(abs(along.handles()[1].y + 100) < 0.1)
    for d in 0...1 { #expect(s.withHandle(d, hs[d]).handles()[d].dist(hs[d]) < 0.2) }
    #expect(FunctionShape(json: up.json) == up)
  }

  /// Typed waves do the same, by their own cycle.
  @Test func typedWavesStartAtOneCycle() throws {
    let cases: [(String, Float, Float)] = [
      ("sin(x)", 0, 2 * .pi), ("sin(2x)", 0, .pi), ("3cos(x+1)−2", 0, 2 * .pi), ("sin(πx)", 0, 2), ("tan(x)", -.pi / 2, .pi / 2),
      ("sin(x)+cos(2x)", 0, 2 * .pi), ("xsin(x)", 0, 2 * .pi), ("sin(x°)", 0, 360),
    ]
    for (t, from, to) in cases {
      let s = try #require(FunctionShape.typed(t, center: .zero, width: 300))
      #expect(abs((s.from ?? -99) - from) < 1e-3 && abs(s.v[0] - to) < 1e-3, "\(t)")
    }
    let s = try #require(FunctionShape.typed("sin(x)", center: Pt(300, 200), width: 300))
    let more = s.withHandle(0, s.handles()[0] + Pt(500, 0))
    #expect(abs(try box(more).left - box(s).left) < 0.01)
    #expect(abs(try box(more).height - box(s).height) < 0.1, "as tall as before")
    #expect(try #require(more.retyped("2sin(x)")).v == more.v)
    #expect(abs(try #require(more.retyped("sin(2x)")).v[0] - .pi) < 1e-3)
  }

  /// Ones drawn before this look the same, and from then on only the end she pulls moves.
  @Test func olderOnesKeepTheirLook() throws {
    for (fn, reach, text, right) in [("fn-sin", 2 * Float.pi, "", 2 * Float.pi), ("custom", 2 * .pi, "sin(x)", 2 * .pi), ("fn-exp", 5, "", 3)] {
      let s = FunctionShape(fn: fn, place: .translate(200, 200), kx: 20, ky: 20, v: [reach], text: text)
      let now = try box(s)
      #expect(abs(now.left - (200 - 20 * reach)) < 0.1 && abs(now.right - (200 + 20 * right)) < 0.1, "\(fn)")
      let more = s.withHandle(0, s.handles()[0] + Pt(15, 0))
      #expect(abs(try box(more).left - now.left) < 0.1)
      #expect(abs(more.handles()[0].x - s.handles()[0].x - 15) < 0.1)
    }
  }

  @Test func jumpsAreNeverJoined() throws {
    #expect(try kind("fn-inverse").create(Pt(0, 0), Pt(100, 100)).curve().count == 2)
    #expect(try kind("fn-tan").create(Pt(0, 0), Pt(100, 100)).curve().count == 1)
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
      #"{"type":"function","fn":"fn-sin","place":{"tx":40.0,"ty":60.0},"kx":20.0,"ky":4.0,"v":[7.5],"from":0.0}"#,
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

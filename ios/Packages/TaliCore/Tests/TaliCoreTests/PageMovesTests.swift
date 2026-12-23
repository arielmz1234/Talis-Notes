import Foundation
import Testing
@testable import TaliCore

struct PageMovesTests {
  private let layout = Pages.portrait

  private func ink(_ id: String, y: Float) -> ItemRow {
    let inputs = InkInputs(points: [InkInput(x: 100, y: y, t: 0, pressure: 0.5), InkInput(x: 200, y: y + 10, t: 0.1, pressure: 0.5)])
    return ItemRow(id: id, z: 1, kind: 0, pen: "FINELINER", color: -16_777_216, size: 4, payload: InkCodec.encode(inputs), l: 98, t: y - 2, r: 202, b: y + 12)
  }

  private func text(_ id: String, y: Float) -> ItemRow {
    TextRow(id: id, z: 2, text: "Hi", x: 60, y: y, width: 300, fontSize: 26, color: -16_777_216).row(textHeight: 34)
  }

  private func json(_ r: ItemRow) -> [String: Any] { (try? JSONSerialization.jsonObject(with: r.payload) as? [String: Any]) ?? [:] }

  @Test func everyKindMovesWithItsPage() throws {
    let moved = ink("a", y: 50).translated(5, 100)
    let points = try InkCodec.decode(moved.payload).points
    #expect(points.map(\.y) == [150, 160])
    #expect(points.map(\.x) == [105, 205])
    #expect(moved.t == 148 && moved.l == 103)

    let t = text("t", y: 40).translated(0, 900)
    #expect(TextRow(t)?.y == 940)
    #expect(TextRow(t)?.text == "Hi")

    let pic = ItemRow(
      id: "p", z: 3, kind: 2, pen: nil, color: 0, size: 0,
      payload: Data(#"{"file":"img.jpg","rect":{"left":10,"top":20,"right":110,"bottom":220},"locked":true}"#.utf8), l: 10, t: 20, r: 110, b: 220)
    let r = try #require(json(pic.translated(0, 50))["rect"] as? [String: Any])
    #expect((r["top"] as? NSNumber)?.floatValue == 70)
    #expect((r["bottom"] as? NSNumber)?.floatValue == 270)
    #expect(json(pic.translated(0, 50))["locked"] as? Bool == true)

    let box = ShapeRow(geometry: .ellipse(center: Pt(300, 300), rx: 40, ry: 20, rotation: 0), pen: "FINELINER", color: 0, size: 3, fill: 7).row(id: "s", z: 4)
    let shape = try #require(ShapeRow(box.translated(0, -100)))
    #expect(shape.geometry == .ellipse(center: Pt(300, 200), rx: 40, ry: 20, rotation: 0))
    #expect(shape.fill == 7)
  }

  @Test func aSubjectShapeMovesByItsPlace() throws {
    let row = ItemRow(
      id: "q", z: 1, kind: 1, pen: "FINELINER", color: 0, size: 3,
      payload: Data(#"{"type":"param","template":"pulley","place":{"a":2.0,"d":2.0,"tx":40.0},"w":10,"h":10}"#.utf8), l: 40, t: 0, r: 60, b: 20)
    let o = json(row.translated(10, 30))
    let place = try #require(o["place"] as? [String: Any])
    #expect((place["tx"] as? NSNumber)?.floatValue == 50)
    #expect((place["ty"] as? NSNumber)?.floatValue == 30)
    #expect((place["a"] as? NSNumber)?.floatValue == 2)
    #expect(o["template"] as? String == "pulley")
  }

  @Test func deletingAPageMovesTheOnesAfterUp() {
    let rows = [ink("a", y: 100), ink("b", y: layout.pitch + 100), text("c", y: 2 * layout.pitch + 100)]
    var z: Int64 = 10
    let plan = layout.rearranged(rows, count: 3, order: Pages.withoutPages(3, [1]), newId: { "new" }, nextZ: &z)
    #expect(plan.removed == ["b"])
    #expect(plan.count == 2)
    #expect(plan.written.map(\.id) == ["c"])
    #expect(TextRow(plan.written[0])?.y == layout.pitch + 100)
  }

  @Test func aPageListedTwiceIsCopiedRightAfterIt() throws {
    let rows = [ink("a", y: 100), ink("b", y: layout.pitch + 100)]
    var z: Int64 = 10
    var ids = ["c1"].makeIterator()
    let plan = layout.rearranged(rows, count: 2, order: Pages.withCopies(2, [0]), newId: { ids.next()! }, nextZ: &z)
    #expect(plan.count == 3)
    #expect(plan.removed.isEmpty)
    let copy = try #require(plan.written.first { $0.id == "c1" })
    #expect(try InkCodec.decode(copy.payload).points.first?.y == layout.pitch + 100)
    #expect(copy.z == 11)
    let b = try #require(plan.written.first { $0.id == "b" })
    #expect(try InkCodec.decode(b.payload).points.first?.y == 2 * layout.pitch + 100)
  }

  @Test func deletingEveryPageLeavesOneEmptyPage() {
    var z: Int64 = 0
    let plan = layout.rearranged([ink("a", y: 10)], count: 1, order: [], newId: { "x" }, nextZ: &z)
    #expect(plan.removed == ["a"])
    #expect(plan.count == 1)
  }

  @Test func aBlankPageGoesInAndTheOnesAfterMoveDown() {
    #expect(Pages.withBlank(3, after: 0) == [0, Pages.blank, 1, 2])
    #expect(Pages.withBlank(1, after: 0) == [0, Pages.blank])
    #expect(Pages.withBlank(3, after: 2) == [0, 1, 2, Pages.blank])
    let rows = [ink("a", y: 100), text("b", y: layout.pitch + 100)]
    var z: Int64 = 10
    let plan = layout.rearranged(rows, count: 2, order: Pages.withBlank(2, after: 0), newId: { "x" }, nextZ: &z)
    #expect(plan.count == 3)
    #expect(plan.removed.isEmpty)
    #expect(plan.written.map(\.id) == ["b"])
    #expect(TextRow(plan.written[0])?.y == 2 * layout.pitch + 100)
  }

  @Test func clearingEveryPageKeepsTheVoiceMemos() {
    func memo(_ id: String, y: Float) -> ItemRow {
      ItemRow(id: id, z: 1, kind: MemoRow.kind, pen: nil, color: 0, size: 0, payload: Data("{\"x\":0,\"y\":\(Int(y))}".utf8), l: 0, t: y, r: 40, b: y + 40)
    }
    let far = memo("m2", y: (layout.pitch + 200).rounded())
    var z: Int64 = 0
    let plan = layout.rearranged([ink("a", y: 10), memo("m1", y: 50), ink("b", y: layout.pitch + 10), far], count: 2, order: [], newId: { "x" }, nextZ: &z)
    #expect(plan.removed == ["a", "b"])
    #expect(plan.count == 1)
    #expect(plan.written.map(\.id) == ["m2"])
    #expect(plan.written[0].t == far.t - layout.pitch)
    // One page deleted out of several takes its memos with it, as before.
    #expect(layout.rearranged([memo("m1", y: 50)], count: 2, order: [1], newId: { "x" }, nextZ: &z).removed == ["m1"])
  }

  @Test func aCopiedPagesGroupIsItsOwn() throws {
    var a = ink("a", y: 100)
    a.pen = "FINELINER/G=g"
    var t = TextRow(id: "t", text: "Hi", x: 60, y: 200, width: 300, fontSize: 26, color: -1)
    t.group = "g"
    var n = 0
    var z: Int64 = 10
    let plan = layout.rearranged([a, t.row(textHeight: 34)], count: 1, order: [0, 0], newId: { n += 1; return "n\(n)" }, nextZ: &z)
    #expect(plan.written.count == 2)
    let groups = Set(plan.written.map(\.group))
    #expect(groups.count == 1)
    #expect(groups.first != .some("g") && groups.first != .some(nil))
  }

  @Test func endlessWritingComesOntoThePages() {
    #expect(layout.shiftOntoPages(nil) == .zero)
    #expect(layout.shiftOntoPages(Rect(100, 100, 600, 400)) == .zero)
    let narrow = layout.shiftOntoPages(Rect(-300, -50, 200, 300))
    #expect(narrow.x == (layout.width - 500) / 2 + 300)
    #expect(narrow.y == 110)
    let wide = layout.shiftOntoPages(Rect(-800, 200, 1400, 300))
    #expect(wide.x == 860)
    #expect(wide.y == 0)
  }

  // Which page things go with, and when a notebook gets another page (Android's `PageHomesTest`).

  @Test func whatCrossesTwoPagesGoesWithOne() {
    let end = layout.rect(0).bottom
    let home = PageHomes.of(
      [
        .init("up", end - 300, end + 100), .init("down", end - 100, end + 300), .init("past", 3 * layout.pitch + 50, 3 * layout.pitch + 90),
        // Most of the stroke is hidden past the edge of page 1.
        .init("s", end - 50, end + 600, startY: end - 40),
        .init("a", end - 400, end - 300, group: "g"), .init("b", end + 60, end + 100, group: "g"), .init("c", end + 60, end + 100),
        .init("w", end - 300, end + 200, startY: end - 300), .init("f", end - 90, end + 190, walls: ["w"]), .init("lost", end - 90, end + 190, walls: ["gone"]),
      ], in: layout, count: 3)
    #expect(home == ["up": 0, "down": 1, "past": 2, "s": 0, "a": 0, "b": 0, "c": 1, "w": 0, "f": 0, "lost": 1])
  }

  @Test func aStrokeIsMovedWithThePageItBeganOn() throws {
    let end = layout.rect(0).bottom
    let inputs = InkInputs(points: [InkInput(x: 100, y: end - 40, t: 0, pressure: 0.5), InkInput(x: 120, y: end + 600, t: 0.1, pressure: 0.5)])
    let row = ItemRow(id: "s", z: 1, kind: 0, pen: "FINELINER", color: -1, size: 4, payload: InkCodec.encode(inputs), l: 98, t: end - 42, r: 122, b: end + 602)
    var z: Int64 = 1
    let plan = layout.rearranged([row], count: 2, order: [1, 0], newId: { "x" }, nextZ: &z)
    #expect(plan.count == 2)
    #expect(try InkCodec.decode(plan.written[0].payload).points.first?.y == end - 40 + layout.pitch)
    // Shown on every page it reaches, it goes by its middle.
    #expect(layout.rearranged([row], count: 2, order: [1, 0], between: true, newId: { "x" }, nextZ: &z).written[0].t == row.t - layout.pitch)
  }

  @Test func onlyReachingFurtherDownBringsAPage() {
    let end = layout.rect(2).bottom
    let hanging = Rect(100, end - 300, 400, end + 120)
    #expect(layout.grown(3, added: [hanging], was: []) == 4)
    #expect(layout.grown(3, added: [hanging], was: [hanging]) == 3)
    #expect(layout.grown(3, added: [], was: [hanging]) == 3)
  }
}

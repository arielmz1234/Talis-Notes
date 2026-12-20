import Foundation
import Testing

@testable import TaliCore

/// The same cases as Android's TableShapeTest.
struct TableShapeTests {
  private var table: TableShape { Self.unwrap(ShapeKind.TABLE.create(Pt(100, 100), Pt(400, 250))) }

  private static func unwrap(_ g: ShapeGeometry) -> TableShape {
    guard case let .table(t) = g else { fatalError("not a table") }
    return t
  }

  private func near(_ a: [Float], _ b: [Float]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.01 } }

  @Test func startsThreeByThreeInTheBoxDrawn() {
    #expect(near(table.cols, [100, 100, 100]))
    #expect(near(table.rows, [50, 50, 50]))
    let g = ShapeGeometry.table(table)
    #expect(g.paths(2).count == 5)
    #expect(abs((g.bounds(0)?.left ?? 0) - 100) < 0.3)
    #expect(abs((g.bounds(0)?.bottom ?? 0) - 250) < 0.3)
    #expect(ShapeKind.offered.contains(.TABLE) && !ShapeKind.TABLE.engineering)
  }

  @Test func aLineInsideMovesBetweenItsNeighbours() {
    #expect(near(table.withHandle(0, Pt(230, 90)).cols, [130, 70, 100]))
    // Never past the next line.
    #expect(near(table.withHandle(0, Pt(900, 100)).cols, [190, 10, 100]))
    #expect(near(table.withHandle(4, Pt(0, 180)).rows, [50, 30, 70]))
  }

  @Test func theOutsideLineChangesOnlyTheLast() {
    #expect(near(table.withHandle(2, Pt(460, 100)).cols, [100, 100, 160]))
    #expect(near(table.withHandle(5, Pt(100, 0)).rows, [50, 50, 10]))
  }

  @Test func aLineSettlesWhereTheTwoAreEqual() {
    #expect(near(table.withHandle(0, Pt(230, 100)).dragged(0, to: Pt(203, 100), even: true).cols, [100, 100, 100]))
    #expect(near(table.dragged(2, to: Pt(404, 100), even: true).cols, [100, 100, 100]))
    #expect(near(table.dragged(2, to: Pt(404, 100), even: false).cols, [100, 100, 104]))
  }

  @Test func thePlusAddsAndTakesAway() {
    let right = table.addColumns
    #expect(table.handles()[right] == Pt(400, 175))
    for (x, n) in [(Float(490), 4), (710, 6), (380, 3), (330, 2), (-900, 1), (1e7, TableShape.most)] {
      #expect(table.withHandle(right, Pt(x, 175)).cols.count == n, "\(x)")
    }
    #expect(table.withHandle(table.addRows, Pt(250, 350)).rows.count == 5)
  }

  @Test func whatIsThereStaysPutWhenOneIsAdded() {
    let t = table.withHandle(0, Pt(230, 100))
    let more = t.resized(4, 4)
    #expect(Array(t.handles().prefix(3)) == Array(more.handles().prefix(3)))
    #expect(near(more.cols, [130, 70, 100, 100]))
  }

  @Test func cellsKeepTheirColours() {
    #expect(table.cell(at: Pt(390, 110))! == (0, 2))
    #expect(table.cell(at: Pt(401, 110)) == nil)
    #expect(table.cell(at: Pt(90, 110)) == nil)
    var t = table
    for c in 0...2 { t = t.filled(0, c, 0x5511_2233) }
    t = t.filled(2, 1, 7)
    // The whole first row is coloured, so a new column's first cell is too.
    let wider = t.resized(3, 4)
    #expect(wider.fill(0, 3) == 0x5511_2233)
    #expect(wider.fill(2, 3) == 0)
    #expect(wider.fill(2, 1) == 7)
    let fewer = wider.resized(2, 2)
    #expect(fewer.areas().count == 2)
    #expect(fewer.filled(0, 0, nil).filled(0, 1, nil).fills.isEmpty)
  }

  @Test func turnedAndSavedItStaysTheSameTable() throws {
    let t = table.filled(1, 1, -5).transformed(.rotateAround(Pt(0, 0), 0.7))
    // Every dot dropped where it is changes nothing.
    for (i, p) in t.handles().enumerated() {
      let same = t.withHandle(i, p)
      #expect(near(same.cols, t.cols) && near(same.rows, t.rows))
    }
    let row = ShapeRow(geometry: .table(t), pen: "FINELINER", color: -1, size: 2).row(id: "a", z: 1)
    #expect(ShapeRow(row)?.geometry == .table(t))
    // As Android writes it.
    let android = #"{"type":"table","place":{"tx":10.0,"ty":20.0},"cols":[30.0,40.0],"rows":[15.5],"fills":[-65536,0]}"#
    let o = try JSONSerialization.jsonObject(with: Data(android.utf8)) as? [String: Any]
    #expect(TableShape(json: o ?? [:]) == TableShape(place: .translate(10, 20), cols: [30, 40], rows: [15.5], fills: [-65536, 0]))
  }

  @Test func otherShapesCanMeetItsLines() {
    let s = ShapeGeometry.table(table).snapFeatures()
    #expect(s.points.contains(Pt(200, 100)))
    #expect(s.segments.contains { $0.a == Pt(200, 100) && $0.b == Pt(200, 250) })
  }

  @Test func itsLinesLineUpWithOtherShapes() {
    let box = ShapeGeometry.poly(points: [Pt(236, 400), Pt(300, 400), Pt(300, 450), Pt(236, 450)], closed: true).snapFeatures()
    let s = SnapSession(10)
    let d = ShapeGeometry.table(table).dragging(0, to: Pt(233, 120), snappingTo: [box], s)
    #expect(near(Self.unwrap(d.shape).cols, [136, 64, 100]))
    #expect(!d.guides.isEmpty)
  }

  @Test func aTapFillsTheCellUnlessAShapeLiesOverIt() {
    var t = ShapeRow(id: "t", geometry: .table(table), pen: "FINELINER", color: -1, size: 2)
    t.z = 1
    var box = ShapeRow(id: "b", geometry: .poly(points: [Pt(110, 110), Pt(150, 110), Pt(150, 140), Pt(110, 140)], closed: true), pen: "FINELINER", color: -1, size: 2)
    box.z = 2
    #expect(FillTap.cell(at: Pt(250, 170), in: [t, box])?.shape.id == "t")
    #expect(FillTap.cell(at: Pt(130, 120), in: [t, box]) == nil)
    box.z = 0
    #expect(FillTap.cell(at: Pt(130, 120), in: [t, box])?.row == 0)
    t.locked = true
    #expect(FillTap.cell(at: Pt(250, 170), in: [t]) == nil)
  }

  @Test func closeLinesHideTheirDotsButNotTheOutsideOnes() {
    let g = ShapeGeometry.table(table)
    #expect(SelectionHandles.shown(g, dots: g.handles()).count == 8)
    let small = SelectionHandles.shown(g, dots: g.handles().map { $0 * 0.1 })
    #expect(small.contains(2) && small.contains(5) && small.contains(6) && small.contains(7))
    #expect(!small.contains(1))
  }

  @Test func rubbingAlongALineMergesTheCellsEitherSide() throws {
    let got = table.rubbed(Pt(201, 105), Pt(199, 145), reach: 6)
    #expect(abs((got["v:0:0"] ?? 0) - 40) < 0.5)
    #expect((got["v:0:0"] ?? 0) >= table.rubNeeded("v:0:0"))
    let t = try #require(table.mergedAcross("v:0:0"))
    #expect(t.merges == [[0, 0, 1, 2]])
    // The line between them is gone in the top row only.
    #expect(t.hidesColumnLine(0, 0) && !t.hidesColumnLine(0, 1))
    let line = try #require(t.paths().first { $0.count == 2 && $0.allSatisfy { abs($0.x - 200) < 0.01 } })
    #expect(abs(min(line[0].y, line[1].y) - 150) < 0.01)
    // Tapping either half finds the merged cell.
    let cell = t.cell(at: Pt(280, 120))
    #expect(cell?.row == 0 && cell?.col == 0)
  }

  @Test func crossingALineMergesNothing() {
    #expect(table.rubbed(Pt(150, 120), Pt(250, 126), reach: 6).isEmpty)
  }

  @Test func mergesStayRectangles() throws {
    let t = try #require(table.mergedAcross("v:0:0")?.mergedAcross("h:0:1"))
    #expect(t.merges == [[0, 0, 2, 2]])
  }

  @Test func aMergedCellIsFilledWholeAndSplitsBack() throws {
    let t = try #require(table.mergedAcross("v:0:0")).filled(0, 1, -65536)
    let areas = t.areas()
    #expect(areas.count == 1)
    #expect(abs((areas.first?.outline.map(\.x).max() ?? 0) - 300) < 0.01)
    let split = try #require(t.splitAlong([Pt(200, 102), Pt(201, 125), Pt(200, 148)], reach: 6))
    #expect(split.merges.isEmpty)
    // A line drawn somewhere else splits nothing.
    #expect(t.splitAlong([Pt(250, 102), Pt(250, 148)], reach: 6) == nil)
  }

  @Test func mergesSurviveSavingAndAndroidsLoad() throws {
    let t = try #require(table.mergedAcross("v:0:0"))
    #expect(TableShape(json: t.json)?.merges == t.merges)
    #expect(TableShape(json: table.json)?.merges == [])
    // As Android writes it; a merge reaching past the table is dropped.
    let android = #"{"type":"table","place":{"tx":0.0},"cols":[30,40],"rows":[15,15],"merges":[[0,0,2,1],[0,1,3,1]]}"#
    let o = try JSONSerialization.jsonObject(with: Data(android.utf8)) as? [String: Any]
    #expect(TableShape(json: o ?? [:])?.merges == [[0, 0, 2, 1]])
  }

  @Test func fewerRowsKeepWhatsLeftOfAMerge() throws {
    let t = try #require(table.mergedAcross("h:0:0")?.mergedAcross("h:1:0"))
    #expect(t.merges == [[0, 0, 3, 1]])
    #expect(t.resized(2, 3).merges == [[0, 0, 2, 1]])
    #expect(t.resized(1, 3).merges.isEmpty)
  }
}

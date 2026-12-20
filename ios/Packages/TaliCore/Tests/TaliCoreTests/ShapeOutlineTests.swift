import Foundation
import Testing

@testable import TaliCore

/// Shapes are drawn with sharp corners: a closed outline goes all the way round with no ends, open
/// lines keep their ends (Android's `ShapeOutlineTest`).
struct ShapeOutlineTests {
  private let black = Int32(bitPattern: 0xFF00_0000)

  @Test func aRectangleIsOneClosedLineWithFourCorners() throws {
    let box = ShapeGeometry.poly(points: [Pt(0, 0), Pt(100, 0), Pt(100, 60), Pt(0, 60)], closed: true)
    let pieces = ShapeRow(geometry: box, pen: "FINELINER", color: black, size: 4).outlinePieces
    #expect(pieces.count == 1)
    let piece = try #require(pieces.first)
    #expect(piece.closed)
    #expect(piece.points.count == 4)
  }

  @Test func aLineStaysOpen() {
    let line = ShapeGeometry.line(a: Pt(0, 0), b: Pt(100, 0), arrowStart: false, arrowEnd: false, ticks: false)
    let pieces = ShapeRow(geometry: line, pen: "FINELINER", color: black, size: 4).outlinePieces
    #expect(pieces.count == 1 && !pieces[0].closed && pieces[0].points.count == 2)
  }

  @Test func aDashedOutlineIsOpenPieces() {
    let box = ShapeGeometry.poly(points: [Pt(0, 0), Pt(300, 0), Pt(300, 200), Pt(0, 200)], closed: true)
    let pieces = ShapeRow(geometry: box, pen: "FINELINER", color: black, size: 4, line: "LONG_DASH").outlinePieces
    #expect(pieces.count > 4)
    #expect(pieces.allSatisfy { !$0.closed })
  }

  @Test func aSquareCornersTipReachesOutAlongTheDiagonal() throws {
    // A right angle: the miter's tip is half the thickness times √2 out from the corner.
    let tip = try #require(ShapeOutline.miterTip(Pt(0, 100), Pt(0, 0), Pt(100, 0), half: 5))
    #expect(abs(tip.x + 5) < 0.001 && abs(tip.y + 5) < 0.001)
    // A very sharp corner is cut flat instead.
    #expect(ShapeOutline.miterTip(Pt(-100, 3), Pt(0, 0), Pt(-100, -3), half: 5) == nil)
    #expect(ShapeOutline.cornerReach(size: 4) == 6)
  }

  @Test func aCircleBendsSmoothlyAndARectangleKeepsItsCorners() throws {
    let circle = ShapeGeometry.ellipse(center: Pt(0, 0), rx: 200, ry: 200, rotation: 0)
    let round = try #require(ShapeRow(geometry: circle, pen: "FINELINER", color: black, size: 4).outlinePieces.first)
    #expect(round.points.count >= ShapeOutline.smoothMinPoints)
    #expect(ShapeOutline.smoothBends(round).allSatisfy { $0 })
    let box = ShapeGeometry.poly(points: [Pt(0, 0), Pt(100, 0), Pt(100, 60), Pt(0, 60)], closed: true)
    let square = try #require(ShapeRow(geometry: box, pen: "FINELINER", color: black, size: 4).outlinePieces.first)
    #expect(ShapeOutline.smoothBends(square).allSatisfy { !$0 })
    // A star's points stay sharp even with many of them.
    #expect(!ShapeOutline.gentle(Pt(-10, 0), Pt(0, 0), Pt(-10, 3)))
  }
}

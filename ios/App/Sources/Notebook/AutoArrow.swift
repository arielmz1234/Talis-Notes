import PencilKit
import TaliCore
import UIKit

/// Auto arrow (Android 1.0.34, `NoteCanvasView.autoArrow`; a switch at the top of the Shapes
/// panel, off unless turned on): an arrow drawn by hand with a pen becomes a clean arrow shape as
/// the pen lifts, with no hold. One stroke (the line, then its head without lifting) or two (the
/// line and its head in either order, with the same pen and colour, the second lifted less than
/// three seconds after the first). The rules are `TaliCore.AutoArrow`'s. What was drawn is kept
/// first, as its own undo steps; the swap for the arrow is one more, so one Undo brings back the
/// arrow exactly as drawn. The arrow isn't picked up: it stays on the page as if just drawn.
struct AutoArrowState {
  /// The stroke just written (a short one: a line or a head, never a page of writing), its pen and
  /// when the pen lifted: with the next one, it may be a line and its head.
  var last: (id: String, points: [Pt], pen: PenSlot, lifted: Date)?
}

/// The head length of the last auto arrow, kept while the app runs (any notebook): arrows drawn alike come out alike.
@MainActor
enum AutoArrowMemory {
  static var lastHead: Float?
}

extension NoteCanvas.Coordinator {
  /// Any other stroke, an undo or a redo: the stroke that was waiting for its other half isn't any more.
  func forgetArrowLine() { arrows.last = nil }

  /// The stroke [s] was just kept, and the pen lifted from it at [lifted]. True when it, or it and
  /// the stroke before it, became an arrow. As on Android, the stroke is looked at as it was kept
  /// (smoothed): alone first, then with the one before it.
  func autoArrow(after s: InkStroke, pen: PenSlot, lifted: Date) -> Bool {
    let before = arrows.last
    arrows.last = nil
    let pts = s.inputs.points.map { Pt($0.x, $0.y) }
    guard ShapeSettings.autoArrow, !parent.viewOnly, !pen.type.isHighlighter, pts.count >= 2 else { return false }
    var drawn: [PageItem] = [.ink(s)]
    // Zoomed in, an arrow counts by how big it looks (see `AutoArrow.unit`).
    let unit = AutoArrow.unit(zoom: zoom)
    var found = AutoArrow.oneStroke(pts, unit: unit)
    if found == nil, let prev = before, prev.pen.id == pen.id, prev.pen.color == pen.color,
      lifted.timeIntervalSince(prev.lifted) < AutoArrow.wait, let first = stored.first(where: { $0.stroke.id == prev.id })?.stroke,
      let pair = AutoArrow.pair(prev.points, pts, unit: unit)
    {
      found = pair
      drawn = [.ink(first), .ink(s)]
    }
    guard let found else {
      if pts.count <= AutoArrow.mostPoints { arrows.last = (s.id, pts, pen, lifted) }
      return false
    }
    let made = AutoArrow.shape(found, last: AutoArrowMemory.lastHead, unit: unit)
    AutoArrowMemory.lastHead = made.head
    // The pen's colour, width and line style, as a stroke held into a shape takes them.
    var shape = ShapeRow(geometry: made.geometry, pen: pen.type.rawValue, color: pen.color, size: pen.size, line: pen.lineStyle.rawValue)
    shape.id = newId()
    shape.z = topZ + 1
    shapeZ = max(shapeZ, shape.z)
    forgetCircle()
    // An undo step of its own: the stroke was kept a moment ago in this same turn of the run loop,
    // and the undo manager would make one step of the two, so Undo took the arrow and the stroke together.
    if let undo = canvas?.undoManager, undo.groupingLevel > 0 {
      undo.endUndoGrouping()
      undo.beginUndoGrouping()
    }
    commit(remove: drawn, add: [.shape(shape)])
    // The hand-drawn ink stays until the page shows the arrow, in one frame (see OwnInk's `hand`).
    // Not picked up and no haptic (Android 1.0.34): it's an ordinary arrow, picked up like anything else.
    return true
  }
}

/// A straight line drawn along a hidden line inside a table's merged cell splits the cell there again
/// (Android's `splitTable`; the rules are `TableShape.splitAlong`).
extension NoteCanvas.Coordinator {
  /// How far from a hidden table line a line drawn to split it may wander (points on screen).
  private static let tableSplitReach: Float = 10

  /// The stroke [s] was just kept: true when it split a merged cell (and so isn't kept as writing).
  func splitTable(after s: InkStroke, pen: PenSlot) -> Bool {
    let pts = s.inputs.points.map { Pt($0.x, $0.y) }
    guard !parent.viewOnly, !pen.type.isHighlighter, pts.count >= 2, let area = TaliCore.Rect.around(pts) else { return false }
    let reach = max(Self.tableSplitReach / zoom, pen.size)
    for shape in shapes where !shape.locked {
      guard let table = shape.table, let box = shape.geometry.bounds(shape.size), box.outset(reach).intersects(area),
        let split = table.splitAlong(pts, reach: reach)
      else { continue }
      var new = shape
      new.geometry = .table(split)
      forgetArrowLine()
      // An undo step of its own, as an auto arrow is (the stroke was kept a moment ago in this same turn).
      if let undo = canvas?.undoManager, undo.groupingLevel > 0 {
        undo.endUndoGrouping()
        undo.beginUndoGrouping()
      }
      commit(remove: [.ink(s), .shape(shape)], add: [.shape(new)])
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      return true
    }
    return false
  }
}

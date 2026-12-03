import PencilKit
import TaliCore
import UIKit

/// How the highlighter is drawn: by the notebook, as a filled outline (InkLook), not by PencilKit.
enum HighlightLook {
  /// Strokes the notebook fills itself rather than PencilKit drawing them.
  static func drawnByNotebook(_ s: InkStroke) -> Bool { s.pen.isHighlighter && InkLook(pen: s.pen, line: s.line, square: s.square) != nil }

  /// The outline [s] is filled with, kept to [mask] (its page) as `pkStroke` keeps it.
  static func outline(_ s: InkStroke, mask: UIBezierPath?) -> CGPath? {
    guard let look = InkLook(pen: s.pen, line: s.line, square: s.square) else { return nil }
    let at = s.drawnPoints.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
    guard !at.isEmpty else { return nil }
    var shape = look.outline(size: CGFloat(s.size), points: at)
    if let mask, !mask.bounds.contains(shape.boundingBoxOfPath) { shape = shape.intersection(mask.cgPath) }
    return shape
  }

  /// The colour PencilKit would draw [s] in: on dark paper, its own dark form of the colour.
  static func colour(_ s: InkStroke, dark: Bool) -> CGColor {
    let c = UIColor(argb: s.color)
    return (dark ? PKInkingTool.convertColor(c, from: .light, to: .dark) : c).cgColor
  }
}

/// Every stroke put into the canvas's drawing from here, by what it looks like there, with how the
/// page draws it. The key carries the stroke's width as well as its path: Undo puts back a stroke as
/// it was before it was made thicker, under the same path.
struct InkTable {
  struct Key: Hashable {
    let stroke: NoteCanvas.Coordinator.StrokeKey
    let start: CGFloat
    let middle: CGFloat
    let ink: String

    init(_ pk: PKStroke) {
      stroke = NoteCanvas.Coordinator.StrokeKey(pk)
      let path = pk.path
      start = path.first?.size.width ?? 0
      middle = path.count > 0 ? path[path.count / 2].size.width : 0
      ink = pk.ink.inkType.rawValue
    }
  }

  var byKey: [Key: PageInk] = [:]
}

extension NoteCanvas.Coordinator {
  /// Strokes the notebook fills itself (see HighlightLook).
  static func drawnByNotebook(_ s: InkStroke) -> Bool { HighlightLook.drawnByNotebook(s) }

  /// [s] as it goes into the canvas's drawing: hidden there (the page draws all the writing, see
  /// InkStack.swift), and remembered with how the page draws it.
  func canvasStroke(_ s: InkStroke) -> PKStroke {
    let shown = PageInk(s, mask: mask(for: s))
    var pk = shown.pk
    pk.mask = Self.hidden
    inkTable.byKey[InkTable.Key(pk)] = shown
    return pk
  }

  /// How the page draws [pk], a stroke of the canvas's drawing.
  func pageInk(for pk: PKStroke) -> PageInk? {
    let found = inkTable.byKey[InkTable.Key(pk)] ?? stored.first { $0.key == StrokeKey(pk) }.map { PageInk($0.stroke, mask: mask(for: $0.stroke)) }
    guard let found else {
      // Not one of ours (PencilKit's own form, back with its undo): drawn as it is.
      guard !Self.isHidden(pk) else { return nil }
      let s = InkStroke.from(pk, pen: currentPen, id: "pk-\(StrokeKey(pk).hashValue)", z: Int64.max / 2)
      return PageInk(s, pk: pk, mask: pk.mask)
    }
    guard pk.transform != .identity else { return found }
    let t = pk.transform
    let s = found.stroke.transformed(Affine(a: Float(t.a), b: Float(t.b), c: Float(t.c), d: Float(t.d), tx: Float(t.tx), ty: Float(t.ty)))
    return PageInk(s, mask: mask(for: s))
  }

  /// [d] with every stroke as the page shows it, for pictures of the page drawn from the drawing
  /// (the fill's walls).
  func visibleDrawing(_ d: PKDrawing) -> PKDrawing {
    PKDrawing(strokes: d.strokes.map { pk in
      guard Self.isHidden(pk), let shown = pageInk(for: pk) else { return pk }
      return shown.pk
    })
  }

  /// The page draws the writing in [d] (the canvas's drawing when not given): only where it changed
  /// is drawn again.
  /// Returns the area (world units) whose writing changed, if any.
  @discardableResult
  func refreshInk(_ d: PKDrawing? = nil) -> CGRect? {
    guard let canvas, let pages else { return nil }
    let strokes = (d ?? canvas.drawing).strokes
    var next: [PageInk] = []
    next.reserveCapacity(strokes.count)
    for pk in strokes {
      if let e = pageInk(for: pk) { next.append(e) }
    }
    let old = pages.pages.under.ink
    var was = Dictionary(old.map { ($0.stroke.id, $0) }, uniquingKeysWith: { a, _ in a })
    var area: CGRect?
    var same = old.count == next.count
    for (i, e) in next.enumerated() {
      if same, old[i].stroke.id != e.stroke.id { same = false }
      if let o = was.removeValue(forKey: e.stroke.id) {
        if o.box != e.box || o.stroke != e.stroke {
          area = joined(area, joined(o.box, e.box))
          same = false
        }
      } else {
        area = joined(area, e.box)
        same = false
      }
    }
    for o in was.values { area = joined(area, o.box) }
    if same, area == nil { return nil }
    pages.pages.under.ink = next
    redrawPage(area, writingOnly: true)
    return area
  }
}

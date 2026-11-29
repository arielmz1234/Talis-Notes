import PencilKit
import TaliCore
import UIKit

/// Writing and the page's other things in one stack, as Android draws them. The page draws all of
/// it (PageTiles.swift); PencilKit keeps the writing in its drawing, so everything that works on the
/// drawing (erasing, picking up, undo) is unchanged, but shows none of it: each stroke there is
/// hidden behind an empty mask. PencilKit drew its writing again whenever its drawing was set or the
/// zoom changed, and in its own time: the writing went soft while a zoom was held, was seen loading,
/// and was in two places or none for a moment whenever something moved between it and the page.
extension NoteCanvas.Coordinator {
  /// The mask that hides a stroke from PencilKit: a speck far off the paper (an empty mask is taken as none).
  static let hiddenSpot = CGRect(x: -100_000, y: -100_000, width: 1, height: 1)
  static let hidden = UIBezierPath(rect: hiddenSpot)

  static func isHidden(_ pk: PKStroke) -> Bool { pk.mask.map { $0.bounds == hiddenSpot } ?? false }

  /// Makes sure PencilKit shows none of the writing (a stroke back from its own undo shows), and
  /// the page draws it as the drawing has it.
  func restack() {
    guard let canvas else { return }
    let strokes = canvas.drawing.strokes
    if strokes.contains(where: { !Self.isHidden($0) }) {
      let next = strokes.map { pk -> PKStroke in
        guard !Self.isHidden(pk) else { return pk }
        // Remembered first, so the page still knows how to draw it.
        if let shown = pageInk(for: pk) {
          var h = pk
          h.mask = Self.hidden
          inkTable.byKey[InkTable.Key(h)] = shown
          return h
        }
        var h = pk
        h.mask = Self.hidden
        return h
      }
      let was = loading
      loading = true
      canvas.undoManager?.disableUndoRegistration()
      setDrawing(PKDrawing(strokes: next))
      canvas.undoManager?.enableUndoRegistration()
      loading = was
      return
    }
    refreshInk()
  }
}

import PencilKit
import TaliCore
import UIKit

/// How the highlighter is drawn: as a filled outline (InkLook).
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

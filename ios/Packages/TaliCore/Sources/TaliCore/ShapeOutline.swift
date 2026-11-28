import Foundation

/// A shape's outline as drawn (Android's `ShapeOutline`): vector lines with sharp, mitred corners,
/// like a ruler and a technical pen. Drawn with round joins, every corner of a rectangle was rounded
/// on the outside (the owner, 28 Nov 2026; Android fixed the same in 1.0.30). Open lines keep round
/// ends, as before; closed outlines have no ends at all.
public enum ShapeOutline {
  /// Corners sharper than this (the miter's length against the line's thickness) are cut flat.
  public static let miterLimit: Float = 4

  /// One line of the outline: [points] in order, [closed] when it comes back to its start.
  public struct Piece: Sendable, Equatable {
    public var points: [Pt]
    public var closed: Bool

    public init(points: [Pt], closed: Bool) {
      self.points = points
      self.closed = closed
    }
  }

  /// How far a mitred corner can reach past the line's own half thickness, at most: drawn areas
  /// that hold a shape grow by this much so its corners aren't cut off.
  public static func cornerReach(size: Float) -> Float { (miterLimit - 1) * size / 2 }

  /// The outer tip of the mitred corner at [v] (coming from [a], going to [c]) on a line [half]
  /// thick either side, or nil when it's cut flat or there's no corner (Android's `miterTip`).
  public static func miterTip(_ a: Pt, _ v: Pt, _ c: Pt, half: Float) -> Pt? {
    let u = (v - a).normalized(), w = (c - v).normalized()
    if u == .zero || w == .zero { return nil }
    let cos = u.x * w.x + u.y * w.y
    let ratio = (2 / max(1 + cos, 1e-6)).squareRoot()
    if ratio > miterLimit { return nil }
    let out = (u - w).normalized()
    if out == .zero { return nil }
    return v + out * (half * ratio)
  }
}

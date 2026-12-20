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

  /// Pieces with at least this many points are sampled curves (circles, arcs, curves, functions),
  /// whose gentle bends are drawn smooth (Android's `SMOOTH_MIN_POINTS`).
  public static let smoothMinPoints = 12

  /// A turn of less than this at a point is part of a curve, not a corner (Android's `SMOOTH_TURN_DEG`).
  public static let smoothTurnDegrees: Float = 25

  /// Whether the line turns only a little at [v] (coming from [a], going on to [c]): drawn as a curve
  /// through the middles of its two sides, so a circle never shows straight sides however far it's
  /// zoomed in; a rectangle's or a star's corners stay sharp.
  public static func gentle(_ a: Pt, _ v: Pt, _ c: Pt) -> Bool {
    let u = (v - a).normalized(), w = (c - v).normalized()
    if u == .zero || w == .zero { return true }
    return u.x * w.x + u.y * w.y > Float(cos(Double(smoothTurnDegrees) * .pi / 180))
  }

  /// For each point of [piece], whether it's drawn as a smooth bend (none in a short piece, and never
  /// an open line's ends).
  public static func smoothBends(_ piece: Piece) -> [Bool] {
    let pts = piece.points, n = pts.count
    guard n >= smoothMinPoints else { return Array(repeating: false, count: n) }
    return (0..<n).map { i in
      if !piece.closed && (i == 0 || i == n - 1) { return false }
      return gentle(pts[(i - 1 + n) % n], pts[i], pts[(i + 1) % n])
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

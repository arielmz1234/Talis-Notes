import Foundation

/// Tells a tap with two or three fingers (undo, redo) from the start of a pinch or a slide, as the
/// Android app does: once every finger is down, their middle and how far apart they are may only
/// move a little (the owner, 12 Dec 2026: a quick pinch to zoom out sometimes undid the last stroke).
public struct FingersTap: Sendable {
  /// How far a finger may wander in a tap, in points (Android's touch slop).
  public static let slop: Float = 8
  /// How much the zoom may have changed since the first finger landed (less than this can't be seen).
  public static let zoomSlop = 0.02

  private let middle: Pt
  private let spread: Float

  /// [fingers]: where they all are as the last one lands.
  public init(_ fingers: [Pt]) { (middle, spread) = Self.measure(fingers) }

  public func stillTap(_ fingers: [Pt]) -> Bool {
    let (m, s) = Self.measure(fingers)
    return hypotf(m.x - middle.x, m.y - middle.y) <= Self.slop && abs(s - spread) <= Self.slop
  }

  /// Their middle, and how far from it they are on average (Android's `focusAndSpan`).
  private static func measure(_ p: [Pt]) -> (Pt, Float) {
    guard !p.isEmpty else { return (Pt(0, 0), 0) }
    let m = Pt(p.map(\.x).reduce(0, +) / Float(p.count), p.map(\.y).reduce(0, +) / Float(p.count))
    return (m, p.map { hypotf($0.x - m.x, $0.y - m.y) }.reduce(0, +) / Float(p.count))
  }
}

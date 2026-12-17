import Foundation

/// Scrolling the page while something is carried to a screen edge (Android's `edgeVelocity` and
/// `edgeStep`): nothing outside the edge zones, then from a definite start, faster the deeper into a
/// zone it goes (`ramp`), judged by where the finger or pen is,
/// and only once it has rested there a moment (passing an edge on the way somewhere doesn't scroll).
public struct EdgeScroll: Sendable {
  /// How close to an edge, in screen points, the carried thing starts the page scrolling.
  public var zone: Float
  /// How long it must rest in a zone first, in seconds.
  public var dwell: Double
  /// How long after a quick move the carried thing must have been slow, in seconds (0: no matter). A
  /// hard swipe that ends near an edge isn't a wish to scroll: it slid the notebook a long way (the
  /// owner, 5 Dec 2026).
  public var settle: Double
  private var since: Double?
  private var from: Pt?
  private var mark: (at: Pt, time: Double) = (.zero, 0)
  private var quickAt = -Double.infinity
  private var carried = false
  private var lastFrame: Double?

  /// A picked-up selection, and a voice memo: a deeper zone and a shorter wait for the memo (it's a
  /// small button, held by a fingertip).
  public static let selection = EdgeScroll(zone: 130, dwell: 0.08, settle: 0.25)
  public static let memo = EdgeScroll(zone: 150, dwell: 0.06)

  /// The fastest scroll, deep in a zone, in points per second.
  public static let fastest: Float = 1100
  /// No zone is more than this share of the screen across (a phone keeps room in the middle).
  public static let zoneShare: Float = 0.2

  /// How hard a zone pushes, [t] of the way in (0 at its inner side, 1 at the edge): a fifth of the
  /// way from the start, then faster the deeper in (Android's `edgeRamp`).
  public static func ramp(_ t: Float) -> Float {
    guard t > 0 else { return 0 }
    let d = min(t, 1)
    return 0.2 + 0.8 * d * d
  }

  /// The pages overview while a page is carried: points a second to scroll its grid with the finger
  /// [y] points down a grid [height] tall (past either end counts as at the edge). Zones of 110, at
  /// most a quarter of the grid each; up to 1200 a second (Android's `pagesEdgeSpeed`).
  public static func pages(at y: Float, height: Float) -> Float {
    let zone = min(110, height * 0.25)
    guard zone > 0 else { return 0 }
    return (ramp((zone - (height - y)) / zone) - ramp((zone - y) / zone)) * 1200
  }

  public init(zone: Float, dwell: Double, settle: Double = 0) {
    self.zone = zone
    self.dwell = dwell
    self.settle = settle
  }

  /// The same rule for another drag.
  public var fresh: EdgeScroll { EdgeScroll(zone: zone, dwell: dwell, settle: settle) }

  /// Steps of this many points tell how fast it's carried; over about 200 points a second is quick.
  private static let stride: Float = 24
  private static let strideTime = 0.12

  /// Whether it's being carried slowly enough to mean the edge, and has been carried at all (picked
  /// up near an edge, the page mustn't move before it does).
  private mutating func settled(_ p: Pt, now: Double) -> Bool {
    guard settle > 0 else { return true }
    guard let from else {
      from = p
      mark = (p, now)
      return false
    }
    if p.dist(from) >= Self.stride { carried = true }
    if p.dist(mark.at) >= Self.stride {
      if now - mark.time < Self.strideTime { quickAt = now }
      mark = (p, now)
    }
    return carried && now - quickAt >= settle
  }

  /// Points per second to scroll (in the direction to look) with the carried thing at [p] on a
  /// screen of [screen]. The top zone reaches at least a little below the toolbars ([topClearance]).
  public func velocity(at p: Pt, screen: Pt, topClearance: Float) -> Pt {
    let zx = min(zone, screen.x * Self.zoneShare), zy = min(zone, screen.y * Self.zoneShare)
    let top = max(zy, topClearance + 20)
    func push(_ dist: Float, _ z: Float) -> Float { z > 0 ? Self.ramp((z - dist) / z) : 0 }
    return Pt((push(screen.x - p.x, zx) - push(p.x, zx)) * Self.fastest, (push(screen.y - p.y, zy) - push(p.y, top)) * Self.fastest)
  }

  /// One frame at [now] (seconds) with the carried thing at [p]: how far to scroll this frame.
  public mutating func step(now: Double, at p: Pt, screen: Pt, topClearance: Float) -> Pt {
    defer { lastFrame = now }
    let settled = settled(p, now: now)
    let v = velocity(at: p, screen: screen, topClearance: topClearance)
    guard v != .zero else {
      since = nil
      return .zero
    }
    let start = since ?? now
    since = start
    guard settled, now - start >= dwell, let last = lastFrame else { return .zero }
    return v * Float(min(now - last, 0.032))
  }
}

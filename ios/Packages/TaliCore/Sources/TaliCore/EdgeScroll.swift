import Foundation

/// Scrolling the page while something is carried to a screen edge (Android's `edgeVelocity` and
/// `edgeStep`): nothing outside the edge zones, then a gentle ramp the deeper into a zone it goes,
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
  public static let selection = EdgeScroll(zone: 100, dwell: 0.12, settle: 0.35)
  public static let memo = EdgeScroll(zone: 140, dwell: 0.06)

  /// The fastest scroll, deep in a zone, in points per second.
  public static let fastest: Float = 900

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
    let top = max(zone, topClearance + 20)
    func push(_ dist: Float, _ z: Float) -> Float {
      let t = min(max((z - dist) / z, 0), 1)
      return t * t
    }
    return Pt((push(screen.x - p.x, zone) - push(p.x, zone)) * Self.fastest, (push(screen.y - p.y, zone) - push(p.y, top)) * Self.fastest)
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

import Foundation

/// Auto arrow (Android 1.0.34, `geometry/AutoArrow.kt`): an arrow drawn by hand becomes a clean
/// arrow shape as the pen lifts, with no hold. The head is a V (sharp or rounded, even nearly a U)
/// or a triangle. One stroke (the line, then its head without lifting) or two (the line and its
/// head, in either order, one straight after the other). Everything is in page units (an A4 page is
/// 1322 wide), and every size it asks for is as seen on screen at 100% or closer: zoomed in, [unit]
/// (page units per screen point, 1 / zoom) makes them that much smaller, so an arrow drawn close in
/// counts as one drawn the same size on screen at 100% (it used to have to be as long on the page,
/// so most weren't). A port of the Kotlin, same thresholds and order of tests; keep the two in step.
public enum AutoArrow {
  /// A point closer than this to the one before it is dropped first.
  static let minStep: Float = 0.5
  /// The line must be at least this long (about 7 mm on screen at 100%): shorter is writing (a
  /// minus sign, a dash, a letter's stroke: a Hebrew ת once became one).
  public static let minShaft: Float = 45
  /// The second stroke counts when the pen lifts from it less than this long (seconds) after it
  /// lifted from the first (Android's `AUTO_ARROW_GAP_MS`, both times taken as the pen lifts).
  public static let wait: Double = 3
  /// A stroke with more points than this is writing, not half of an arrow (Android's `MAX_ARROW_POINTS`).
  public static let mostPoints = 2000
  /// A shaft keeps within this share of its length of a straight line (a slight bow is fine).
  static let straightness: Float = 0.1

  private static let deg = Float.pi / 180

  /// An arrow found in what was drawn: from [start] to [tip] (on the line's own direction), and
  /// how long its barbs were drawn on average ([drawn]).
  public struct Found: Equatable, Sendable {
    public var start: Pt
    public var tip: Pt
    public var drawn: Float

    public init(start: Pt, tip: Pt, drawn: Float) {
      self.start = start
      self.tip = tip
      self.drawn = drawn
    }
  }

  /// Page units per screen point for a canvas at [zoom]: sizes are kept as on screen when zoomed in.
  public static func unit(zoom: Float) -> Float { 1 / max(zoom, 1) }

  /// Without points closer than `minStep` to the one before (Android's `dedupe`).
  static func thinned(_ raw: [Pt], unit k: Float = 1) -> [Pt] {
    var out: [Pt] = []
    out.reserveCapacity(raw.count)
    for p in raw where out.last.map({ $0.dist(p) > minStep * k }) ?? true { out.append(p) }
    return out
  }

  /// One stroke: the line, then its head without lifting.
  public static func oneStroke(_ raw: [Pt], unit k: Float = 1) -> Found? {
    let pts = thinned(raw, unit: k)
    guard pts.count >= 4, let box = Rect.around(pts) else { return nil }
    let diag = Pt(box.width, box.height).length()
    let v = Geo.simplify(pts, max(0.06 * diag, 3 * k))
    guard v.count >= 4 else { return nil }
    let v0 = v[0], v1 = v[1]
    let shaft = v0.dist(v1)
    guard shaft >= minShaft * k, let at = pts.firstIndex(of: v1), at >= 1 else { return nil }
    let slack = max(straightness * shaft, 3 * k)
    guard !pts[...at].contains(where: { Geo.distToSegment($0, v0, v1) > slack }) else { return nil }
    return headAt(v0, v1, Array(pts[at...]), unit: k)
  }

  /// The ends of a stroke that's a straight line: at least `minShaft` between them, every point
  /// close to the line through them, and no longer on the way than 1.25 times that.
  public static func straight(_ raw: [Pt], unit k: Float = 1) -> (a: Pt, b: Pt)? {
    let pts = thinned(raw, unit: k)
    guard let a = pts.first, let b = pts.last else { return nil }
    let length = a.dist(b)
    guard length >= minShaft * k else { return nil }
    let worst = pts.map { Geo.distToLine($0, a, b) }.max() ?? 0
    guard worst < max(straightness * length, 3 * k), Geo.pathLength(pts) < 1.3 * length else { return nil }
    return (a, b)
  }

  /// Two strokes: [head] drawn just before or after the straight line [a]–[b], at its end or,
  /// failing that, at its start (the arrow then points back that way).
  public static func twoStrokes(a: Pt, b: Pt, head raw: [Pt], unit k: Float = 1) -> Found? {
    let head = thinned(raw, unit: k)
    return headAt(a, b, head, unit: k) ?? headAt(b, a, head, unit: k)
  }

  /// Two strokes in a row, [first] then [second]: the line then its head, or the head then its line.
  public static func pair(_ first: [Pt], _ second: [Pt], unit k: Float = 1) -> Found? {
    if let (a, b) = straight(first, unit: k), let f = twoStrokes(a: a, b: b, head: second, unit: k) { return f }
    if let (a, b) = straight(second, unit: k), let f = twoStrokes(a: a, b: b, head: first, unit: k) { return f }
    return nil
  }

  /// Whether [head] is an arrowhead on the end of the line from [start] to [end].
  static func headAt(_ start: Pt, _ end: Pt, _ head: [Pt], unit k: Float = 1) -> Found? {
    let shaft = end.dist(start)
    guard shaft >= minShaft * k, head.count >= 3 else { return nil }
    let u = (end - start) / shaft
    let n = Pt(-u.y, u.x)
    func along(_ p: Pt) -> Float { (p - end).dot(u) }
    func across(_ p: Pt) -> Float { (p - end).dot(n) }
    guard let tip = head.max(by: { along($0) < along($1) }), let box = Rect.around(head) else { return nil }
    // Each barb ends at the point on its side farthest from the tip (a U's arms end at their tops).
    guard let left = head.filter({ across($0) > 0 }).max(by: { $0.dist(tip) < $1.dist(tip) }),
      let right = head.filter({ across($0) < 0 }).max(by: { $0.dist(tip) < $1.dist(tip) })
    else { return nil }
    let width = across(left) - across(right)
    guard width >= max(10 * k, 0.05 * shaft), max(box.width, box.height) <= 0.7 * shaft else { return nil }
    guard across(left) >= 0.2 * width, across(right) <= -0.2 * width, abs(across(tip)) <= 0.4 * width else { return nil }
    // Each side opens back from the tip, neither along the line nor square to it.
    for side in [left, right] {
      let barb = side - tip
      guard barb.length() > 1e-3 else { return nil }
      let angle = acosf(min(max((u * -1).dot(barb.normalized()), -1), 1))
      guard angle >= 10 * deg, angle <= 80 * deg else { return nil }
    }
    let base = (left + right) / 2
    guard Geo.distToSegment(end, base, tip) <= max(0.45 * width, 8 * k) else { return nil }
    let near = max(0.3 * width, 3 * k)
    let sides = [(tip, left), (tip, right), (left, right), (end, tip)]
    guard head.allSatisfy({ p in sides.contains { Geo.distToSegment(p, $0.0, $0.1) < near } }) else { return nil }
    return Found(start: start, tip: end + u * along(tip), drawn: (left.dist(tip) + right.dist(tip)) / 2)
  }

  /// The head length kept for an arrow whose barbs were drawn [drawn] long: the last auto arrow's
  /// exactly when it's within a fifth of that (so arrows drawn alike come out alike), otherwise
  /// rounded down to a ten (on screen at 100% or closer, see [unit]), at least one ten.
  public static func headSize(drawn: Float, last: Float?, unit k: Float = 1) -> Float {
    if let last, last > 0, abs(drawn - last) <= 0.2 * last { return last }
    let step = 10 * k
    return max(step, (drawn / step).rounded(.down) * step)
  }

  /// The arrow shape for [found]: the usual line snap (45° steps within 3°, keeping its start and
  /// length), a head on the tip end only, and the head length to remember for the next one.
  public static func shape(_ found: Found, last: Float?, unit k: Float = 1) -> (geometry: ShapeGeometry, head: Float) {
    let head = headSize(drawn: found.drawn, last: last, unit: k)
    var end = found.tip
    if case let .line(_, b, _, _, _, _) = ShapeRecognizer.snappedLine(found.start, found.tip) { end = b }
    return (.line(a: found.start, b: end, arrowStart: false, arrowEnd: true, ticks: false, head: head), head)
  }
}

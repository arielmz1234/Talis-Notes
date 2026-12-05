import Foundation

/// Several lines picked up together stretch as one (Android's `LineJoint` in `NoteCanvasView`):
/// dragging [at] along the longest line, away from or towards [pivot], makes every line longer or
/// shorter by the same share of its length, each along its own direction. [fixedA] says, for each
/// line, whether its first end stays put (otherwise its second does).
public struct LineJoint: Equatable, Sendable {
  public var pivot: Pt
  public var at: Pt
  public var fixedA: [Bool]

  /// Where a line-like shape starts and ends: lines, arrows, dimensions, curves, loads, and subject
  /// shapes drawn like a line. Nil for anything else.
  public static func ends(_ g: ShapeGeometry) -> (Pt, Pt)? {
    switch g {
    case let .line(a, b, _, _, _, _): (a, b)
    case let .curve(points): points.count >= 2 ? (points[0], points[points.count - 1]) : nil
    case let .load(a, b, _, _): (a, b)
    case let .param(p): p.lineEnds
    default: nil
    }
  }

  /// The joints of [lines] (all of what's picked up; nil when any of it isn't a line). Where lines
  /// meet at a point (within [meet], world units) that end of each stays put and only the free end
  /// of the longest has a joint; otherwise both ends of the longest do, each stretching them all
  /// from the other side (Tali, 5 Dec 2026). [minLength]: a longest line shorter than this has none.
  /// [centre]: the middle of what's picked up.
  public static func joints(_ lines: [ShapeGeometry], meet tol: Float, minLength: Float, centre: Pt) -> [LineJoint] {
    guard lines.count >= 2 else { return [] }
    var ends: [(Pt, Pt)] = []
    for g in lines {
      guard let e = Self.ends(g) else { return [] }
      ends.append(e)
    }
    var meet: Pt?
    var most = 1
    for p in ends.flatMap({ [$0.0, $0.1] }) {
      let n = ends.filter { $0.0.dist(p) < tol || $0.1.dist(p) < tol }.count
      if n > most {
        most = n
        meet = p
      }
    }
    guard let longest = ends.indices.max(by: { ends[$0].0.dist(ends[$0].1) < ends[$1].0.dist(ends[$1].1) }) else { return [] }
    let (la, lb) = ends[longest]
    if la.dist(lb) < minLength { return [] }
    let longFixedA: Bool
    if let m = meet, la.dist(m) < tol {
      longFixedA = true
    } else if let m = meet, lb.dist(m) < tol {
      longFixedA = false
    } else {
      longFixedA = la.dist(centre) <= lb.dist(centre)
    }
    let pivot = longFixedA ? la : lb, at = longFixedA ? lb : la
    let dir = (at - pivot) * (1 / at.dist(pivot))
    let fixedA = ends.indices.map { i -> Bool in
      let (a, b) = ends[i]
      if i == longest { return longFixedA }
      if let m = meet, a.dist(m) < tol { return true }
      if let m = meet, b.dist(m) < tol { return false }
      return a.dot(dir) <= b.dot(dir)
    }
    let first = LineJoint(pivot: pivot, at: at, fixedA: fixedA)
    if meet != nil { return [first] }
    let flipped = ends.indices.map { i -> Bool in
      i == longest ? !longFixedA : ends[i].0.dot(dir) > ends[i].1.dot(dir)
    }
    return [first, LineJoint(pivot: at, at: pivot, fixedA: flipped)]
  }

  /// How long they are now, as a share of before, with the joint's end dragged to [p] (the grab
  /// already added): measured along the joint's own line, from 5% to 20 times.
  public func share(at p: Pt) -> Float {
    let len = at.dist(pivot)
    if len < 0.01 { return 1 }
    let dir = (at - pivot) * (1 / len)
    return min(max((p - pivot).dot(dir) / len, 0.05), 20)
  }

  /// Where the joint's end is at [share].
  public func end(at share: Float) -> Pt { pivot + (at - pivot) * share }

  /// [g] made [k] times as long, from its first end ([fixedA]) or its second, along its own direction.
  public static func lengthened(_ g: ShapeGeometry, fixedA: Bool, by k: Float) -> ShapeGeometry {
    guard let (a, b) = ends(g) else { return g }
    let anchor = fixedA ? a : b, moving = fixedA ? b : a
    let to = anchor + (moving - anchor) * k
    switch g {
    case let .line(a, b, s, e, t, head):
      return fixedA ? .line(a: a, b: to, arrowStart: s, arrowEnd: e, ticks: t, head: head) : .line(a: to, b: b, arrowStart: s, arrowEnd: e, ticks: t, head: head)
    case .load, .param:
      return g.withHandle(fixedA ? 1 : 0, to)
    default:
      // A curve stretches along its own line, keeping its bow.
      let len = moving.dist(anchor)
      if len < 0.01 { return g }
      let dx = (moving.x - anchor.x) / len, dy = (moving.y - anchor.y) / len
      let m = k - 1
      let ma = 1 + m * dx * dx, mb = m * dx * dy, md = 1 + m * dy * dy
      return g.transformed(Affine(a: ma, b: mb, c: mb, d: md, tx: anchor.x - (ma * anchor.x + mb * anchor.y), ty: anchor.y - (mb * anchor.x + md * anchor.y)))
    }
  }
}

import TaliCore
import UIKit

/// A stored stroke made ready for the page: decoded, its path built, measured. That's most of what
/// opening a big notebook takes, and none of it needs the main thread.
struct ReadyInk: Sendable {
  var row: ItemRow
  /// The page it was made for (its strokes are kept to it).
  var clip: CGRect?
  var shown: PageInk
}

enum InkWork {
  /// Notebooks with at least this many strokes open at once and get their writing a moment later.
  static let big = 400

  /// [make] of each of [items], in their order, on all of the processor's cores at once.
  nonisolated static func each<T: Sendable, R: Sendable>(_ items: [T], _ make: @Sendable (T) -> R?) -> [R] {
    let chunk = 24
    guard items.count > chunk else { return items.compactMap(make) }
    var out = [R?](repeating: nil, count: items.count)
    out.withUnsafeMutableBufferPointer { b in
      // Each piece of work writes only its own places.
      nonisolated(unsafe) let places = b
      DispatchQueue.concurrentPerform(iterations: (items.count + chunk - 1) / chunk) { c in
        for i in (c * chunk)..<min((c + 1) * chunk, items.count) { places[i] = make(items[i]) }
      }
    }
    return out.compactMap { $0 }
  }

  /// Every stroke in [rows] made ready.
  nonisolated static func ready(_ rows: [ItemRow], clip: @Sendable (Float) -> CGRect?) -> [String: ReadyInk] {
    let made = each(rows.filter { $0.kind == 0 }) { row -> ReadyInk? in
      guard let s = InkStroke(row: row) else { return nil }
      let page = s.inputs.points.first.flatMap { clip($0.y) }
      return ReadyInk(row: row, clip: page, shown: PageInk(s, page: page))
    }
    return Dictionary(made.map { ($0.row.id, $0) }, uniquingKeysWith: { _, b in b })
  }
}

/// The line a stroke is drawn along, kept small: working it out from the pen's samples
/// (`InkStroke.drawnPoints`) for every tile the stroke is on took longer than drawing it.
struct InkLines: Sendable {
  var x: [Float] = []
  var y: [Float] = []
  /// How wide each piece between two points is, or the dot's width when there's one point.
  var widths: [Float] = []

  /// Everywhere it's drawn.
  var box: CGRect {
    guard let l = x.min(), let r = x.max(), let t = y.min(), let b = y.max() else { return .null }
    let reach = CGFloat(widths.max() ?? 0.5) / 2
    return CGRect(x: CGFloat(l), y: CGFloat(t), width: CGFloat(r - l), height: CGFloat(b - t)).insetBy(dx: -reach, dy: -reach)
  }

  /// Drawn on a surface with [px] pixels to a world unit (nil: a PDF, where every point counts).
  /// Points closer together than a third of a pixel, and widths a sixth of one apart, are drawn as
  /// one: nothing of it can be seen, and small or zoomed-out pictures of a full page take a fraction
  /// of the time.
  func draw(in cg: CGContext, colour: CGColor, px: CGFloat?) {
    guard let x0 = x.first, let y0 = y.first else { return }
    cg.setStrokeColor(colour)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    guard x.count > 1 else {
      cg.setLineWidth(CGFloat(widths.first ?? 0.5))
      cg.addLines(between: [CGPoint(x: CGFloat(x0), y: CGFloat(y0)), CGPoint(x: CGFloat(x0) + 0.01, y: CGFloat(y0))])
      cg.strokePath()
      return
    }
    var points: [CGPoint] = []
    var pieces: [CGFloat] = []
    points.reserveCapacity(x.count)
    pieces.reserveCapacity(widths.count)
    points.append(CGPoint(x: CGFloat(x0), y: CGFloat(y0)))
    let near: Float = px.map { Float(0.33 / max($0, 0.01)) } ?? 0
    var last = 0
    for i in 1..<x.count {
      let dx = x[i] - x[last], dy = y[i] - y[last]
      guard near == 0 || i == x.count - 1 || dx * dx + dy * dy >= near * near else { continue }
      points.append(CGPoint(x: CGFloat(x[i]), y: CGFloat(y[i])))
      var w: Float = 0
      for k in last..<i { w += widths[k] }
      pieces.append(CGFloat(w / Float(i - last)))
      last = i
    }
    // Pieces of about the same width are drawn as one line, so a stroke is a few lines.
    let even = max(0.05, px.map { 0.16 / max($0, 0.01) } ?? 0)
    var start = 0
    while start < pieces.count {
      var end = start
      while end + 1 < pieces.count, abs(pieces[end + 1] - pieces[start]) < even { end += 1 }
      cg.addPath(InkLook.centre(Array(points[start...(end + 1)])))
      cg.setLineWidth(pieces[start...end].reduce(0, +) / CGFloat(end - start + 1))
      cg.strokePath()
      start = end + 1
    }
  }
}

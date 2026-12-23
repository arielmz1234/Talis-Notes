import PencilKit
import TaliCore
import UIKit

/// The patch that takes what's erased off the screen in the same frame (see `TileStack.hide`): the
/// paper, cut to the outlines of what went, with everything that stays there drawn back over it.
///
/// Everything is in it exactly once, in the page's own order. Until 3 Dec 2026 it was made once per
/// paper tile, and nothing kept a tile's copy to its own tile: a long line was covered by fifteen
/// copies of every fill and stroke near it. Solid ink hid that; see-through fills and highlights came
/// out darker, so highlights had been left out and the page under them drawn again on the main thread
/// instead, which froze the app the more highlights and fills a line crossed.
extension NoteCanvas.Coordinator {
  /// Takes what went off the screen in this frame, whatever its size. [crossingInk], [crossingShapes]:
  /// everything left (in the page's order); what's under the patch is picked out of it and drawn back,
  /// so no stroke crossing what went shows a gap. The writing's own tiles follow in the background;
  /// `unhideWhenShown` then takes the patch away.
  func letThrough(ink gone: [InkStroke], shapes goneShapes: [ShapeRow], fills goneFills: [FillPicture] = [], crossingInk: @autoclosure () -> [InkStroke], crossingShapes: [ShapeRow]) {
    guard let pages, !(gone.isEmpty && goneShapes.isEmpty && goneFills.isEmpty) else { return }
    let t0 = CACurrentMediaTime()
    defer { FrameMeter.shared.noteWork("erase patch", since: t0) }
    let dark = parent.settings.dark
    guard let spots = ErasedSpots(ink: gone, shapes: goneShapes, fills: goneFills.map { CGRect($0.row.rect) }, on: pages.tiles.onScreen) else { return }
    let goneIds = Set(goneFills.map(\.row.id))
    // Fills are under everything else.
    var kept: [(layer: CALayer, clip: CGRect?)] = []
    for f in fills where !goneIds.contains(f.row.id) && spots.touch(CGRect(f.row.rect)) { kept.append((Self.fillLayer(f), nil)) }
    kept += staying(ink: crossingInk(), shapes: crossingShapes, at: spots, dark: dark)
    pages.tiles.hide(
      Self.outlines(gone, goneShapes, dark: dark), pictures: goneFills.flatMap { Self.cutOut($0) }, keep: kept,
      // Only on the paper: past a page's edge nothing of it showed, and the patch there drew the
      // outline in the wrong colour (white lines past the edge, 1 Dec 2026).
      pages: paged ? (0..<max(pageCount, 1)).map { CGRect(layout.rect($0)) } : nil,
      area: spots.area, in: pages.layer)
  }

  /// What stays at [spots], as layers in page units, bottom first: the page's own order
  /// (`PagesLayer.paint`), the highlighter under all of it (it showed over typed text until the eraser
  /// lifted).
  private func staying(ink: [InkStroke], shapes: [ShapeRow], at spots: ErasedSpots, dark: Bool) -> [(layer: CALayer, clip: CGRect?)] {
    guard let under = pages?.pages.under else { return [] }
    let front = under.pictures.filter(\.row.front)
    let all = (under.lockedInk + ink).filter { spots.touch($0) }
    let marked = all.filter(\.pen.isHighlighter).sorted { $0.z < $1.z }, ink = all.filter { !$0.pen.isHighlighter }
    func marker(_ s: ShapeRow) -> Bool { s.pen.hasPrefix(PenType.HIGHLIGHTER.rawValue) }
    var stack: [(z: Int64, kind: Int, index: Int)] = shapes.indices.filter { !marker(shapes[$0]) }.map { (shapes[$0].z, 0, $0) }
    stack += under.texts.indices.map { (under.texts[$0].z, 1, $0) }
    stack += front.indices.map { (front[$0].row.z, 2, $0) }
    stack += ink.indices.map { (ink[$0].z, 3, $0) }
    stack.sort { ($0.z, $0.kind, $0.index) < ($1.z, $1.kind, $1.index) }
    var out: [(layer: CALayer, clip: CGRect?)] = []
    var run: [InkStroke] = []
    func flush() {
      if !run.isEmpty { out += drawn(run, dark: dark) }
      run = []
    }
    func add(_ s: ShapeRow) {
      guard let b = s.geometry.bounds(s.size) else { return }
      let reach = CGFloat(ShapeOutline.cornerReach(size: s.size)) + CGFloat(s.size) * 2
      guard spots.touch(CGRect(b).insetBy(dx: -reach, dy: -reach)) else { return }
      for l in Self.drawnShapes([s], dark: dark) { out.append((l, nil)) }
    }
    run = marked.filter { HighlightLook.drawnByNotebook($0) } + marked.filter { !HighlightLook.drawnByNotebook($0) }
    flush()
    for s in shapes.filter(marker).sorted(by: { $0.z < $1.z }) { add(s) }
    for item in stack {
      if item.kind == 3 {
        run.append(ink[item.index])
        continue
      }
      flush()
      switch item.kind {
      case 0: add(shapes[item.index])
      case 1:
        if let l = textLayer(under.texts[item.index], at: spots, dark: dark) { out.append((l, nil)) }
      default:
        let p = front[item.index]
        guard spots.touch(p.rect) else { continue }
        let l = CALayer()
        l.frame = p.rect
        l.contents = p.image
        l.contentsGravity = .resize
        out.append((l, nil))
      }
    }
    flush()
    return out
  }

  /// [t] as the page draws it, when it's at [spots].
  private func textLayer(_ t: TextRow, at spots: ErasedSpots, dark: Bool) -> CALayer? {
    // Laying text out to know how tall it is takes a moment, so first the most it could be.
    let most = max(CGFloat(t.text.count + 1) * CGFloat(t.fontSize * TextRow.line), CGFloat(t.height))
    guard let canvas, CGRect(x: CGFloat(t.x), y: CGFloat(t.y), width: CGFloat(t.width), height: most).intersects(spots.area) else { return nil }
    let box = TextLook.frame(t)
    guard spots.touch(box) else { return nil }
    var t = t
    if dark { t.color = DarkInk.onDarkPaper(t.color) }
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    format.scale = min(canvas.zoomScale * canvas.traitCollection.displayScale, 3000 / max(box.width, box.height, 1))
    let l = CALayer()
    l.frame = box
    l.contentsGravity = .resize
    l.contents = UIGraphicsImageRenderer(size: box.size, format: format).image { _ in
      TextLook.attributed(t).draw(with: CGRect(x: 0, y: 0, width: box.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil)
    }.cgImage
    return l
  }

  /// A fill's picture where it sits on the page (page units), mirrored if it was.
  private static func fillLayer(_ f: FillPicture) -> CALayer {
    let l = CALayer()
    l.frame = CGRect(f.row.rect)
    l.contents = f.image
    l.contentsGravity = .resize
    l.setAffineTransform(CGAffineTransform(scaleX: f.row.flipX ? -1 : 1, y: f.row.flipY ? -1 : 1))
    return l
  }

  /// What cuts the patch to a fill that went. A see-through one only cut it partly, so the fill stayed
  /// faintly there until the page was drawn: it's laid over itself until it's solid.
  private static func cutOut(_ f: FillPicture) -> [CALayer] {
    let alpha = Double(UInt8(f.row.file.dropFirst(FillRow.prefix.count).prefix(2), radix: 16) ?? 255) / 255
    let times = alpha > 0.95 ? 2 : Int((log(0.002) / log(1 - max(alpha, 0.1))).rounded(.up))
    return (0..<times).map { _ in fillLayer(f) }
  }

  /// [shapes] drawn as the page draws them (fill, then outline), as shape layers in page units.
  static func drawnShapes(_ shapes: [ShapeRow], dark: Bool) -> [CAShapeLayer] {
    var out: [CAShapeLayer] = []
    for s in shapes {
      for (outline, fill) in s.filledAreas {
        let f = CGMutablePath()
        f.addLines(between: outline.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        f.closeSubpath()
        let l = CAShapeLayer()
        l.path = f
        l.fillColor = UIColor(argb: fill).cgColor
        out.append(l)
      }
      let l = CAShapeLayer()
      l.path = s.outlinePath()
      l.fillColor = nil
      l.strokeColor = UIColor(argb: dark ? DarkInk.onDarkPaper(s.inkColor) : s.inkColor).cgColor
      l.lineWidth = CGFloat(s.size)
      l.drawsShapes()
      out.append(l)
    }
    return out
  }

  /// The outlines of what went (page units), a touch wider so no edge pixel of it is left.
  static func outlines(_ ink: [InkStroke], _ shapes: [ShapeRow], dark: Bool) -> [CAShapeLayer] {
    func outline(_ path: CGPath, width: CGFloat, fill: Bool) -> CAShapeLayer {
      let l = CAShapeLayer()
      l.path = path
      l.fillColor = fill ? UIColor.black.cgColor : nil
      l.strokeColor = UIColor.black.cgColor
      l.lineWidth = width + 2
      l.lineCap = .round
      l.lineJoin = .round
      return l
    }
    var out: [CAShapeLayer] = []
    for s in ink {
      let p = s.livePieces(dark: dark)
      if let fill = p.fill { out.append(outline(fill, width: 0, fill: true)) }
      for (path, width) in p.lines { out.append(outline(path, width: width, fill: false)) }
    }
    for shape in shapes {
      out.append(outline(shape.outlinePath(), width: CGFloat(shape.size) * 2, fill: !shape.filledAreas.isEmpty))
    }
    return out
  }

  /// [ink] drawn as the page draws it (see `PagesLayer`), as shape layers in page units, each with
  /// the page it's kept to: the highlighter as the page fills it, in the page's colour for it (a
  /// different dark colour showed the erased strokes' shapes on a highlight over them until the
  /// eraser lifted, 1 Dec 2026), and nothing past its page's edge.
  private func drawn(_ ink: [InkStroke], dark: Bool) -> [(layer: CALayer, clip: CGRect?)] {
    var out: [(layer: CALayer, clip: CGRect?)] = []
    for s in ink {
      let page = mask(for: s)?.bounds
      func add(_ path: CGPath, fill: CGColor? = nil, stroke: CGColor? = nil, width: CGFloat = 0) {
        let l = CAShapeLayer()
        l.path = path
        l.fillColor = fill
        l.strokeColor = stroke
        l.lineWidth = width
        l.lineCap = .round
        l.lineJoin = .round
        out.append((l, page))
      }
      if HighlightLook.drawnByNotebook(s) {
        if let outline = HighlightLook.outline(s, mask: nil) { add(outline, fill: HighlightLook.colour(s, dark: dark)) }
        continue
      }
      let p = s.livePieces(dark: dark)
      if let fill = p.fill { add(fill, fill: p.colour) }
      for (path, width) in p.lines { add(path, stroke: p.colour, width: width) }
    }
    return out
  }
}

/// Where on screen something was just erased (page units), marked on a coarse grid: only what's at
/// those spots is drawn back over the patch, not everything in the box round a long line.
struct ErasedSpots {
  /// Everything marked, on screen.
  let area: CGRect
  private let cell: CGFloat
  private let columns: Int
  private let rows: Int
  private var marked: [Bool]

  /// Nil when none of it is on screen.
  init?(ink: [InkStroke], shapes: [ShapeRow], fills: [CGRect], on screen: CGRect) {
    var box = fills.reduce(CGRect.null) { $0.union($1) }
    for s in ink { box = box.union(CGRect(s.bounds).insetBy(dx: -Self.reach(s.size), dy: -Self.reach(s.size))) }
    for s in shapes {
      guard let b = s.geometry.bounds(s.size) else { continue }
      box = box.union(CGRect(b).insetBy(dx: -Self.reach(s.size), dy: -Self.reach(s.size)))
    }
    box = box.intersection(screen).integral
    guard !box.isNull, box.width > 0, box.height > 0 else { return nil }
    area = box
    cell = max(24, max(box.width, box.height) / 128)
    columns = Int(box.width / cell) + 1
    rows = Int(box.height / cell) + 1
    marked = Array(repeating: false, count: columns * rows)
    for f in fills { mark(f) }
    for s in ink { for r in Self.boxes(s.drawnPoints, reach: Self.reach(s.size), step: cell) { mark(r) } }
    for s in shapes {
      if !s.filledAreas.isEmpty, let b = s.geometry.bounds(s.size) {
        mark(CGRect(b).insetBy(dx: -Self.reach(s.size), dy: -Self.reach(s.size)))
        continue
      }
      for path in s.geometry.paths(s.size) {
        for r in Self.boxes(path.map { InkInput(x: $0.x, y: $0.y, t: 0) }, reach: Self.reach(s.size), step: cell) { mark(r) }
      }
    }
  }

  /// Whether anything in [r] was marked.
  func touch(_ r: CGRect) -> Bool {
    guard let c = cells(r) else { return false }
    for y in c.y { for x in c.x where marked[y * columns + x] { return true } }
    return false
  }

  /// Whether [s] passes over a marked spot.
  func touch(_ s: InkStroke) -> Bool {
    let reach = Self.reach(s.size)
    guard touch(CGRect(s.bounds).insetBy(dx: -reach, dy: -reach)) else { return false }
    return Self.boxes(s.inputs.points, reach: reach, step: cell).contains { touch($0) }
  }

  /// Wider than any pen draws a stroke of [size], with room for the drawn line cutting its corners.
  private static func reach(_ size: Float) -> CGFloat { CGFloat(size) * 1.5 + 12 }

  /// Boxes along the line through [points], none longer than [step] (a long straight one's own box
  /// would be most of the page).
  private static func boxes(_ points: [InkInput], reach: CGFloat, step: CGFloat) -> [CGRect] {
    guard let first = points.first else { return [] }
    var out: [CGRect] = []
    var from = CGPoint(x: CGFloat(first.x), y: CGFloat(first.y))
    for p in points {
      let to = CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
      let n = max(1, Int((hypot(to.x - from.x, to.y - from.y) / step).rounded(.up)))
      // Samples closer together than a step share a box.
      if n == 1, p != points[points.count - 1], hypot(to.x - from.x, to.y - from.y) < step / 2 { continue }
      for k in 0..<n {
        let a = CGFloat(k) / CGFloat(n), b = CGFloat(k + 1) / CGFloat(n)
        let x0 = from.x + (to.x - from.x) * a, x1 = from.x + (to.x - from.x) * b
        let y0 = from.y + (to.y - from.y) * a, y1 = from.y + (to.y - from.y) * b
        out.append(CGRect(x: min(x0, x1), y: min(y0, y1), width: abs(x1 - x0), height: abs(y1 - y0)).insetBy(dx: -reach - step / 2, dy: -reach - step / 2))
      }
      from = to
    }
    return out
  }

  private func cells(_ r: CGRect) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
    let r = r.intersection(area)
    guard !r.isNull else { return nil }
    func at(_ v: CGFloat, _ n: Int) -> Int { min(max(Int(v / cell), 0), n - 1) }
    return (at(r.minX - area.minX, columns)...at(r.maxX - area.minX, columns), at(r.minY - area.minY, rows)...at(r.maxY - area.minY, rows))
  }

  private mutating func mark(_ r: CGRect) {
    guard let c = cells(r) else { return }
    for y in c.y { for x in c.x { marked[y * columns + x] = true } }
  }
}

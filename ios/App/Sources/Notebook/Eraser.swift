import PencilKit
import TaliCore
import UIKit

struct EraserSettings: Equatable {
  var precise = false
  /// Across, in screen points (Android's `eraserSize`): it covers less of the page when zoomed in.
  var size: Float = 16
  var affects = PenFilter()
  /// Whether it takes area fills too (Erases › Fill; Android's `eraserFills`).
  var fills = true
  /// Scribbling over writing with a pen deletes it (ScribbleDelete.swift).
  var scribbleDelete = false

  var mode: Eraser.Mode { precise ? .AREA : .STROKE }
}

struct EraserState {
  var watcher: StrokeWatcher?
  var sweep: EraserSweep?
  let cursor = CAShapeLayer()
  /// Counts what PencilKit is given while erasing, so only the latest wait counts.
  var renders = 0
  /// What went under a highlight, to be drawn on the page at once (see `letThrough`).
  var underMarks: CGRect?
}

/// One pass of the eraser, from landing to lifting: a single undo step.
struct EraserSweep {
  struct Ink {
    var pk: PKStroke
    var stroke: InkStroke
    var box: TaliCore.Rect
    /// A piece cut this sweep, so not stored yet: the id of the stroke or shape the sweep found whole.
    var cutFrom: String?
  }

  let before: PageState
  var last: Pt
  var ink: [Ink]
  /// Fills being rubbed out: their pictures as they are now, not yet saved (see FillEraser.swift).
  var rubbed: [String: CGContext] = [:]
  var changed = false
  /// The writing left has changed since PencilKit was last given it.
  var inkDirty = false
  /// PencilKit is drawing what it was last given: it isn't given more until it has shown that.
  var rendering = false
  /// The page has been given the writing left, PencilKit not yet (it is when the sweep ends).
  var pkBehind = false
  /// What was rubbed out (world units) since the page last drew it.
  var gone: CGRect?
}

/// The eraser (Android's `startErase`, `eraseSegment`, `finishErase`). PencilKit's own knows neither
/// pen types, shapes nor fills, and what its precise eraser leaves can't be stored as the strokes it
/// came from, so the notebook erases by itself. Typed text and pictures have no pen, so it leaves
/// them alone (Android's `eraserHits`). Locked things too: locked writing isn't in PencilKit's
/// drawing at all (the page draws it).
extension NoteCanvas.Coordinator {
  private static var cursorFill: UIColor { SelectionChromeView.accent.withAlphaComponent(0x22 / 255) }
  private static var cursorEdge: UIColor { SelectionChromeView.accent.withAlphaComponent(0xAA / 255) }

  func installEraser(on v: PKCanvasView) {
    let w = StrokeWatcher(target: nil, action: nil)
    w.delegate = self
    w.accepts = { [weak self] t in self.map { $0.parent.tool == .eraser && $0.draws(t) && $0.claim(t) == nil } ?? false }
    w.began = { [weak self] t, _ in self?.eraseBegan(t) }
    w.moved = { [weak self] t, e in self?.eraseMoved(e.coalescedTouches(for: t) ?? [t]) }
    w.ended = { [weak self] cancelled in self?.eraseEnded(cancelled) }
    v.addGestureRecognizer(w)
    v.panGestureRecognizer.require(toFail: w)
    erasing.watcher = w
    erasing.cursor.fillColor = Self.cursorFill.cgColor
    erasing.cursor.strokeColor = Self.cursorEdge.cgColor
    erasing.cursor.lineWidth = 1.2
    erasing.cursor.zPosition = 12
    erasing.cursor.isHidden = true
    v.layer.addSublayer(erasing.cursor)
  }

  private func eraseBegan(_ t: UITouch) {
    guard let canvas else { return }
    if canvas.drawing.strokes.count != stored.count { sync(canvas.drawing) }
    let p = worldPoint(of: t)
    pages?.tiles.onScreenOnly = true
    erasing.sweep = EraserSweep(
      before: pageState, last: p,
      ink: zip(canvas.drawing.strokes, stored).map { EraserSweep.Ink(pk: $0, stroke: $1.stroke, box: $1.stroke.bounds) })
    erase(to: p)
    showErased()
    moveCursor(to: t)
  }

  private func eraseMoved(_ touches: [UITouch]) {
    for t in touches { erase(to: worldPoint(of: t)) }
    showErased()
    if let t = touches.last { moveCursor(to: t) }
  }

  /// PencilKit is given the writing that's left: once for all the pen's samples at a time, and never
  /// while it's still drawing what it was given before. It draws all of its writing again each time
  /// it's given some, which takes it a moment; given more every sample (several a frame), it kept
  /// starting over, and a quick sweep through many strokes took them away late and one by one.
  /// [now]: the sweep is over, so PencilKit gets the last of it straight away.
  private func showErased(now: Bool = false) {
    guard var sweep = erasing.sweep, sweep.inkDirty || (now && sweep.pkBehind), now || !sweep.rendering else { return }
    sweep.inkDirty = false
    sweep.rendering = true
    let t0 = CACurrentMediaTime()
    loading = true
    let left = PKDrawing(strokes: sweep.ink.map(\.pk))
    if now {
      setDrawing(left)
      sweep.pkBehind = false
    } else {
      // Mid-sweep only the page is told (PencilKit's own copy is hidden): handing PencilKit the whole
      // drawing each time cost about 9 ms an erase. It gets it once, as the eraser lifts.
      refreshInk(left)
      sweep.pkBehind = true
    }
    sweep.gone = nil
    loading = false
    drawUnderMarks()
    FrameMeter.shared.noteWork("erase set", since: t0)
    // What went was let through to the paper at once (`hide`); that goes in the frame the writing's
    // own tiles, painted again in the background meanwhile, show it gone.
    pages?.tiles.unhideWhenShown()
    erasing.sweep = sweep
    erasing.renders += 1
    let ticket = erasing.renders
    let next = { [weak self] in
      guard let self, self.erasing.renders == ticket, self.erasing.sweep?.rendering == true else { return }
      self.erasing.sweep?.rendering = false
      self.showErased()
    }
    afterRender(next)
    // PencilKit doesn't always say it's done (nothing it shows changed): not waited on for long.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { next() }
  }

  /// The circle shows only while erasing (Android: one that followed the pen's hover looked like a mark left behind).
  private func moveCursor(to t: UITouch) {
    guard let canvas else { return }
    let r = CGFloat(parent.eraser.size) / 2
    let at = t.location(in: canvas)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    erasing.cursor.path = CGPath(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2), transform: nil)
    erasing.cursor.isHidden = false
    CATransaction.commit()
  }

  private func erase(to p: Pt) {
    guard let canvas, var sweep = erasing.sweep else { return }
    let a = sweep.last
    sweep.last = p
    let radius = parent.eraser.size / 2 / Float(canvas.zoomScale)
    let mode = parent.eraser.mode
    let affects = parent.eraser.affects
    guard let path = TaliCore.Rect.around([a, p]) else { return }

    var inkChanged = false
    var gone: [InkStroke] = [], goneShapes: [ShapeRow] = [], left: [InkStroke] = []
    var ink: [EraserSweep.Ink] = []
    ink.reserveCapacity(sweep.ink.count)
    func cut(_ stroke: InkStroke, from root: String, into pieces: [InkInputs]) {
      inkChanged = true
      for inputs in pieces {
        for kept in onItsPage(inputs, of: stroke) {
          let piece = InkStroke(id: newId(), z: stroke.z, pen: stroke.pen, tags: stroke.tags, color: stroke.color, size: stroke.size, inputs: kept)
          left.append(piece)
          ink.append(EraserSweep.Ink(pk: canvasStroke(piece), stroke: piece, box: piece.bounds, cutFrom: root))
        }
      }
    }
    for item in sweep.ink {
      let s = item.stroke
      guard affects.hits(s.pen), item.box.outset(radius).intersects(path) else {
        ink.append(item)
        continue
      }
      switch Eraser.hit(s.inputs, size: s.size, mode: mode, from: a, to: p, radius: radius, shown: hiddenPast(s.inputs.points.first?.y, box: item.box)) {
      case .missed: ink.append(item)
      case .whole:
        inkChanged = true
        gone.append(s)
        sweep.gone = (sweep.gone ?? .null).union(CGRect(item.box))
      case .pieces(let pieces):
        gone.append(s)
        cut(s, from: item.cutFrom ?? s.id, into: pieces)
        sweep.gone = (sweep.gone ?? .null).union(CGRect(item.box))
      }
    }

    var keptShapes: [ShapeRow] = []
    var shapesChanged = false
    for shape in shapes {
      let pen = PenType(rawValue: shape.pen) ?? .FINELINER
      guard !shape.locked, affects.hits(pen), let box = shape.geometry.bounds(shape.size), box.outset(radius).intersects(path) else {
        keptShapes.append(shape)
        continue
      }
      let lines = shape.strokes.map(StrokeAlong.inputs)
      let hits = lines.map { Eraser.hit($0, size: shape.size, mode: mode, from: a, to: p, radius: radius) }
      if hits.allSatisfy({ $0 == .missed }) {
        keptShapes.append(shape)
        continue
      }
      shapesChanged = true
      goneShapes.append(shape)
      guard mode == .AREA else { continue }
      // What the precise eraser leaves of a shape carries on as plain ink (Android's `toInk`).
      let asInk = InkStroke(id: "", z: shape.z, pen: pen, color: shape.inkColor, size: shape.size, inputs: InkInputs(points: []))
      for (line, hit) in zip(lines, hits) {
        switch hit {
        case .missed: cut(asInk, from: shape.id, into: [line])
        case .whole: break
        case .pieces(let left): cut(asInk, from: shape.id, into: left)
        }
      }
    }

    let fillsChanged = eraseFills(from: a, to: p, reach: radius, rubbed: &sweep.rubbed)
    // Gone from the screen in this frame, whatever its size (see TileStack); what's left of it and
    // what crosses it stay.
    letThrough(ink: gone, shapes: goneShapes, crossingInk: ink.map(\.stroke), crossingShapes: keptShapes)

    if shapesChanged { setShapes(keptShapes) }
    if inkChanged {
      sweep.ink = ink
      sweep.inkDirty = true
    }
    sweep.changed = sweep.changed || inkChanged || shapesChanged || fillsChanged
    erasing.sweep = sweep
  }

  /// The page something anchored at [y] is drawn on, when [box] runs past it (Write between pages off):
  /// the eraser only takes what shows. Nil when all of it shows.
  private func hiddenPast(_ y: Float?, box: TaliCore.Rect) -> TaliCore.Rect? {
    guard let y, let page = pageClip(startingAt: y) else { return nil }
    let r = TaliCore.Rect(Float(page.minX), Float(page.minY), Float(page.maxX), Float(page.maxY))
    return r.contains(Pt(box.left, box.top)) && r.contains(Pt(box.right, box.bottom)) ? nil : r
  }

  /// A stroke that ran off its page is hidden past the edge; a piece of it that begins out there
  /// would count as written on the next page and show, so pieces are kept to the stroke's own page.
  private func onItsPage(_ piece: InkInputs, of stroke: InkStroke) -> [InkInputs] {
    guard let first = stroke.inputs.points.first, let page = pageClip(startingAt: first.y) else { return [piece] }
    return StrokeCut.split(piece, maxGap: 1, erased: { x, y in !page.contains(CGPoint(x: CGFloat(x), y: CGFloat(y))) }) ?? [piece]
  }

  private func eraseEnded(_ cancelled: Bool) {
    erasing.cursor.isHidden = true
    defer { pages?.tiles.onScreenOnly = false }
    guard let canvas, erasing.sweep != nil else { return }
    showErased(now: true)
    guard let sweep = erasing.sweep else { return }
    erasing.sweep = nil
    guard sweep.changed else { return }
    if cancelled {
      // A second finger made it a pinch or a scroll: nothing is erased.
      showFills(sweep.before.fills)
      restore(sweep.before)
      pages?.tiles.unhideWhenShown()
      return
    }
    finishFillErase(sweep.rubbed, from: sweep.before.fills)
    regroupFills(after: sweep)
    for item in sweep.ink where item.cutFrom != nil { pending[StrokeKey(item.pk)] = item.stroke }
    record(sweep.before)
    sync(canvas.drawing)
    reportUndo()
    pages?.tiles.unhideWhenShown()
  }

  /// Takes what went off the screen in this frame, whatever its size: the paper is let through over
  /// it (see TileStack), the desk's colour past the page's edge, and the writing and shapes crossing
  /// it ([crossingInk], [crossingShapes]: what's left, the ones near it are picked) drawn back over,
  /// so no stroke under or over it shows a gap (the owner, 1 Dec 2026: erasing one of two crossing
  /// strokes took the crossing out of the other until the eraser lifted). The writing's own tiles
  /// follow in the background; `unhideWhenShown` then takes this away.
  func letThrough(ink gone: [InkStroke], shapes goneShapes: [ShapeRow], fills goneFills: [FillPicture] = [], crossingInk: [InkStroke], crossingShapes: [ShapeRow]) {
    guard let pages, let canvas, !(gone.isEmpty && goneShapes.isEmpty && goneFills.isEmpty) else { return }
    let dark = parent.settings.dark
    var box = CGRect.null
    for s in gone { box = box.union(CGRect(s.bounds)) }
    for s in goneShapes { if let b = s.geometry.bounds(s.size) { box = box.union(CGRect(b)) } }
    for f in goneFills { box = box.union(CGRect(f.row.rect)) }
    box = box.insetBy(dx: -24, dy: -24)
    let ink = Self.highlighterFirst(crossingInk.filter { CGRect($0.bounds).intersects(box) }) { $0 }
    let shapes = crossingShapes.filter { s in s.geometry.bounds(s.size).map { CGRect($0).insetBy(dx: -CGFloat(s.size), dy: -CGFloat(s.size)).intersects(box) } ?? false }
    // Only on the paper: past a page's edge nothing of it showed, and the patch there drew the
    // outline in the wrong colour (white lines past the edge, 1 Dec 2026). And never over a highlight
    // crossing it: drawn again over the paper it came out darker than the page draws it (darker marks
    // across the highlight where erased strokes crossed it). The writing's own tiles take those bits
    // away a moment later.
    var allowed: CGPath? = nil
    if paged {
      let p = CGMutablePath()
      for i in 0..<max(pageCount, 1) { p.addRect(CGRect(layout.rect(i))) }
      allowed = p
    }
    let marks = ink.filter { HighlightLook.drawnByNotebook($0) }.compactMap { HighlightLook.outline($0, mask: mask(for: $0)) }
    if !marks.isEmpty {
      // Nothing covers it there, so the page draws that spot again now rather than in the background.
      let under = marks.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.intersection(box)
      if !under.isNull {
        erasing.underMarks = (erasing.underMarks ?? .null).union(under)
        // Scribbles and fills taken whole don't go through a sweep: drawn once what went is gone.
        DispatchQueue.main.async { [weak self] in if self?.erasing.sweep == nil { self?.drawUnderMarks() } }
      }
      let covered = CGMutablePath()
      for m in marks { covered.addPath(m) }
      let base = allowed ?? CGPath(rect: box.insetBy(dx: -200, dy: -200), transform: nil)
      allowed = base.subtracting(covered.normalized())
    }
    pages.tiles.hide(
      Self.outlines(gone, goneShapes, dark: dark),
      pictures: goneFills.map { (CGRect($0.row.rect), $0.image, $0.row.flipX, $0.row.flipY) },
      fillsUnder: fills.filter { f in !goneFills.contains(where: { $0.row.id == f.row.id }) && CGRect(f.row.rect).intersects(box) }
        .map { (CGRect($0.row.rect), $0.image, $0.row.flipX, $0.row.flipY) },
      keep: Self.drawnShapes(shapes, dark: dark).map { ($0, nil) } + drawn(ink.filter { !HighlightLook.drawnByNotebook($0) }, dark: dark), only: allowed, in: pages.layer)
  }

  /// Draws now what went under a highlight (the writing's tiles there, on the main thread).
  func drawUnderMarks() {
    guard let area = erasing.underMarks else { return }
    erasing.underMarks = nil
    pages?.tiles.drawNow(area, writingOnly: true)
  }

  /// [shapes] drawn as the page draws them (fill, then outline), as shape layers in page units.
  static func drawnShapes(_ shapes: [ShapeRow], dark: Bool) -> [CAShapeLayer] {
    var out: [CAShapeLayer] = []
    for s in shapes {
      if let fill = s.fill, s.geometry.closed, let outline = s.geometry.paths(s.size).first, outline.count > 2 {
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
      l.lineCap = .round
      l.lineJoin = .miter
      l.miterLimit = CGFloat(ShapeOutline.miterLimit)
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
      out.append(outline(shape.outlinePath(), width: CGFloat(shape.size) * 2, fill: shape.fill != nil && shape.geometry.closed))
    }
    return out
  }

  /// [ink] drawn as the page draws it (see `PagesLayer`), as shape layers in page units, each with
  /// the page it's kept to: the highlighter as the page fills it, in the page's colour for it (a
  /// different dark colour showed the erased strokes' shapes on a highlight over them until the
  /// eraser lifted, 1 Dec 2026), and nothing past its page's edge.
  func drawn(_ ink: [InkStroke], dark: Bool) -> [(layer: CAShapeLayer, clip: CGRect?)] {
    var out: [(layer: CAShapeLayer, clip: CGRect?)] = []
    for s in ink {
      let mask = mask(for: s)
      if HighlightLook.drawnByNotebook(s) {
        guard let outline = HighlightLook.outline(s, mask: mask) else { continue }
        let l = CAShapeLayer()
        l.path = outline
        l.fillColor = HighlightLook.colour(s, dark: dark)
        out.append((l, mask?.bounds))
        continue
      }
      let p = s.livePieces(dark: dark)
      if let fill = p.fill {
        let l = CAShapeLayer()
        l.path = fill
        l.fillColor = p.colour
        out.append((l, mask?.bounds))
      }
      for (path, width) in p.lines {
        let l = CAShapeLayer()
        l.path = path
        l.fillColor = nil
        l.strokeColor = p.colour
        l.lineWidth = width
        l.lineCap = .round
        l.lineJoin = .round
        out.append((l, mask?.bounds))
      }
    }
    return out
  }

  /// A fill whose outline was cut keeps outlining the pieces that are left, so they still travel with it.
  private func regroupFills(after sweep: EraserSweep) {
    let left = Set(sweep.ink.filter { $0.cutFrom == nil }.map(\.stroke.id)).union(shapes.map(\.id))
    let gone = Set(sweep.before.stored.map(\.stroke.id) + sweep.before.shapes.map(\.id)).subtracting(left)
    if gone.isEmpty { return }
    var pieces: [String: String] = [:]
    for item in sweep.ink { pieces[item.stroke.id] = item.cutFrom }
    setFills(fills.map { fill in
      guard let walls = FillGroup.wallsAfterErasing(fill.row.walls, gone: gone, pieces: pieces) else { return fill }
      var p = fill.picture
      p.walls = walls
      return fill.with(p)
    })
  }
}

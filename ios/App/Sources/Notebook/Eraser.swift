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
  /// How far it has gone along each stretch of a line inside a table ("tableId|key", see `TableShape.rubbed`).
  var tableRubs: [String: Float] = [:]
  /// Tables whose outside it touched: erased when it lifts, unless it was merging their cells.
  var tableOutsides: Set<String> = []
  /// Tables it merged cells in.
  var tablesMerged: Set<String> = []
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
    w.accepts = { [weak self] t in self.map { $0.parent.tool == .eraser && $0.draws(t) && !$0.dismisses(t) && $0.claim(t) == nil } ?? false }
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
  func showErased(now: Bool = false) {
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

  func erase(to p: Pt) {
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
    for var shape in shapes {
      // A table is erased only by its outside, and only once the eraser lifts (rubbing along a line out
      // to the edge touches the outside too); going along a line inside merges the cells either side,
      // whatever the Erases filter.
      if let table = shape.table, !shape.locked {
        if let box = shape.geometry.bounds(shape.size), box.outset(radius).intersects(path) {
          if let merged = rubTable(table, id: shape.id, size: shape.size, from: a, to: p, radius: radius, sweep: &sweep) {
            shape.geometry = .table(merged)
            shapesChanged = true
          }
          if Self.touches(table.corners(), from: a, to: p, reach: radius + shape.size / 2) { sweep.tableOutsides.insert(shape.id) }
        }
        keptShapes.append(shape)
        continue
      }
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
      let asInk = InkStroke(id: "", z: shape.z, pen: pen, tags: InkTags.with([], group: shape.group), color: shape.inkColor, size: shape.size, inputs: InkInputs(points: []))
      for (line, hit) in zip(lines, hits) {
        switch hit {
        case .missed: cut(asInk, from: shape.id, into: [line])
        case .whole: break
        case .pieces(let left): cut(asInk, from: shape.id, into: left)
        }
      }
    }

    let fillsChanged = eraseFills(from: a, to: p, reach: radius, rubbed: &sweep.rubbed)
    // Gone from the screen in this frame, whatever its size (see ErasePatch.swift); what's left of it and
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

  /// The eraser went from [a] to [b] over [table]: once it has gone far enough along a line inside, the
  /// cells either side merge (Android's `rubTable`). The merged table, or nil.
  private func rubTable(_ table: TableShape, id: String, size: Float, from a: Pt, to b: Pt, radius: Float, sweep: inout EraserSweep) -> TableShape? {
    // The eraser's middle has to stay close to the line: a rub beside it, rubbing out writing there, doesn't count.
    let reach = max(radius * 0.4, size / 2 + Self.tableRubSlack / Float(canvas?.zoomScale ?? 1))
    for (key, got) in table.rubbed(a, b, reach: reach) {
      let k = id + "|" + key
      let sum = (sweep.tableRubs[k] ?? 0) + got
      sweep.tableRubs[k] = sum
      guard sum >= table.rubNeeded(key), let merged = table.mergedAcross(key) else { continue }
      sweep.tableRubs = sweep.tableRubs.filter { !$0.key.hasPrefix(id + "|") }
      sweep.tablesMerged.insert(id)
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
      return merged
    }
    return nil
  }

  /// Extra room either side of a table line the eraser may wander while going along it (points on screen).
  private static let tableRubSlack: Float = 6

  /// Whether the sweep from [a] to [b], [reach] wide, touches the closed outline through [corners].
  private static func touches(_ corners: [Pt], from a: Pt, to b: Pt, reach: Float) -> Bool {
    let step = max(0.5, reach / 2)
    let n = Int(a.dist(b) / step) + 1
    for i in 0...n {
      let t = Float(i) / Float(n)
      let c = Pt(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
      for k in corners.indices where Geo.distToSegment(c, corners[k], corners[(k + 1) % corners.count]) <= reach { return true }
    }
    return false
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

  func eraseEnded(_ cancelled: Bool) {
    erasing.cursor.isHidden = true
    defer { pages?.tiles.onScreenOnly = false }
    guard let canvas, erasing.sweep != nil else { return }
    let t0 = CACurrentMediaTime()
    defer { FrameMeter.shared.noteWork("erase end", since: t0) }
    showErased(now: true)
    guard var sweep = erasing.sweep else { return }
    erasing.sweep = nil
    // A table the eraser went along a line of (merging or about to) stays; one it only touched the outside of goes.
    let outsides = sweep.tableOutsides.filter { id in !sweep.tablesMerged.contains(id) && !sweep.tableRubs.contains { $0.key.hasPrefix(id + "|") && $0.value > 0 } }
    if !outsides.isEmpty && !cancelled {
      setShapes(shapes.filter { !outsides.contains($0.id) })
      sweep.changed = true
    }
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

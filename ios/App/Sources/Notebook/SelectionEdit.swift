import PencilKit
import TaliCore
import UIKit

enum SelectionGrab: Equatable {
  case resize, move, turn
  case dot(Int, of: ShapeRow)
  /// The joint of several lines picked up together.
  case joint(LineJoint)
}

enum SelectionDrag {
  case move(from: Pt)
  case scale(from: Pt)
  case turn(from: Pt, pivot: Pt, facing: Float, angle: Float)
  case dot(index: Int, grab: Pt, base: ShapeRow, live: ShapeRow)
  /// Several lines stretched together by their joint: [base] in the joint's order, [share] how long
  /// they are now (1 = as before), [live] as they are now.
  case joint(LineJoint, grab: Pt, base: [ShapeRow], share: Float, live: [ShapeRow])
}

/// A picked-up table, for the selection menu.
struct TableInfo: Equatable {
  var id: String
  var rows: Int
  var cols: Int
}

/// What's picked up, for the selection menu (Android's `SelectionInfo`).
struct SelectionInfo: Equatable {
  /// Where it is on screen (window coordinates).
  var rect: CGRect
  var count: Int
  var rotatable: Bool
  var hasImage = false
  /// Writing or shapes are among it (it can be saved as a shape).
  var hasDrawing = false
  /// The one text box picked up, if that's all there is.
  var textId: String?
  /// The one typed function picked up, if that's all there is (it can be edited).
  var functionId: String?
  /// The one table picked up, if that's all there is (its rows and columns can be changed).
  var table: TableInfo?
  var color: UInt32?
  var lineSize: Float?
  var line: String?
  /// Everything picked up is locked (the lasso can be set to pick locked things up).
  var locked = false
  /// It's one group (it can be taken apart), or several things that can become one.
  var grouped = false
  var groupable = false
  /// One picture that can be cropped.
  var croppable = false
}

/// Scrolls the page while something is carried near a screen edge (Android's `edgeStep`): each
/// frame, by what `EdgeScroll` says for where the carried thing is.
@MainActor
final class EdgeScroller: NSObject {
  /// Where it's carried, in the canvas's visible area; nil when it's let go.
  private(set) var at: CGPoint?
  /// Called after each frame that scrolled: the page moved under the carried thing.
  var scrolled: () -> Void = {}
  private var rule: EdgeScroll
  private let coordinator: () -> NoteCanvas.Coordinator?
  private var link: CADisplayLink?

  init(_ rule: EdgeScroll, coordinator: @escaping () -> NoteCanvas.Coordinator?) {
    self.rule = rule
    self.coordinator = coordinator
  }

  func carry(_ p: CGPoint?) {
    at = p
    if p != nil, link == nil {
      rule = rule.fresh
      let l = CADisplayLink(target: self, selector: #selector(step))
      l.add(to: .main, forMode: .common)
      link = l
    } else if p == nil {
      link?.invalidate()
      link = nil
    }
  }

  @objc private func step(_ l: CADisplayLink) {
    guard let p = at, let c = coordinator(), let canvas = c.canvas else { return }
    let by = rule.step(now: l.timestamp, at: Pt(p), screen: Pt(Float(canvas.bounds.width), Float(canvas.bounds.height)), topClearance: Float(c.parent.topClearance))
    if by == .zero { return }
    let inset = canvas.contentInset, o = canvas.contentOffset
    let maxX = max(canvas.contentSize.width - canvas.bounds.width + inset.right, -inset.left)
    let maxY = max(canvas.contentSize.height - canvas.bounds.height + inset.bottom, -inset.top)
    let to = CGPoint(x: min(max(o.x + CGFloat(by.x), -inset.left), maxX), y: min(max(o.y + CGFloat(by.y), -inset.top), maxY))
    if to == o { return }
    canvas.contentOffset = to
    scrolled()
  }
}

extension Pt {
  init(_ p: CGPoint) { self.init(Float(p.x), Float(p.y)) }
}

extension CGPoint {
  init(_ p: Pt) { self.init(x: CGFloat(p.x), y: CGFloat(p.y)) }
}

extension TaliCore.Rect {
  init(_ r: CGRect) { self.init(Float(r.minX), Float(r.minY), Float(r.maxX), Float(r.maxY)) }
}

extension NoteCanvas.Coordinator {
  static let menuBack: TimeInterval = 0.45
  static let hitRadius: Float = 10

  var zoom: Float { Float(canvas?.zoomScale ?? 1) }

  var selectionCount: Int { lasso.picked.count }

  /// Pictures and typed text stay upright, so the rotate handle only shows without them.
  var canRotate: Bool {
    let items = pickedItems
    return !items.isEmpty && !items.contains { item in
      switch item {
      case .picture, .text: true
      case .ink, .shape: false
      }
    }
  }

  var pickedShapeRows: [ShapeRow] { pickedItems.compactMap(\.shape) }

  var activeShape: ShapeRow? {
    if case let .dot(_, _, _, live)? = lasso.drag { return live }
    let all = lasso.lifted?.shapes ?? shapes
    if lasso.picked.count == 1, let id = lasso.picked.first { return all.first { $0.id == id } }
    // A table picked up with what's written in it keeps its dots (its + dots above all).
    let tables = all.filter { lasso.picked.contains($0.id) && !$0.locked && $0.table != nil }
    // A group is one object: no dots of the things in it.
    return tables.count == 1 && (tables[0].group == nil || groupOf(pickedItems) == nil) ? tables[0] : nil
  }

  /// How far a dot has to be slid (screen points) before it's a drag and not a tap.
  private static let dotSlide: Float = 12

  /// The table in [id] with this many rows and columns (the last ones go, new ones come after them).
  func resizeTable(_ id: String, rows: Int, cols: Int) {
    guard let old = shapes.first(where: { $0.id == id }), let t = old.table else { return }
    var new = old
    new.geometry = .table(t.resized(rows, cols))
    if new == old { return }
    commit(remove: [.shape(old)], add: [.shape(new)])
    // Picked up with its writing, it stays that way.
    if lasso.picked.count > 1 && lasso.picked.contains(id) { setSelection(lasso.picked, menu: nil) } else { selectShape(new) }
  }

  var fingersDraw: Bool {
    switch canvas?.drawingPolicy {
    case .anyInput?: true
    case .pencilOnly?, nil: false
    default: !UIPencilInteraction.prefersPencilOnlyDrawing
    }
  }

  func draws(_ t: UITouch) -> Bool { !parent.viewOnly && (t.type == .pencil || fingersDraw) && !scribbles(t) && !onOpenText(t) }

  /// A touch that landed on the open text box or one of its dots and chips: it carries, sizes or
  /// types in the box, and never writes (the owner's iPad, 10 Dec 2026: with the pen picked and
  /// *Draw with finger* on, a finger tap opened a text box, and carrying it then drew a line behind it).
  func onOpenText(_ t: UITouch) -> Bool {
    guard let box = textEdit.view, let v = t.view else { return false }
    if v === box || v.isDescendant(of: box) { return true }
    return textEdit.handles.contains { v === $0 || v.isDescendant(of: $0) }
  }

  // MARK: Where things are

  func screenFrame(_ b: CGRect, by t: Affine = .identity) -> TaliCore.Rect {
    let z = zoom
    let a = t.apply(Pt(Float(b.minX), Float(b.minY))) * z, c = t.apply(Pt(Float(b.maxX), Float(b.maxY))) * z
    return TaliCore.Rect(min(a.x, c.x), min(a.y, c.y), max(a.x, c.x), max(a.y, c.y)).outset(SelectionHandles.pad)
  }

  private struct OnScreen {
    /// The dots that show and take touches (a curve's add dots only with room), on screen.
    var dots: [Pt]
    /// Each one's index in the shape's `handles()`, and whether it's an add dot.
    var ids: [Int]
    var adds: [Bool]
    var size: Float
    var area: TaliCore.Rect
  }

  private func onScreen(_ s: ShapeRow) -> OnScreen? {
    guard let b = s.geometry.bounds(s.size) else { return nil }
    let z = zoom
    let r = TaliCore.Rect(b.left * z, b.top * z, b.right * z, b.bottom * z)
    let all = s.geometry.handles().map { $0 * z }
    let ids = SelectionHandles.shown(s.geometry, dots: all)
    return OnScreen(dots: ids.map { all[$0] }, ids: ids, adds: ids.map { s.geometry.addsPoint($0) }, size: SelectionHandles.shapeSize(s.geometry, on: r), area: r.outset(SelectionHandles.pad))
  }

  /// Two or more lines picked up together (and nothing else) get joints that stretch them all
  /// together (Android's `lineJoints`): one at each end of the longest, or only at its free end
  /// when they meet at a point. [pickedShapeRows] is in the joints' order.
  var lineJoints: [LineJoint] {
    guard selectionCount >= 2, let b = lasso.bounds else { return [] }
    let rows = pickedShapeRows
    guard rows.count == selectionCount, ItemGroups.shared(rows.map { ($0.group, false) }) == nil else { return [] }
    return LineJoint.joints(rows.map(\.geometry), meet: 10 / zoom, minLength: 16 / zoom, centre: Pt(Float(b.midX), Float(b.midY)))
  }

  private func rotateHandle(_ frame: TaliCore.Rect) -> Pt {
    var dots: [Pt] = []
    if let s = activeShape, let on = onScreen(s), on.size >= SelectionHandles.tinyShape { dots = on.dots }
    return SelectionHandles.rotateHandle(frame, dots: dots)
  }

  private func chips(_ frame: TaliCore.Rect) -> [Pt] {
    [SelectionHandles.resizeChip(frame), SelectionHandles.moveChip(frame)] + (canRotate ? [rotateHandle(frame)] : [])
  }

  // MARK: Which touch edits

  /// A shape that picked itself up when it was drawn lets the pencil write inside it (she may be
  /// writing in the box she just drew); a finger still moves it, and so does the pencil with the Shapes tool.
  private func grab(at s: Pt, pencil: Bool) -> SelectionGrab? {
    guard let frame = lasso.bounds.map({ screenFrame($0) }) else { return nil }
    // A joint of several lines wins over the chips when it's the nearer.
    let z = zoom
    if let j = lineJoints.min(by: { ($0.at * z).dist(s) < ($1.at * z).dist(s) }) {
      let d = (j.at * z).dist(s)
      if d < SelectionHandles.hit, d <= SelectionHandles.resizeChip(frame).dist(s), d <= SelectionHandles.moveChip(frame).dist(s) { return .joint(j) }
    }
    if SelectionHandles.resizeChip(frame).dist(s) < SelectionHandles.hit { return .resize }
    if SelectionHandles.moveChip(frame).dist(s) < SelectionHandles.hit { return .move }
    if let shape = activeShape, let on = onScreen(shape),
      let i = SelectionHandles.dot(at: s, dots: on.dots, shapeSize: on.size, area: on.area, chips: chips(frame))
    {
      return .dot(on.ids[i], of: shape)
    }
    if canRotate, rotateHandle(frame).dist(s) < SelectionHandles.hit { return .turn }
    let writesThrough = lasso.soft && pencil && parent.tool != .shape
    return !writesThrough && frame.contains(s) ? .move : nil
  }

  /// Every watcher of the canvas's touches asks, in no set order, so the
  /// answer is worked out once per touch, from how things stood before any of them acted on it.
  func claim(_ t: UITouch) -> SelectionGrab? {
    let id = ObjectIdentifier(t)
    if let c = lasso.claim, c.touch == id, c.began == t.timestamp { return c.grab }
    var grab: SelectionGrab?
    if let canvas, !parent.viewOnly, textEdit.view == nil {
      grab = self.grab(at: Pt(t.location(in: canvas)), pencil: t.type == .pencil)
    }
    lasso.claim = (id, t.timestamp, grab)
    return grab
  }

  /// Whether the lasso's watcher follows this touch: one that took hold of the selection, or one
  /// that draws while the lasso is the tool (a finger that only scrolls still scrolls).
  func takes(_ t: UITouch) -> Bool {
    if t.type == .pencil { lasso.lock.lastPencilAt = Date() }
    // Followed, so the page doesn't scroll with it either; nothing comes of it (see lassoStep).
    if dismisses(t) { return true }
    if textEdit.view != nil { return false }
    if claim(t) != nil { return true }
    lasso.editSince = nil
    return parent.tool == .lasso && draws(t)
  }

  /// With any menu open (a tool's panel, the phone's tools, what's picked up), a pen or a finger that
  /// draws landing outside it only puts the menu away: nothing else comes of that touch, whatever the
  /// tool (the owner, 5 Dec 2026). What's picked up can still be taken hold of while its menu shows.
  /// Every watcher of the canvas's touches asks, so the answer is kept for the touch.
  func dismisses(_ t: UITouch) -> Bool {
    let id = ObjectIdentifier(t)
    if let d = lasso.dismissing, d.touch == id, d.began == t.timestamp { return true }
    guard canvas != nil, draws(t) else { return false }
    if parent.menuOpen {
      parent.onCloseMenus()
    } else {
      guard textEdit.view == nil, lasso.bounds != nil, claim(t) == nil else { return false }
      clearSelection()
    }
    lasso.dismissing = (id, t.timestamp)
    return true
  }

  // MARK: Dragging

  /// The page stays where it is while a touch has hold of what's picked up (or only put a menu away).
  func holdPage() {
    guard let canvas else { return }
    lasso.holdingPage = true
    if canvas.isDecelerating { canvas.setContentOffset(canvas.contentOffset, animated: false) }
    canvas.panGestureRecognizer.isEnabled = false
  }

  /// Scrolling is back, once everything that watched the touch has finished with it: the scroll view
  /// waits for the selection's watcher to fail, which it does as the finger lifts, and switched back
  /// on before that it took a hard swipe for a flick and threw the page (the owner, 5 Dec 2026).
  func freePage() {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.lasso.drag == nil, !self.lasso.swallowing else { return }
      self.lasso.holdingPage = false
      self.canvas?.panGestureRecognizer.isEnabled = true
    }
  }

  func beginDrag(_ grab: SelectionGrab, at p: Pt) {
    guard let canvas, let b = lasso.bounds else { return }
    endThicknessPreview()
    switch grab {
    case .resize:
      lasso.drag = .scale(from: p)
      startMoveSnap()
    case .move:
      lasso.drag = .move(from: p)
      startMoveSnap()
    case .turn: lasso.drag = .turn(from: p, pivot: Pt(CGPoint(x: b.midX, y: b.midY)), facing: selectionFacing(), angle: 0)
    case let .dot(i, shape):
      // Where on the dot she grabbed it is kept, so the shape doesn't jump to the pen tip.
      lasso.drag = .dot(index: i, grab: shape.geometry.handles()[i] - p, base: shape, live: shape)
      lasso.dotFrom = p
      lasso.dotMoved = false
      startSnap(skipping: [shape.id])
    case let .joint(j):
      let rows = pickedShapeRows
      lasso.drag = .joint(j, grab: j.at - p, base: rows, share: 1, live: rows)
      startSnap(skipping: lasso.picked)
    }
    // The pen doesn't write while it edits; should a stroke come in anyway, `sync` drops it.
    lasso.editSince = Date().addingTimeInterval(-0.2)
    // Nor does the page scroll under it: with a finger, the scroll view took the touch partway
    // through the move (cancelling it) and scrolled the page (the owner, 30 Nov 2026). On again
    // when it's put down; two fingers still pinch.
    holdPage()
    lasso.menuTicket += 1
    parent.onSelection(nil)
    lasso.transform = .identity
    lasso.before = canvas.drawing
    // A shape just made may still show its live copy over the page: it's carried now.
    shapeTool.layer.path = nil
    if hold.live == nil { hold.layer.path = nil }
    // What the last drag left in the overlay goes now: this one fills it afresh.
    lasso.overlayTicket += 1
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    lasso.shapeLayer.sublayers = nil
    lasso.shapeLayer.setAffineTransform(.identity)
    CATransaction.commit()
    let t0 = CACurrentMediaTime()
    liftShapes()
    let t1 = CACurrentMediaTime()
    liftInk()
    FrameMeter.shared.event("lift: shapes \(Int((t1 - t0) * 1000))ms, writing \(Int((CACurrentMediaTime() - t1) * 1000))ms")
    // Seen in the frame the page shows itself without it.
    revealCarried()
    drawChrome()
  }

  /// The picked-up writing leaves the canvas's drawing (and so the page) for the overlay while it's
  /// carried. It's carried whole, as Android draws a selection being dragged: what its page hid of it
  /// (Write between pages off) shows while it moves, and once it's put down it's drawn only as far as
  /// the page it now starts on (its points are all kept, so moved onto the page it shows in full).
  private func liftInk() {
    guard let before = lasso.before else { return }
    var up: [InkStroke] = [], left: [PKStroke] = []
    for (i, s) in before.strokes.enumerated() {
      guard i < stored.count, lasso.picked.contains(stored[i].stroke.id) else {
        left.append(s)
        continue
      }
      up.append(stored[i].stroke)
    }
    lasso.carriedStrokes = up
    lasso.carriedDetail = 1
    guard let l = carriedInkLayer(up) else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    lasso.shapeLayer.addSublayer(l)
    CATransaction.commit()
    loading = true
    setDrawing(PKDrawing(strokes: left))
    loading = false
  }

  func continueDrag(to p: Pt) {
    guard canvas != nil, let drag = lasso.drag, let b = lasso.bounds else { return }
    switch drag {
    case let .move(from):
      // Carried so the point she grabbed is under the pen, locking onto nearby shapes.
      var by = p - from
      if let moving = lasso.snap.moving {
        let r = Snap.move(moving.moved(by.x, by.y), lasso.snap.targets, lasso.snap.session)
        by = by + r.offset
        showSnap(r.guides)
      }
      lasso.transform = .translate(by.x, by.y)
    case let .scale(from):
      let box = TaliCore.Rect(b)
      lasso.transform = SelectionHandles.scale(box, from: from, to: p) { s in
        // Its far side or middle lines up with nearby shapes as it grows or shrinks.
        guard let moving = lasso.snap.moving, let own = moving.box else { return s }
        let snapped = Snap.scale(own, anchor: Pt(box.left, box.top), s, lasso.snap.targets, lasso.snap.session, middleOnly: moving.middleOnly)
        showSnap(snapped.guides)
        return snapped.scale
      }
      sharpenCarriedInk(for: lasso.transform.scaleFactor)
    case let .turn(from, pivot, facing, _):
      let angle = SelectionHandles.turn(about: pivot, from: from, to: p, facing: facing)
      lasso.drag = .turn(from: from, pivot: pivot, facing: facing, angle: angle)
      lasso.transform = .rotateAround(pivot, angle)
    case let .dot(index, grab, base, _):
      if p.dist(lasso.dotFrom) * zoom > Self.dotSlide { lasso.dotMoved = true }
      // A table's + can be tapped as well as dragged, so a small slip of the pen isn't a drag yet.
      if base.table != nil, !lasso.dotMoved { return }
      // A dot dragged onto another shape's corner or edge locks on there; else it lines up with
      // other shapes' sides, middles and corners.
      let dragged = base.geometry.dragging(index, to: p + grab, snappingTo: lasso.snap.targets, lasso.snap.session)
      var live = base
      live.geometry = dragged.shape
      live.locked = false
      lasso.drag = .dot(index: index, grab: grab, base: base, live: live)
      showSnap(dragged.guides)
      showLive(live)
      drawChrome()
      return
    case let .joint(j, grab, base, _, _):
      // Every line grows or shrinks by the same share of its length, along its own direction. The
      // joint's end snaps like one line's end, along its line: onto an edge it reaches, else lining
      // up with other shapes' sides, middles and corners.
      var k = j.share(at: p + grab)
      let raw = j.end(at: k)
      let onEdge = Snap.alongLine(j.pivot, raw, lasso.snap.targets, lasso.snap.session)
      let lined = onEdge == nil ? Snap.alongAngle(j.pivot, raw, lasso.snap.targets, lasso.snap.session) : nil
      if let q = onEdge ?? (lined?.guides.isEmpty == false ? lined?.at : nil) {
        k = j.share(at: q)
      } else if abs(k - 1) < 0.02 {
        k = 1
      }
      showSnap(onEdge.map { [SnapGuide.touch($0)] } ?? lined?.guides ?? [])
      let live = zip(base, j.fixedA).map { row, fixedA -> ShapeRow in
        var s = row
        s.geometry = LineJoint.lengthened(row.geometry, fixedA: fixedA, by: k)
        s.locked = false
        return s
      }
      lasso.drag = .joint(j, grab: grab, base: base, share: k, live: live)
      for s in live { showLive(s) }
      drawChrome()
      return
    }
    // The writing rides in the overlay with the rest (see liftInk).
    carryShapes(lasso.transform)
    drawChrome()
  }

  func endDrag(cancelled: Bool) {
    let t0 = CACurrentMediaTime()
    defer { FrameMeter.shared.event("put down \(Int((CACurrentMediaTime() - t0) * 1000))ms") }
    freePage()
    guard let canvas, var drag = lasso.drag else { return }
    // A + on a table, tapped: one more column or row.
    if case let .dot(i, grab, base, _) = drag, !cancelled, !lasso.dotMoved, let t = base.table, i >= t.addColumns {
      var more = base
      more.geometry = .table(i == t.addColumns ? t.resized(t.rows.count, t.cols.count + 1) : t.resized(t.rows.count + 1, t.cols.count))
      drag = .dot(index: i, grab: grab, base: base, live: more)
      showLive(more)
    }
    let t = lasso.transform
    let items = pickedItems
    lasso.drag = nil
    lasso.transform = .identity
    let changes: Bool
    switch drag {
    case let .dot(_, _, base, live): changes = !cancelled && live != base
    case let .joint(_, _, base, _, live): changes = !cancelled && live != base
    case .move, .scale, .turn: changes = !cancelled && t != .identity
    }
    // Everything back where it was, then the change is made in one step. When something changes,
    // the writing is put back only in what's stored (`inkBase`), not on screen: drawn back first, it
    // showed at its old place until the canvas caught up, beside the overlay at the new one.
    if let before = lasso.before {
      lasso.before = nil
      if changes {
        inkBase = before
      } else {
        loading = true
        setDrawing(before)
        loading = false
      }
    }
    restoreLifted(redraw: !changes)
    endSnap()
    // nil leaves the menu as it was; an edit keeps it away for a moment; a tap brings it back.
    var menu: Bool?
    switch drag {
    case let .dot(_, _, base, live):
      lasso.chipsBackAt = Date()
      if !cancelled, live != base {
        commit(remove: [.shape(base)], add: [.shape(live)])
        menu = false
      } else {
        showLive(base)
      }
    case let .joint(_, _, base, _, live):
      lasso.chipsBackAt = Date()
      if changes {
        commit(remove: base.map(PageItem.shape), add: live.map(PageItem.shape))
        menu = false
      } else {
        for s in base { showLive(s) }
        if !cancelled { menu = true }
      }
    case .move, .scale, .turn:
      if case .move = drag { lasso.chipsBackAt = Date() }
      if !cancelled, t != .identity {
        if case let .turn(_, _, _, angle) = drag { noteTurn(angle, items) }
        var moved = items.map { $0.transformed(t) }
        // Pictures land back on a page (in the same undo step).
        if let nudge = pageNudge(moved) { moved = moved.map { $0.transformed(nudge) } }
        commit(remove: items, add: moved)
        menu = false
      } else if !cancelled {
        menu = true
      }
    }
    inkBase = nil
    restack()
    // The carried copy goes in the frame the page shows it put down.
    dropShapes()
    setSelection(lasso.picked, menu: menu)
  }

  /// On A4 pages, pictures stay on a page: moved off (to the side or into a gap), the selection is
  /// nudged so its pictures sit in the nearest place on the page they overlap most. Writing picked
  /// up with them moves the same way, so nothing comes apart.
  private func pageNudge(_ items: [PageItem]) -> Affine? {
    guard paged else { return nil }
    let rects = items.compactMap(\.picture).filter { !$0.isFill }.map(\.rect)
    guard let u = rects.dropFirst().reduce(rects.first, { $0?.union($1) }) else { return nil }
    let on = Placing.ontoPage(u, pages: layout, count: pageCount)
    let dx = on.left - u.left, dy = on.top - u.top
    return dx == 0 && dy == 0 ? nil : .translate(dx, dy)
  }

  private func selectionFacing() -> Float {
    func area(_ s: ShapeRow) -> Float { s.geometry.bounds(s.size).map { $0.width * $0.height } ?? 0 }
    if let own = pickedShapeRows.filter({ $0.geometry.facing != nil }).max(by: { area($0) < area($1) }), let f = own.geometry.facing { return f }
    return pickedItems.first.flatMap { lasso.turnedBy[$0.id] } ?? 0
  }

  private func noteTurn(_ angle: Float, _ items: [PageItem]) {
    for item in items where item.shape?.geometry.facing == nil { lasso.turnedBy[item.id] = (lasso.turnedBy[item.id] ?? 0) + angle }
  }

  // MARK: Picking up

  /// [menu]: true shows the selection menu, false
  /// keeps it away for a moment (she just moved, turned or reshaped it), nil leaves it as it was.
  func setSelection(_ ids: Set<String>, menu: Bool?) {
    let same = ids == lasso.picked
    if !same { lasso.soft = false }
    lasso.menuClosed = menu.map { !$0 } ?? (same && lasso.menuClosed)
    lasso.picked = ids
    lasso.bounds = pickedItems.reduce(nil) { joined($0, CGRect($1.bounds)) }
    lasso.menuTicket += 1
    if lasso.menuClosed, lasso.bounds != nil {
      let ticket = lasso.menuTicket
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.menuBack) { [weak self] in
        guard let self, self.lasso.menuTicket == ticket, self.lasso.menuClosed, self.lasso.drag == nil else { return }
        self.lasso.menuClosed = false
        self.reportSelection()
      }
    }
    if lasso.bounds == nil { parent.onSelection(nil) }
    redrawSelection()
  }

  func selectShape(_ shape: ShapeRow, soft: Bool = false) {
    setSelection([shape.id], menu: true)
    lasso.soft = soft
  }

  /// The item under [p] (Android's `hitTest`). Writing and shapes win over text and pictures, which
  /// are under them; a PDF's own page is never found. Locked items are left alone unless they're
  /// asked for ([locked]) or anything goes ([anyLock]); [filter] is the lasso's choice of pens.
  /// Ink newer than [since] is left out: the dot a pen tap leaves isn't what the tap was on.
  /// [shapesOnly]: only a shape counts (the Shapes tool's tap), whatever lies over it.
  func item(at p: Pt, locked: Bool = false, anyLock: Bool = false, filter: (PenType?) -> Bool = { _ in true }, since: Date? = nil, shapesOnly: Bool = false) -> PageItem? {
    let r = Self.hitRadius / zoom
    func near(_ line: [Pt], _ reach: Float) -> Bool {
      if line.count == 1 { return line[0].dist(p) <= reach }
      return line.indices.dropLast().contains { Geo.distToSegment(p, line[$0], line[$0 + 1]) <= reach }
    }
    func wanted(_ item: PageItem) -> Bool { (anyLock || item.locked == locked) && filter(item.pen) }
    var top: PageItem?
    func offer(_ item: PageItem) {
      if top.map({ item.z >= $0.z }) ?? true { top = item }
    }
    func onInk(_ s: InkStroke) -> Bool { s.bounds.outset(r).contains(p) && wanted(.ink(s)) && near(s.inputs.points.map { Pt($0.x, $0.y) }, r + s.size / 2) }
    // Writing is drawn by the notebook now (see OwnInk), which remembers when each stroke began.
    let fresh = since.map(ownStrokes(since:)) ?? []
    for (key, s) in stored where !shapesOnly {
      if let since, key.created >= since.timeIntervalSinceReferenceDate || fresh.contains(s.id) { continue }
      if onInk(s) { offer(.ink(s)) }
    }
    for s in lockedInk where !shapesOnly && onInk(s) { offer(.ink(s)) }
    for sh in shapes where wanted(.shape(sh)) {
      guard let b = sh.geometry.bounds(sh.size), b.outset(r).contains(p), sh.geometry.paths(sh.size).contains(where: { near($0, r + sh.size / 2) }) else { continue }
      offer(.shape(sh))
    }
    if let top { return top }
    if shapesOnly { return nil }
    if let text = texts.filter({ wanted(.text($0)) && TextLook.frame($0).contains(CGPoint(p)) }).max(by: { $0.z < $1.z }) { return .text(text) }
    let under = (pictures + fills.map(\.picture)).filter { wanted(.picture($0)) && !$0.pdfPage && $0.rect.contains(p) }
    return under.max { $0.z < $1.z }.map(PageItem.picture)
  }

  // MARK: Drawing it

  func drawChrome() {
    guard let canvas else { return }
    chromeZoom = canvas.zoomScale
    var c = SelectionChrome()
    c.guides = lasso.snap.guides
    c.zoom = CGFloat(zoom)
    defer { lasso.chrome.show(c, over: canvas) }
    guard let b = lasso.bounds else { return }
    let z = zoom
    let idle = screenFrame(b)
    let shape = activeShape
    let alone = shape != nil && selectionCount == 1
    // On whole pixels, so all four dashed edges look equally crisp.
    func box(_ r: TaliCore.Rect) -> CGRect { CGRect(r).integral.insetBy(dx: 0.5, dy: 0.5) }
    var reshaping: Int?
    switch lasso.drag {
    case let .turn(_, pivot, facing, angle)?:
      let pad = SelectionHandles.pad / z
      let l = Float(b.minX) - pad, t = Float(b.minY) - pad, r = Float(b.maxX) + pad, bottom = Float(b.maxY) + pad
      c.outline = [Pt(l, t), Pt(r, t), Pt(r, bottom), Pt(l, bottom)].map { CGPoint(lasso.transform.apply($0) * z) }
      var line = false
      if alone, case .line? = shape?.geometry { line = true }
      c.angle = Measure.Badge(label: "\(SelectionHandles.turnDegrees(facing + angle, line: line))°", at: pivot * z)
      return
    case .scale?:
      let r = screenFrame(b, by: lasso.transform)
      c.frame = box(r)
      c.resizeChip = CGPoint(SelectionHandles.resizeChip(r))
      if alone, let g = shape?.geometry.transformed(lasso.transform) { c.hints = squareHint(g, circleDot: false) }
      return
    case .move?:
      if !alone { c.frame = box(screenFrame(b, by: lasso.transform)) }
      return
    case let .dot(index, _, base, live)?:
      reshaping = index
      // A table's + dots come after its lines, however many there are by now.
      if let was = base.table, let now = live.table, index >= was.addColumns { reshaping = now.addColumns + index - was.addColumns }
    case let .joint(j, _, _, share, _)?:
      let pivot = CGPoint(j.pivot * z), end = CGPoint(j.end(at: share) * z)
      c.jointLine = (pivot, end)
      c.jointPivot = pivot
      c.joints = [end]
      // Beside the fixed end, on the side away from the joint, where the hand isn't.
      let away = (j.pivot - j.end(at: share)).normalized()
      let label = "\(Int((share * 100).rounded()))%"
      c.angle = Measure.Badge(label: label, at: j.pivot * z + (away == .zero ? Pt(0, 1) : away) * (SelectionChromeView.badgeWidth(label) / 2 + 14))
      return
    case nil: break
    }
    if !alone { c.frame = box(idle) }
    if reshaping == nil {
      c.resizeChip = CGPoint(SelectionHandles.resizeChip(idle))
      c.moveChip = CGPoint(SelectionHandles.moveChip(idle))
      c.chipsBackAt = lasso.chipsBackAt
      if canRotate { c.rotate = (CGPoint(rotateHandle(idle)), CGFloat(idle.bottom)) }
      let joints = lineJoints
      if joints.count > 1 {
        c.jointLine = (CGPoint(joints[0].at * z), CGPoint(joints[1].at * z))
        c.joints = joints.map { CGPoint($0.at * z) }
      } else if let j = joints.first {
        c.jointLine = (CGPoint(j.pivot * z), CGPoint(j.at * z))
        c.jointPivot = CGPoint(j.pivot * z)
        c.joints = [CGPoint(j.at * z)]
      }
    }
    guard let shape, let on = onScreen(shape) else { return }
    // Smaller dots on a small shape; none on a tiny one (it's moved and resized whole).
    if on.size >= SelectionHandles.tinyShape || reshaping != nil {
      c.dots = on.dots.indices.filter { !on.adds[$0] }.map { CGPoint(on.dots[$0]) }
      let adds = on.dots.indices.filter { on.adds[$0] }.map { CGPoint(on.dots[$0]) }
      if shape.table != nil { c.plusDots = adds } else { c.addDots = adds }
      c.dotRadius = CGFloat(SelectionHandles.dotRadius(shapeSize: on.size))
    }
    let origin = Pt(canvas.bounds.origin)
    let avoid = chips(idle).map { (at: $0 - origin, radius: Float(17)) } + on.dots.map { (at: $0 - origin, radius: Float(10)) }
    let menu = reshaping == nil ? TaliCore.Rect(idle.center.x - 130 - origin.x, idle.top - 70 - origin.y, idle.center.x + 130 - origin.x, idle.top - 2 - origin.y) : nil
    let phase: Measure.Phase = reshaping.map { .changing(dot: $0) } ?? .idle(frame: idle)
    c.badges = Measure.badges(shape.geometry, phase, toScreen: { $0 * z }, width: SelectionChromeView.badgeWidth).map { badge in
      let spot = Measure.clearSpot(
        badge.at - origin, w: SelectionChromeView.badgeWidth(badge.label), h: Measure.badgeHeight,
        screen: (Float(canvas.bounds.width), Float(canvas.bounds.height)), avoid: avoid, menu: menu)
      return Measure.Badge(label: badge.label, at: spot + origin)
    }
    c.hints = radiusHint(shape.geometry, dot: reshaping) + (reshaping == nil ? [] : squareHint(shape.geometry, circleDot: true))
  }

  /// So she can see it locked on square or round. A circle's own dot shows its radius instead.
  private func squareHint(_ g: ShapeGeometry, circleDot: Bool) -> [(from: CGPoint, to: CGPoint, centre: Bool)] {
    let z = zoom
    if g.isSquare, case let .poly(points, _, _, _, _) = g { return [(CGPoint(points[0] * z), CGPoint(points[2] * z), false)] }
    if g.round, case let .ellipse(_, rx, _, _, _) = g, rx > 4, !(circleDot && g.isCircle) {
      return [(CGPoint(g.ellipsePoint(0.75 * .pi) * z), CGPoint(g.ellipsePoint(1.75 * .pi) * z), false)]
    }
    return []
  }

  private func radiusHint(_ g: ShapeGeometry, dot: Int?) -> [(from: CGPoint, to: CGPoint, centre: Bool)] {
    let z = zoom
    let ends: (Pt, Pt)
    switch g {
    case let .ellipse(center, _, _, _, _) where g.isCircle: ends = (center, g.ellipsePoint(0))
    case let .sector(center, _, _, _) where dot == 2: ends = (center, g.handles()[2])
    case let .arc(center, _, _, _, false) where dot == 2: ends = (center, g.handles()[2])
    default: return []
    }
    if ends.0.dist(ends.1) * z < SelectionHandles.tinyShape / 2 { return [] }
    return [(CGPoint(ends.0 * z), CGPoint(ends.1 * z), true)]
  }
}

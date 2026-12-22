import PencilKit
import TaliCore
import UIKit

/// What's picked up (by the lasso's loop, a tap, or a shape just drawn) and what the touch on it is doing.
@MainActor
struct LassoState {
  /// The writing being carried, and how much finer than the screen its picture is drawn: a resize
  /// that grows it well past that has it drawn again finer, so a tiny stroke pulled big in one go
  /// doesn't show blocky while it's dragged (the owner, 2 Dec 2026). Only the carried picture.
  var carriedStrokes: [InkStroke] = []
  var carriedDetail: CGFloat = 1
  /// The touches that draw the lasso's loop or take hold of the selection (a watcher like
  /// hold-to-shape's: a pan recogniser was allowed to begin on PKCanvasView but never began).
  var pan: StrokeWatcher?
  var hold: UILongPressGestureRecognizer?
  /// The loop being drawn, in world units.
  var loop: [Pt] = []
  /// Everything picked up, by id (writing, shapes, text, pictures and fills alike), and its bounds.
  var picked: Set<String> = []
  var bounds: CGRect?
  /// The page's items as they were before what's picked up was lifted off it to be carried.
  var lifted: UnderItems?
  /// What's picked up includes pictures at the back or fills: the page's back tiles change too.
  var liftedBack = false
  let shapeLayer = CALayer()
  /// The touch moving, resizing, turning or reshaping what's picked up, how far it has taken it, and
  /// the drawing before it began.
  var drag: SelectionDrag?
  var transform = Affine.identity
  /// Where the touch on a dot landed (world units), and whether it has really been dragged since.
  var dotFrom = Pt.zero
  var dotMoved = false
  var before: PKDrawing?
  /// The shape picked itself up when it was drawn: the pen still writes inside it (Android's `softSelection`).
  var soft = false
  /// The menu steps aside after an edit and comes back by itself; a newer ticket calls that off.
  var menuClosed = false
  var menuTicket = 0
  /// Ink and arcs have no direction of their own: how far each was turned, so the next turn's badge carries on.
  var turnedBy: [String: Float] = [:]
  var claim: (touch: ObjectIdentifier, began: TimeInterval, grab: SelectionGrab?)?
  /// A touch has hold of the page's items: the page itself doesn't scroll (see holdPage).
  var holdingPage = false
  /// The touch being followed only put a menu away.
  var swallowing = false
  /// A touch that landed outside an open menu and only put it away (it writes nothing).
  var dismissing: (touch: ObjectIdentifier, began: TimeInterval)?
  /// PencilKit strokes begun after this belong to a touch that was editing the selection: dropped.
  var editSince: Date?
  var chipsBackAt: Date?
  /// A newer ticket calls off taking the carried items' overlay away (see `dropShapes`), or showing
  /// it (see `revealCarried`).
  var overlayTicket = 0
  var revealTicket = 0
  /// Where a hold offered Paste (world units).
  var pasteAt: CGPoint?
  /// Where the lasso's touch last was (world units).
  var lastAt: CGPoint = .zero
  /// Carrying what's picked up near a screen edge scrolls the page.
  var edge: EdgeScroller?
  let loopLayer = CAShapeLayer()
  let chrome = SelectionChromeView()
  /// What this drag snaps to and the guides it shows (see Snapping.swift).
  var snap = SnapState()
  /// The padlock shown as things lock and unlock, and the finger held on a locked item (see Lock.swift).
  var lock = LockState()
  /// The screenshot lasso's flash, and the pictures it has taken (see ScreenshotLasso.swift).
  var shot = ShotState()
}

/// The lasso and the selection menu's actions (Android's `NoteCanvasView` lasso, `finishLasso`,
/// `withFills`, the selection menu and hold-to-paste): a dashed loop picks up whatever it touches,
/// free form whatever the pen passes over, a dashed frame shows it, and the menu copies, cuts,
/// duplicates, boxes, deletes, recolours, mirrors, arranges and locks it. Moving, resizing and
/// turning it are in SelectionEdit.swift. Holding still on the page with something copied offers
/// Paste there.
extension NoteCanvas.Coordinator: UIGestureRecognizerDelegate {
  static let pasteHold: TimeInterval = 0.6
  static let duplicateOffset: Float = 24
  static let frameGap: Float = 12

  func installSelection(on v: PKCanvasView) {
    let pan = StrokeWatcher(target: nil, action: nil)
    pan.delegate = self
    pan.accepts = { [weak self] t in self?.takes(t) ?? false }
    pan.began = { [weak self] t, _ in self?.lassoStep(.began, t) }
    pan.moved = { [weak self] t, e in
      // The loop takes every sample; a drag only where the touch is now (redrawing what's carried
      // for each sample would fall behind the pen).
      let samples = self?.lasso.drag == nil ? e.coalescedTouches(for: t) ?? [t] : [t]
      let t0 = CACurrentMediaTime()
      if self?.lasso.drag != nil { FrameMeter.shared.note(.move) }
      for s in samples { self?.lassoStep(.changed, s) }
      FrameMeter.shared.noteWork(self?.lasso.drag != nil ? "drag" : "lasso", since: t0)
    }
    pan.ended = { [weak self] cancelled in self?.lassoStep(cancelled ? .cancelled : .ended, nil) }
    pan.isEnabled = false
    v.addGestureRecognizer(pan)
    lasso.pan = pan
    // A touch the watcher follows (the lasso's loop, a drag on the selection) doesn't scroll; two fingers still do.
    v.panGestureRecognizer.require(toFail: pan)
    let hold = UILongPressGestureRecognizer(target: self, action: #selector(pasteHold(_:)))
    hold.minimumPressDuration = Self.pasteHold
    hold.allowableMovement = 8
    hold.delegate = self
    v.addGestureRecognizer(hold)
    lasso.hold = hold
    (v as? NoteCanvasView)?.ownHolds.append(hold)
    lasso.loopLayer.lineWidth = 1.5
    lasso.loopLayer.lineDashPattern = [5, 5]
    lasso.loopLayer.zPosition = 10
    v.layer.addSublayer(lasso.loopLayer)
    lasso.shapeLayer.zPosition = 9
    v.layer.addSublayer(lasso.shapeLayer)
    v.addSubview(lasso.chrome)
    let edge = EdgeScroller(.selection) { [weak self] in self }
    edge.scrolled = { [weak self] in self?.pageScrolledUnderTheCarried() }
    lasso.edge = edge
    installLock(on: v)
    installPickHold(on: v)
    installShotFlash(on: v)
  }

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
    // The hold and every touch watcher (hold-to-shape, the eraser, a finger held on a lock)
    // run alongside everything; the lasso alongside PencilKit's own recognisers (scrolling waits for
    // it to fail instead).
    if g === lasso.hold || g === textEdit.tap || g === endlessPinch.recognizer || (g is StrokeWatcher && g !== lasso.pan) { return true }
    if g === lasso.pan { return other !== canvas?.panGestureRecognizer }
    return false
  }

  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    // A tap inside the text box being typed in is the text box's own (placing the cursor), not "done".
    if g === textEdit.tap, let hit = touch.view {
      for own in textEdit.ownViews where hit === own || hit.isDescendant(of: own) { return false }
    }
    // A touch that took hold of the selection is the selection's alone: no tap on what's under it, no Paste.
    if g === textEdit.tap || g === lasso.hold, dismisses(touch) || claim(touch) != nil { return false }
    // Not on a locked item: that hold unlocks it.
    if g === lasso.hold, item(at: worldPoint(of: touch), locked: true) != nil { return false }
    return true
  }

  func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
    if g === lasso.hold { return !Clipboard.items.isEmpty && !parent.viewOnly && textEdit.view == nil }
    // A text box picked up but not yet typed in is carried by a drag and opened by a tap; once
    // typing, touches in it are the text's own.
    if let v = textEdit.view, g.view === v { return !textEdit.typing }
    return true
  }

  private func world(_ g: UIGestureRecognizer) -> CGPoint {
    guard let canvas else { return .zero }
    let p = g.location(in: canvas)  // content coordinates (the scroll view's bounds origin is its offset)
    return CGPoint(x: p.x / canvas.zoomScale, y: p.y / canvas.zoomScale)
  }

  // MARK: Drawing the loop and moving

  /// One step of the watcher's touch: [t] is nil when it ends (it ends where it last was). A touch
  /// that took hold of the selection drags it; any other, with the lasso, draws the loop.
  func lassoStep(_ phase: UIGestureRecognizer.State, _ t: UITouch?) {
    guard let canvas else { return }
    if let t {
      let q = t.location(in: canvas)
      lasso.lastAt = CGPoint(x: q.x / canvas.zoomScale, y: q.y / canvas.zoomScale)
    }
    let p = Pt(lasso.lastAt)
    switch phase {
    case .began:
      if let t, dismisses(t) {
        lasso.swallowing = true
        holdPage()
      } else if let t, let grab = claim(t) {
        beginDrag(grab, at: p)
      } else {
        clearSelection()
        lasso.loop = [p]
      }
    case .changed:
      if lasso.swallowing { return }
      if lasso.drag != nil {
        continueDrag(to: p)
        if let t, case .move? = lasso.drag {
          let q = t.location(in: canvas)
          lasso.edge?.carry(CGPoint(x: q.x - canvas.bounds.minX, y: q.y - canvas.bounds.minY))
        }
      } else if !lasso.loop.isEmpty {
        lasso.loop.append(p)
        drawLoop()
      }
    case .ended, .cancelled, .failed:
      lasso.edge?.carry(nil)
      // Scrolling is off while something's carried (beginDrag): always on again once the touch is over.
      let swallowed = lasso.swallowing
      lasso.swallowing = false
      freePage()
      if swallowed { return }
      if lasso.drag != nil {
        endDrag(cancelled: phase != .ended)
      } else if phase == .cancelled {
        // A second finger came down: it's a pinch or scroll, not a loop.
        lasso.loop = []
        lasso.loopLayer.path = nil
      } else {
        finishLasso()
      }
    default: break
    }
  }

  /// The page scrolled while what's picked up was held at an edge: it stays under the finger or pen.
  private func pageScrolledUnderTheCarried() {
    guard let canvas, case .move? = lasso.drag, let s = lasso.edge?.at else { return }
    let z = canvas.zoomScale
    lasso.lastAt = CGPoint(x: (s.x + canvas.bounds.minX) / z, y: (s.y + canvas.bounds.minY) / z)
    continueDrag(to: Pt(lasso.lastAt))
  }

  /// The loop is done (Android's `finishLasso`): the screenshot lasso takes its picture; a tap picks
  /// up what's under it; the lasso whatever its loop touches; free form whatever the path passes
  /// over, plus everything in the loop if it comes back round. A fill and its outline come together.
  /// The rectangle lasso's box as a loop (from where she started to where she is), or nil when it
  /// isn't the rectangle (Android's `lassoRectOf`). The lasso takes what a loop goes round or touches.
  private func lassoRect(_ pts: [Pt]) -> [Pt]? {
    guard LassoSettings.rect, !LassoSettings.shot, let a = pts.first, let b = pts.last, pts.count >= 2 else { return nil }
    return [a, Pt(b.x, a.y), b, Pt(a.x, b.y), a]
  }

  private func finishLasso() {
    let traced = lasso.loop
    lasso.loop = []
    lasso.loopLayer.path = nil
    let box = lassoRect(traced)
    let path = box ?? traced
    // A rectangle counts as dragged once its corner has gone a little way (not by its path).
    let length = box != nil ? traced[0].dist(traced[traced.count - 1]) * zoom : Geo.pathLength(path) * zoom
    if LassoSettings.shot {
      if length >= Lasso.tapLength { takeScreenshot(path) }
      return
    }
    if length < Lasso.tapLength {
      // A tap with the lasso picks up whatever is under it, never a whole PDF page.
      if let end = path.last, let item = item(at: end, anyLock: LassoSettings.pickLocked, filter: LassoSettings.hits) { selectGroup(item) }
      return
    }
    guard let area = Rect.around(path) else { return }
    let free = LassoSettings.free, pickLocked = LassoSettings.pickLocked
    let reach = Lasso.freeReach / zoom
    // Free form: what the path passes over, plus what's inside when it goes round (about 60% of a
    // circle is enough; the rest is filled in along its circle).
    let poly = free ? Lasso.freeLoop(path, zoom: zoom) : path
    let loopArea = poly.flatMap { Rect.around($0) } ?? area
    let near = Rect(min(area.left, loopArea.left), min(area.top, loopArea.top), max(area.right, loopArea.right), max(area.bottom, loopArea.bottom)).outset(reach)
    let touched = pageItems.filter { item in
      guard !item.locked || pickLocked, LassoSettings.hits(item.pen), item.bounds.intersects(near) else { return false }
      if let poly, item.bounds.intersects(loopArea), Self.lassoTouches(item, poly) { return true }
      return free && Self.touchedBy(item, path, reach)
    }
    let picked = whole(touched.map(\.id))
    if !picked.isEmpty { UISelectionFeedbackGenerator().selectionChanged() }
    setSelection(Set(picked), menu: true)
  }

  /// Whether the lasso loop [poly] picks up [item]: anything it touches. A whole PDF page is never
  /// picked up, however much of it the loop holds: it's the page itself.
  static func lassoTouches(_ item: PageItem, _ poly: [Pt]) -> Bool {
    switch item {
    case .ink(let s): Lasso.touchesPath(s.inputs.points.map { Pt($0.x, $0.y) }, poly)
    case .shape(let s): s.geometry.paths(s.size).contains { Lasso.touchesPath($0, poly) }
    case .picture(let p): !p.pdfPage && Lasso.touchesRect(p.rect, poly)
    case .text(let t): Lasso.touchesRect(TaliCore.Rect(TextLook.textFrame(t)), poly)
    }
  }

  /// Free form: whether the traced [path] passes over or within [r] of [item].
  private static func touchedBy(_ item: PageItem, _ path: [Pt], _ r: Float) -> Bool {
    switch item {
    case .ink(let s): Lasso.nearPath(s.inputs.points.map { Pt($0.x, $0.y) }, path, r)
    case .shape(let s): s.geometry.paths(s.size).contains { Lasso.nearPath($0, path, r) }
    case .picture(let p): !p.pdfPage && Lasso.nearRect(p.rect, path, r)
    case .text(let t): Lasso.nearRect(TaliCore.Rect(TextLook.textFrame(t)), path, r)
    }
  }

  /// A fill and the drawing around it move as one: [ids] with every area fill outlined by something
  /// in it, and every outline stroke of any fill in it. Only the eraser treats them apart.
  func withFills(_ ids: [String], pickLocked: Bool = LassoSettings.pickLocked) -> [String] {
    let known = fills.map(\.picture).map { FillGroup.Fill(id: $0.id, walls: $0.walls, locked: $0.locked) }
    if known.isEmpty { return ids }
    var locked: [String: Bool] = [:]
    for item in pageItems { locked[item.id] = item.locked }
    return FillGroup.with(ids, fills: known, isLocked: { locked[$0] }, pickLocked: pickLocked)
  }

  /// Picks up [item], with everything it's grouped with, the fill it outlines or the outline around it if it's a fill.
  func selectGroup(_ item: PageItem) {
    setSelection(Set(whole([item.id])), menu: true)
  }

  func clearSelection() {
    endThicknessPreview()
    lasso.picked = []
    lasso.bounds = nil
    lasso.loop = []
    lasso.loopLayer.path = nil
    lasso.soft = false
    lasso.menuClosed = false
    lasso.menuTicket += 1
    drawChrome()
    parent.onSelection(nil)
  }

  /// The lasso is its closed, softly filled loop; free form a dotted trail of where she traced
  /// (closing up only once it comes round); the screenshot lasso shows the rectangle it will take.
  func drawLoop() {
    guard let canvas, !lasso.loop.isEmpty else { return }
    let z = canvas.zoomScale
    // Free form closes up (round the rest of its circle) once it goes far enough round.
    let freeShape = LassoSettings.free ? Lasso.freeLoop(lasso.loop, zoom: Float(z)) : nil
    let points = freeShape ?? lassoRect(lasso.loop) ?? lasso.loop
    let path = CGMutablePath()
    path.move(to: CGPoint(x: CGFloat(points[0].x) * z, y: CGFloat(points[0].y) * z))
    for p in points.dropFirst() { path.addLine(to: CGPoint(x: CGFloat(p.x) * z, y: CGFloat(p.y) * z)) }
    let open = LassoSettings.free && freeShape == nil
    if !open { path.closeSubpath() }
    if LassoSettings.shot, let area = Rect.around(lasso.loop) {
      path.addRect(CGRect(x: CGFloat(area.left) * z, y: CGFloat(area.top) * z, width: CGFloat(area.width) * z, height: CGFloat(area.height) * z))
    }
    lasso.loopLayer.strokeColor = SelectionChromeView.accent.cgColor
    lasso.loopLayer.fillColor = open && !LassoSettings.shot ? UIColor.clear.cgColor : SelectionChromeView.accent.withAlphaComponent(0x1C / 255).cgColor
    lasso.loopLayer.path = path
  }

  func redrawSelection() {
    if !lasso.loop.isEmpty { drawLoop() }
    drawChrome()
    reportSelection()
  }

  /// Tells the screen what's picked up and where, for the selection menu (Android's `publishSelection`).
  /// [moved]: only the page scrolled or zoomed under it: just its place goes, to the menu alone.
  /// Everything about it, every frame, made the whole notebook screen lay itself out again each
  /// frame, and scrolling and zooming with something picked up dropped frames (the owner, 2 Dec 2026).
  func reportSelection(moved: Bool = false) {
    guard let canvas, let b = lasso.bounds, lasso.drag == nil, !lasso.menuClosed else { return }
    let z = canvas.zoomScale
    let content = CGRect(x: b.minX * z, y: b.minY * z, width: b.width * z, height: b.height * z).insetBy(dx: -8, dy: -8)
    if moved {
      parent.onSelectionMoved(canvas.convert(content, to: nil))
      return
    }
    let items = pickedItems
    var info = SelectionInfo(rect: canvas.convert(content, to: nil), count: items.count, rotatable: canRotate)
    for item in items {
      switch item {
      case .ink(let s):
        info.hasDrawing = true
        if info.color == nil { info.color = UInt32(bitPattern: s.color) | 0xFF00_0000 }
        if info.lineSize == nil { info.lineSize = s.size }
        if info.line == nil { info.line = s.line.rawValue }
      case .shape(let s):
        info.hasDrawing = true
        if info.color == nil { info.color = UInt32(bitPattern: s.color) | 0xFF00_0000 }
        if info.lineSize == nil { info.lineSize = s.size }
        if info.line == nil { info.line = s.line }
      case .text(let t):
        if info.color == nil { info.color = UInt32(bitPattern: t.color) }
      case .picture:
        info.hasImage = true
      }
    }
    if items.count == 1, case .text(let t) = items[0] { info.textId = t.id }
    if items.count == 1, case .shape(let s) = items[0], !s.locked, case .function(let f) = s.geometry, f.isCustom { info.functionId = s.id }
    // The one table picked up, alone or with what's written in it.
    info.grouped = groupOf(items) != nil
    info.groupable = items.filter { !$0.isFill }.count > 1
    let tables = items.compactMap(\.shape).filter { !$0.locked && $0.table != nil }
    if !info.grouped, tables.count == 1, let s = tables.first, let t = s.table { info.table = TableInfo(id: s.id, rows: t.rows.count, cols: t.cols.count) }
    if items.count == 1, case .picture(let p) = items[0] { info.croppable = CropEdit.croppable(p) && !p.isFill }
    info.locked = !items.isEmpty && items.allSatisfy(\.locked)
    parent.onSelection(info)
  }

  // MARK: The menu's actions

  private func select(_ items: [PageItem], menu: Bool? = nil) {
    setSelection(Set(items.map(\.id)), menu: menu)
  }

  func copySelection() {
    let items = pickedItems
    guard !items.isEmpty else { return }
    Clipboard.items = items
    parent.onHint(items.count == 1 ? L("copied_hold_anywhere_to_paste_it") : L("copied_n_items_hold_anywhere_to", items.count))
  }

  /// Cuts the selection: onto the clipboard, then off the page (undo brings it back).
  func cutSelection() {
    let items = pickedItems
    guard !items.isEmpty else { return }
    Clipboard.items = items
    deleteSelection()
    parent.onHint(items.count == 1 ? L("cut_hold_anywhere_to_paste_it_2") : L("cut_n_items_hold_anywhere_to", items.count))
  }

  func deleteSelection() {
    let items = pickedItems
    clearSelection()
    commit(remove: items, add: [])
  }

  /// Copies of [items] moved by [m], with new ids, on top of everything. A fill copied with its
  /// outline keeps outlining the copies, so the copy is one filled shape too; a copied group is a
  /// group of its own.
  private func copiesOf(_ items: [PageItem], _ m: Affine) -> [PageItem] {
    var ids: [String: String] = [:]
    for item in items { ids[item.id] = newId() }
    var groups: [String: String] = [:]
    for g in items.compactMap(\.group) where groups[g] == nil { groups[g] = newId() }
    var z = topZ
    return items.map { item in
      z += 1
      let id = ids[item.id] ?? newId()
      switch item.transformed(m).withGroup(item.group.flatMap { groups[$0] }) {
      case .ink(var s):
        s.id = id
        s.z = z
        return .ink(s)
      case .shape(var s):
        s.id = id
        s.z = z
        return .shape(s)
      case .text(var t):
        t.id = id
        t.z = z
        return .text(t)
      case .picture(let p):
        return .picture(p.copy(id: id, z: z, walls: FillGroup.copiedWalls(p.walls, ids: ids)))
      }
    }
  }

  /// Copies a little down and to the right, and picks the copies up instead (Android: 24 units).
  func duplicateSelection() {
    let copies = copiesOf(pickedItems, .translate(Self.duplicateOffset, Self.duplicateOffset))
    guard !copies.isEmpty else { return }
    commit(remove: [], add: copies)
    select(copies)
  }

  /// A rectangle round what's picked up, drawn with the pen in use (its colour, thickness and line),
  /// a little clear of it, in one undo step. The rectangle is then what's picked up, on its own (the
  /// owner, 29 Nov 2026): moving or resizing it right away changes only the rectangle, not what's
  /// inside. Picked up together with the lasso, they move together like anything else.
  func boxSelection() {
    guard let bounds = lasso.bounds else { return }
    let b = TaliCore.Rect(bounds)
    let pen = shapePen
    let gap = Self.frameGap + pen.size / 2
    let box = ShapeGeometry.poly(points: [Pt(b.left - gap, b.top - gap), Pt(b.right + gap, b.top - gap), Pt(b.right + gap, b.bottom + gap), Pt(b.left - gap, b.bottom + gap)], closed: true)
    var frame = ShapeRow(id: newId(), geometry: box, pen: pen.type.rawValue, color: pen.color, size: pen.size, line: pen.lineStyle.rawValue)
    frame.z = topZ + 1
    commit(remove: [], add: [.shape(frame)])
    selectShape(frame)
  }

  // MARK: Hold to paste

  @objc func pasteHold(_ g: UILongPressGestureRecognizer) {
    guard g.state == .began, let canvas, !Clipboard.items.isEmpty else { return }
    let p = world(g)
    lasso.pasteAt = p
    // Whatever the touch had started there (a lasso, a dot of ink) is dropped, and should it move
    // on it writes nothing.
    lasso.loop = []
    lasso.loopLayer.path = nil
    dropTouchInk(began: Date().addingTimeInterval(-g.minimumPressDuration))
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    let z = canvas.zoomScale
    parent.onPasteOffer(canvas.convert(CGPoint(x: p.x * z, y: p.y * z), to: nil))
  }

  /// Pastes what's copied centred on where the hold was, picked up so it can be moved into place.
  func pasteAtOffer() {
    parent.onPasteOffer(nil)
    guard let at = lasso.pasteAt else { return }
    lasso.pasteAt = nil
    let items = Clipboard.items.sorted { $0.z < $1.z }
    guard let b = items.map(\.bounds).reduce(nil, { (all: TaliCore.Rect?, r) in all?.union(r) ?? r }) else { return }
    let copies = copiesOf(items, .translate(Float(at.x) - b.center.x, Float(at.y) - b.center.y))
    commit(remove: [], add: copies)
    select(copies)
  }

  // MARK: The menu's ⋯ part: colour, thickness, order, mirror

  /// Replaces what's picked up with [change] applied to each item, as one undo step, still picked up.
  private func change(_ change: (PageItem) -> PageItem) {
    let items = pickedItems
    guard !items.isEmpty else { return }
    let changed = items.map(change)
    commit(remove: items, add: changed)
    select(changed)
  }

  func recolourSelection(_ argb: UInt32) {
    let color = Int32(bitPattern: argb)
    change { item in
      switch item {
      case .ink(var s):
        s.color = PenSlot.inkColor(s.pen, color)
        s.locked = false
        return .ink(s)
      case .shape(let s): return .shape(s.recolored(color))
      case .text(var t):
        t.color = color
        return .text(t)
      case .picture: return item
      }
    }
  }

  /// Changes how the writing and shapes picked up are drawn: [size] thick and/or in [line] style
  /// (nil leaves that as it is). Pictures and text keep theirs.
  func restyleSelection(size: Float?, line: String?) {
    endThicknessPreview()
    // Slid back to where it was: nothing to save.
    guard size != nil || line != nil else { return }
    change { item in
      switch item {
      case .ink(let was):
        var s = was.restyled(size: size ?? was.size, line: line.flatMap(LineStyle.init(rawValue:)) ?? was.line)
        s.locked = false
        return .ink(s)
      case .shape(var s):
        s.size = size ?? s.size
        s.line = line ?? s.line
        s.locked = false
        return .shape(s)
      case .text, .picture: return item
      }
    }
  }

  /// Mirrors what's picked up around its own middle, left to right or upside down (one undo step).
  /// Writing, shapes, pictures and area fills flip; text moves to its mirrored place but keeps
  /// reading the right way.
  func mirrorSelection(horizontal: Bool) {
    guard let b = lasso.bounds else { return }
    let m = Affine.scaleAround(Pt(Float(b.midX), Float(b.midY)), horizontal ? -1 : 1, horizontal ? 1 : -1)
    change { item in
      switch item {
      case .picture(let p): return .picture(p.mirrored(m, horizontal: horizontal))
      case .text:
        let c = item.bounds.center, to = m.apply(c)
        return item.transformed(.translate(to.x - c.x, to.y - c.y))
      case .ink, .shape: return item.transformed(m)
      }
    }
  }

  /// Brings what's picked up in front of everything or sends it behind everything, keeping its own
  /// order. Pictures brought forward can cover shapes and text; sent back, they sit behind like paper.
  /// Writing, shapes and text sent back go under the pictures they lie on too, even pictures sent
  /// behind the writing earlier (`Arrange.plan`).
  func arrangeSelection(toFront: Bool) {
    let items = pickedItems
    guard !items.isEmpty else { return }
    func entry(_ item: PageItem) -> Arrange.Item {
      // Area fills lie with the paper (drawn under every shape), so nothing is sent under them.
      Arrange.Item(id: item.id, z: item.z, picture: item.picture != nil, front: item.picture?.front ?? false, box: item.bounds, page: item.isFill)
    }
    let othersNow = pageItems.filter { !lasso.picked.contains($0.id) }
    let others = othersNow.map(entry)
      + (pages?.pages.under.pdfPages.map { Arrange.Item(id: $0.id, z: 0, picture: true, box: TaliCore.Rect($0.rect), page: true) } ?? [])
    guard let plan = Arrange.plan(items.map(entry), others: others, toFront: toFront, top: topZ) else {
      parent.onHint(toFront ? L("already_in_front") : L("already_at_the_back"))
      return
    }
    var places: [String: (z: Int64, front: Bool)] = [:]
    for p in plan { places[p.id] = (p.z, p.front) }
    func placed(_ item: PageItem) -> PageItem {
      guard let place = places[item.id] else { return item }
      if case .picture(let p) = item { return .picture(p.inFront(place.front, z: place.z)) }
      return item.withZ(place.z)
    }
    let moving = items + othersNow.filter { places[$0.id] != nil }
    // The page changes in one go (its tiles go up together, see PageTiles).
    commit(remove: moving, add: moving.map(placed))
    select(items.map(placed))
    shapeZ = max(shapeZ, topZ)
    parent.onHint(toFront ? L("brought_to_the_front") : L("sent_to_the_back"))
  }

  // MARK: Thickness, shown while the slider moves

  /// The menu's thickness slider is moving: the selection is shown [size] thick straight away
  /// (saved once the slider is let go, in `restyleSelection`).
  func previewThickness(_ size: Float) {
    guard let canvas, lasso.bounds != nil, lasso.drag == nil else { return }
    if lasso.before == nil {
      lasso.before = canvas.drawing
      liftShapes()
      revealCarried()
    }
    guard let before = lasso.before else { return }
    loading = true
    setDrawing(PKDrawing(strokes: before.strokes.enumerated().map { i, pk in
      guard i < stored.count, lasso.picked.contains(stored[i].stroke.id) else { return pk }
      var s = stored[i].stroke
      s.size = size
      return canvasStroke(s)
    }))
    loading = false
    showThickness(size)
  }

  func endThicknessPreview() {
    guard lasso.drag == nil, let before = lasso.before, let canvas else { return }
    lasso.before = nil
    loading = true
    setDrawing(before)
    loading = false
    restoreLifted()
    dropShapes()
  }
}

func joined(_ a: CGRect?, _ b: CGRect?) -> CGRect? {
  switch (a, b) {
  case let (a?, b?): a.union(b)
  case let (a?, nil): a
  case let (nil, b?): b
  default: nil
  }
}

extension NoteCanvas.Coordinator {
  func unionOf(_ strokes: [InkStroke]) -> CGRect? {
    strokes.reduce(nil) { joined($0, CGRect($1.bounds)) }
  }

  /// With room for their sharp corners, which reach out past the line's own thickness.
  func unionOf(_ list: [ShapeRow]) -> CGRect? {
    list.reduce(nil) { all, s in
      let reach = CGFloat(ShapeOutline.cornerReach(size: s.size))
      return joined(all, s.geometry.bounds(s.size).map { CGRect($0).insetBy(dx: -reach, dy: -reach) })
    }
  }
}

extension NoteCanvas.Coordinator {
  /// Something lands on the canvas (from `NoteCanvasView.hitTest`, before any gesture sees it).
  func touchDown(_ event: UIEvent?) {
    if event?.allTouches?.contains(where: { $0.type == .pencil && $0.phase == .began }) ?? false { stopScrollForPen() }
  }

  /// The pen landing while the page still glides (or is being dragged) stops it where it is, so the
  /// stroke is written on the page as it stands; it used to be written while the page slid under it.
  /// Only Apple Pencil: a finger landing is the scroll view's own business, as before.
  func stopScrollForPen() {
    guard let canvas else { return }
    if canvas.isDecelerating {
      canvas.setContentOffset(canvas.contentOffset, animated: false)
    }
    let writes = ownInk != nil || [Tool.eraser, .lasso, .shape, .fill].contains(parent.tool)
    if writes, !parent.viewOnly, canvas.isDragging, [UIGestureRecognizer.State.began, .changed].contains(canvas.panGestureRecognizer.state) {
      // Turning the scroll view's pan off and on again ends the finger's drag here.
      canvas.panGestureRecognizer.isEnabled = false
      canvas.panGestureRecognizer.isEnabled = true
    }
  }
}

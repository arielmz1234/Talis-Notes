import PencilKit
import TaliCore
import UIKit

/// Every pen's ink is drawn live by the notebook, not by PencilKit: the stroke is smoothed as it's
/// written (Android's `PenSmoother`, so slow writing shows no jitter), kept to its page when Write
/// between pages is off (Android's split strokes), and shown with PencilKit's own renderer from the
/// very stroke that's kept. Nothing about it changes when the pen lifts: the live picture stays until
/// the canvas has drawn the kept stroke. The laser is drawn here too.
enum OwnInk {
  case laser
  /// The Text tool: where the touch lands, a text box (a drag sets its width).
  case text
  case straight(PenSlot)
  case trace(PenSlot)
}

struct OwnInkState {
  var watcher: StrokeWatcher?
  /// Fixed when the touch lands, so changing pens mid-stroke can't change what it writes.
  var mode: OwnInk?
  var laser = LaserState()
  var samples: [InkInput] = []
  var start = Pt.zero
  var end = Pt.zero
  var startTime: TimeInterval = 0
  var began = Date()
  /// The stroke in hand, as PencilKit will draw it once kept.
  var live = CALayer()
  /// Strokes just kept, still shown here until the canvas has drawn them.
  var handedIn: [CALayer] = []
  /// Strokes kept from here and when they began, so a scribble or a caught loop can take them back.
  var kept: [(id: String, began: Date)] = []
  /// Test builds: what's over the live stroke on the page's right side was logged for this stroke.
  var probed = false
  /// Test builds: where the live picture's stroke last ended, and when the pen last moved.
  var liveEnd: Pt?
  var movedAt: CFTimeInterval = 0
  var edgeLogged = false
}

extension NoteCanvas.Coordinator {
  /// Nil when the tool isn't one that writes (or she's only looking).
  var ownInk: OwnInk? {
    guard !parent.viewOnly else { return nil }
    switch parent.tool {
    case .laser: return .laser
    case .text: return .text
    case .pen(let id):
      let pen = parent.pens.first { $0.id == id } ?? PenSlot.defaults[0]
      return pen.straight ? .straight(pen) : .trace(pen)
    default: return nil
    }
  }

  var tracesOwnInk: Bool {
    if case .trace = ownInk { return true }
    return false
  }

  func installOwnInk(on v: PKCanvasView) {
    let w = StrokeWatcher(target: nil, action: nil)
    w.delegate = self
    w.accepts = { [weak self] t in self.map { $0.ownInk != nil && $0.draws(t) && !$0.dismisses(t) && $0.claim(t) == nil } ?? false }
    w.began = { [weak self] t, _ in self?.ownBegan(t) }
    w.moved = { [weak self] t, e in self?.ownMoved(t, e) }
    w.ended = { [weak self] cancelled in self?.ownEnded(cancelled) }
    v.addGestureRecognizer(w)
    // One finger or the pen draws; scrolling waits until it's clear this touch doesn't.
    v.panGestureRecognizer.require(toFail: w)
    own.watcher = w
    own.laser.layer.zPosition = 11
    v.layer.addSublayer(own.laser.layer)
    own.live.zPosition = 8
    v.layer.addSublayer(own.live)
  }

  func worldPoint(of t: UITouch) -> Pt {
    guard let canvas else { return .zero }
    let p = t.location(in: canvas)
    return Pt(Float(p.x / canvas.zoomScale), Float(p.y / canvas.zoomScale))
  }

  private func ownBegan(_ t: UITouch) {
    // In case the page was still gliding: it stops, and the stroke is written where the pen is.
    if t.type == .pencil { stopScrollForPen() }
    own.mode = ownInk
    switch own.mode {
    case .laser: laserBegan(worldPoint(of: t))
    case .text:
      own.start = worldPoint(of: t)
      own.end = own.start
      textPlaceDragged = false
    case .straight(let pen):
      own.began = Date()
      own.start = worldPoint(of: t)
      own.end = StraightLine.end(from: own.start, to: own.start)
      showLive(pen, StraightLine.inputs(own.start, own.end))
    case .trace(let pen):
      own.probed = false
      own.edgeLogged = false
      own.liveEnd = nil
      own.movedAt = CACurrentMediaTime()
      own.startTime = t.timestamp
      own.began = Date()
      own.samples = [sample(t)]
      showLive(pen, InkInputs(points: own.samples, tool: .stylus))
    case nil: break
    }
  }

  private func ownMoved(_ t: UITouch, _ e: UIEvent) {
    let touches = e.coalescedTouches(for: t) ?? [t]
    switch own.mode {
    case .laser: laserMoved(touches.map(worldPoint(of:)))
    case .text:
      own.end = worldPoint(of: touches.last ?? t)
      showTextPlace(from: own.start, to: own.end)
    case .straight(let pen):
      own.end = StraightLine.end(from: own.start, to: worldPoint(of: touches.last ?? t))
      showLive(pen, StraightLine.inputs(own.start, own.end))
    case .trace(let pen):
      own.samples += touches.map(sample)
      // The stroke just became a shape (hold-to-shape draws that), or was taken back (the press that
      // caught a loop): it isn't shown any more.
      if hold.live != nil || (hold.dropSince.map { own.began >= $0 } ?? false) {
        clearLive()
        return
      }
      // Where the pen is about to be, so the line keeps up with it; only what it really did is kept.
      // The guess is drawn after the stroke as it would be kept if the pen lifted now, never mixed
      // into it (averaged in, it bent the stroke's end, which then moved back on lifting), and only
      // where the pen is really heading (PredictionGuard: not past a turn, not far, not as it lifts).
      let ahead = (e.predictedTouches(for: t) ?? []).map(sample)
      let real = smoothed(pen, own.samples)
      let tail = ahead.isEmpty ? [] : PredictionGuard.tame(
        Array(smoothed(pen, own.samples + ahead).suffix(ahead.count)), after: real, raw: own.samples, zoom: Float(canvas?.zoomScale ?? 1))
      showLive(pen, InkInputs(points: real, tool: .stylus), tail: tail)
      if FrameMeter.enabled, let canvas, let window = canvas.window {
        let now = CACurrentMediaTime()
        let w = t.location(in: window)
        if !own.edgeLogged, w.x > window.bounds.width - 70 || w.y > window.bounds.height - 70 {
          own.edgeLogged = true
          FrameMeter.shared.event("pen near screen edge at \(Int(w.x)),\(Int(w.y)): \(Int((now - own.movedAt) * 1000))ms since last move, \(touches.count) samples")
        }
        own.movedAt = now
      }
      if FrameMeter.enabled, !own.probed, let canvas, t.location(in: canvas).x - canvas.bounds.minX > canvas.bounds.width * 0.55 {
        own.probed = true
        probeAbove(t)
      }
    case nil: break
    }
  }

  private func ownEnded(_ cancelled: Bool) {
    let mode = own.mode
    own.mode = nil
    switch mode {
    case .laser: laserEnded()
    case .text:
      textPlaceEnded(from: own.start, to: own.end, cancelled: cancelled)
    case .straight(let pen):
      forgetArrowLine()
      if cancelled { clearLive() } else { hand(pen, StraightLine.inputs(own.start, own.end), began: own.began) }
    case .trace(let pen):
      let inputs = InkInputs(points: smoothed(pen, own.samples), tool: .stylus)
      let began = own.began
      if FrameMeter.enabled, !cancelled, let end = inputs.points.last, let live = own.liveEnd {
        let gap = hypot(end.x - live.x, end.y - live.y)
        if gap > 4 {
          let m = mask(for: stroke(pen, inputs))
          let page = m?.bounds ?? .zero
          FrameMeter.shared.event("live ended \(Int(gap)) short at \(Int(end.x)),\(Int(end.y)) (live \(Int(live.x)),\(Int(live.y))); page right \(Int(page.maxX - CGFloat(end.x))) bottom \(Int(page.maxY - CGFloat(end.y))) mask-has-end \(m?.contains(CGPoint(x: CGFloat(end.x), y: CGFloat(end.y))) ?? true) samples \(own.samples.count)")
        }
      }
      own.samples = []
      if cancelled || hold.live != nil {
        forgetArrowLine()
        clearLive()
      } else {
        hand(pen, inputs, began: began, traced: true)
      }
    case nil: break
    }
  }

  private func smoothed(_ pen: PenSlot, _ points: [InkInput]) -> [InkInput] {
    PenSmoother.smooth(points, zoom: Float(canvas?.zoomScale ?? 1))
  }

  /// One pen sample as Android keeps them (see `InkStroke.from`): seconds since the stroke began,
  /// half of Apple's force as pressure, the tilt from upright and the way the pencil leans.
  private func sample(_ t: UITouch) -> InkInput {
    let p = worldPoint(of: t)
    let lean = t.type == .pencil ? t.azimuthAngle(in: canvas) : 0
    return InkInput(
      x: p.x, y: p.y, t: Float(max(t.timestamp - own.startTime, 0)), pressure: t.type == .pencil ? Float(min(max(t.force / 2, 0), 1)) : 0.5,
      tilt: Float(max(0, .pi / 2 - t.altitudeAngle)), orientation: Float(lean < 0 ? lean + 2 * .pi : lean))
  }

  private func stroke(_ pen: PenSlot, _ inputs: InkInputs, id: String = "") -> InkStroke {
    InkStroke(id: id, z: topZ + 1, pen: pen.type, tags: InkStroke.tags(for: pen), color: pen.inkColor, size: pen.size, inputs: inputs)
  }

  /// The stroke in hand drawn as the canvas will draw it once kept (its page's edge included), over
  /// the part of it on screen.
  /// [tail]: the pen's guessed next samples (already tamed), drawn on from the stroke's end.
  private func showLive(_ pen: PenSlot, _ inputs: InkInputs, tail: [InkInput] = []) {
    guard let canvas, !inputs.points.isEmpty else { return }
    let s = stroke(pen, inputs)
    var drawn: [InkInput]?
    if !tail.isEmpty {
      let modelled = s.drawnPoints
      if let end = modelled.last {
        // As wide and leaning as the stroke's end, so the guess never changes its width.
        drawn = modelled + tail.filter { $0.t > end.t }.map { InkInput(x: $0.x, y: $0.y, t: $0.t, pressure: end.pressure, tilt: end.tilt, orientation: end.orientation) }
      }
    }
    // Vector pieces drawn by Core Animation on the GPU, in page units scaled by the zoom: building
    // their paths is cheap, where rendering a picture of the whole stroke each move dropped 50-100
    // frames a second on an iPad Pro 10.5 (29 Nov 2026). PencilKit draws the kept stroke on lifting.
    let t0 = CACurrentMediaTime()
    let dark = canvas.overrideUserInterfaceStyle == .dark
    let pieces = s.livePieces(drawn: drawn, dark: dark)
    if let e = (drawn ?? s.drawnPoints).last { own.liveEnd = Pt(e.x, e.y) }
    let z = canvas.zoomScale
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    own.live.contents = nil
    // Just the stroke's own box (page units, a pen's width round it), not the page column: a layer
    // and mask as big as the whole notebook, zoomed in, ran past what Core Animation draws, and the
    // live stroke was cut on the page's right side until the kept one showed (the owner, 30 Nov 2026).
    var box = CGRect.null
    if let fill = pieces.fill { box = fill.boundingBoxOfPath }
    var widest: CGFloat = 0
    for (path, width) in pieces.lines {
      box = box.union(path.boundingBoxOfPath)
      widest = max(widest, width)
    }
    guard !box.isNull, box.width.isFinite, box.height.isFinite else {
      CATransaction.commit()
      return clearLive()
    }
    box = box.insetBy(dx: -(widest + 2), dy: -(widest + 2)).integral
    // Scaled about its own corner, which sits at the box's corner on the page (about its middle,
    // the live stroke sat a few points off the kept one when zoomed in).
    own.live.anchorPoint = .zero
    own.live.frame = CGRect(x: box.minX * z, y: box.minY * z, width: box.width * z, height: box.height * z)
    own.live.masksToBounds = false
    // Each piece is scaled by the zoom itself, not through the live layer's sublayerTransform: Core
    // Animation applies that to the mask as well, so the page's edge was scaled twice (inside the
    // page zoomed out, past it zoomed in), and the live stroke was cut near the page's right and
    // bottom edges, or ran past them (the owner, 29-30 Nov 2026).
    own.live.sublayerTransform = CATransform3DIdentity
    let scaled = CATransform3DMakeScale(z, z, 1)
    let wanted = pieces.fill != nil ? 1 : pieces.lines.count
    var layers = (own.live.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
    while layers.count < wanted {
      let l = CAShapeLayer()
      l.anchorPoint = .zero
      l.lineCap = .round
      l.lineJoin = .round
      own.live.addSublayer(l)
      layers.append(l)
    }
    for extra in layers[wanted...] { extra.removeFromSuperlayer() }
    // Each piece's own space is page units (its bounds start at the box's corner), placed at the
    // live layer's corner.
    for l in layers.prefix(wanted) {
      l.bounds = box
      l.position = .zero
      l.transform = scaled
    }
    if let fill = pieces.fill {
      layers[0].path = fill
      layers[0].fillColor = pieces.colour
      layers[0].strokeColor = nil
      layers[0].lineWidth = 0
    } else {
      for (k, (path, width)) in pieces.lines.enumerated() {
        layers[k].path = path
        layers[k].fillColor = nil
        layers[k].strokeColor = pieces.colour
        layers[k].lineWidth = width
      }
    }
    // Kept to its page, as the kept stroke is: the page's edge, cut to the stroke's own box. The
    // whole page as the mask (mostly far up and left of a stroke near its right or bottom edge) was
    // drawn by Core Animation only so far, and the live stroke was cut near those two edges until the
    // kept one showed (the owner, 30 Nov 2026); near the top and left edges it was fine.
    if let page = mask(for: s)?.bounds {
      let inside = page.intersection(box)
      if inside == box {
        own.live.mask = nil
      } else {
        let ml = (own.live.mask as? CAShapeLayer) ?? CAShapeLayer()
        ml.frame = own.live.bounds
        let r = inside.isNull ? CGRect.zero : inside.offsetBy(dx: -box.minX, dy: -box.minY)
        ml.path = CGPath(rect: CGRect(x: r.minX * z, y: r.minY * z, width: r.width * z, height: r.height * z), transform: nil)
        own.live.mask = ml
      }
    } else {
      own.live.mask = nil
    }
    FrameMeter.shared.noteWork("live ink", since: t0)
    CATransaction.commit()
  }

  /// Test builds: logs what could hide the live stroke where the pen is (the owner, 30 Nov 2026:
  /// on the page's right side it showed cut, then whole once the page drew the kept stroke).
  private func probeAbove(_ t: UITouch) {
    guard let canvas, let window = canvas.window else { return }
    let wp = t.location(in: window)
    var notes: [String] = []
    var v: UIView = canvas
    while let sup = v.superview {
      if let i = sup.subviews.firstIndex(of: v), i + 1 < sup.subviews.count {
        for s in sup.subviews[(i + 1)...] where !s.isHidden && s.alpha > 0.01 && s.bounds.contains(s.convert(wp, from: window)) {
          notes.append("view \(type(of: s)) \(Int(s.frame.minX)),\(Int(s.frame.minY)) \(Int(s.frame.width))x\(Int(s.frame.height)) bg=\(s.backgroundColor == nil ? "-" : "set")")
        }
      }
      v = sup
    }
    let cp = t.location(in: canvas)
    for l in canvas.layer.sublayers ?? [] where l !== own.live && l.zPosition >= own.live.zPosition && !l.isHidden && l.frame.contains(cp) {
      notes.append("layer \(type(of: l)) z=\(l.zPosition)")
    }
    let lf = own.live.frame
    let local = CGPoint(x: cp.x - lf.minX, y: cp.y - lf.minY)
    let maskPath = (own.live.mask as? CAShapeLayer)?.path
    notes.append("live \(Int(lf.minX)),\(Int(lf.minY)) \(Int(lf.width))x\(Int(lf.height)) pen \(Int(cp.x)),\(Int(cp.y)) canvas \(Int(canvas.bounds.minX)),\(Int(canvas.bounds.minY)) \(Int(canvas.bounds.width))x\(Int(canvas.bounds.height)) content \(Int(canvas.contentSize.width))x\(Int(canvas.contentSize.height)) zoom \(canvas.zoomScale)")
    notes.append("mask \(maskPath.map { "\($0.boundingBox.integral) has-pen=\($0.contains(local))" } ?? "none") pieces \(own.live.sublayers?.count ?? 0) attached \(own.live.superlayer === canvas.layer) clips \(canvas.clipsToBounds)")
    FrameMeter.shared.event("probe right: " + notes.joined(separator: " | "))
  }

  func clearLive() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    own.live.contents = nil
    own.live.sublayers?.forEach { $0.removeFromSuperlayer() }
    own.live.mask = nil
    CATransaction.commit()
  }

  /// The stroke is kept: its live picture stays on until the canvas shows it, and the next stroke
  /// is drawn in a new one. Kept a moment later, so a scribble to delete or a stroke that became a
  /// shape (which end on the same lift) can still say it isn't.
  /// [traced]: written by hand with a pen (not a straight highlighter line), so it may be an arrow.
  private func hand(_ pen: PenSlot, _ inputs: InkInputs, began: Date, traced: Bool = false) {
    guard let canvas, !inputs.points.isEmpty else { return clearLive() }
    let lifted = Date()
    showLive(pen, inputs)
    let shown = own.live
    own.handedIn.append(shown)
    let next = CALayer()
    next.zPosition = shown.zPosition
    canvas.layer.addSublayer(next)
    own.live = next
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      if self.hold.dropSince.map({ began >= $0 }) ?? false {
        self.forgetArrowLine()
        self.letGo(shown, now: true)
        return
      }
      let s = self.stroke(pen, inputs, id: newId())
      self.own.kept.append((s.id, began))
      if self.own.kept.count > 50 { self.own.kept.removeFirst() }
      self.commit(remove: [], add: [.ink(s)])
      if traced { if !self.splitTable(after: s, pen: pen) { _ = self.autoArrow(after: s, pen: pen, lifted: lifted) } } else { self.forgetArrowLine() }
      // The live picture goes in the frame the page shows the kept stroke (or the clean arrow that
      // took its place): never both, never neither.
      self.afterRender { self.letGo(shown, now: false) }
    }
  }

  private func letGo(_ shown: CALayer, now: Bool) {
    shown.removeFromSuperlayer()
    own.handedIn.removeAll { $0 === shown }
  }

  /// Ids of strokes kept from here that began at or after [since].
  func ownStrokes(since: Date) -> Set<String> {
    Set(own.kept.filter { $0.began >= since }.map(\.id))
  }
}

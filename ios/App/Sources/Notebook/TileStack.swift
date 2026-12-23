import UIKit

/// The page in two sets of tiles, the way pro notes apps layer it (30 Nov 2026):
/// - `back`: what's behind the writing (paper, PDF pages, pictures at the back), which hardly ever
///   changes;
/// - `front`: fills, the writing, shapes, text and pictures brought to the front, see-through
///   between them, put together over the back by the GPU.
///
/// With one set, taking a stroke away meant painting the paper and PDF under it again, on the
/// processor, so the eraser's delay grew with what it took (a big shape, a sweep through many
/// strokes) where Android's GPU tiles never show one. Now writing changes repaint only the front,
/// and what goes is let through to the back in the same frame (`hide`), whatever its size, until
/// the front's new pictures are up.
@MainActor
final class TileStack {
  let back: PageTiles
  let front: PageTiles
  private let sharp: PdfSharpener

  init(host: CALayer, painter: PagesLayer) {
    let back = PageTiles(host: host, painter: painter, layer: .backdrop)
    self.back = back
    sharp = PdfSharpener(host: host, painter: painter) { [weak back] area in
      painter.touch()
      back?.invalidate(area)
    }
    front = PageTiles(host: host, painter: painter, layer: .content)
  }

  func setView(world: CGSize, visible: CGRect, zoom: CGFloat, screen: CGFloat) {
    back.setView(world: world, visible: visible, zoom: zoom, screen: screen)
    front.setView(world: world, visible: visible, zoom: zoom, screen: screen)
    sharp.look(visible: visible, pixels: zoom * screen, scale: PageTiles.scale(back.target), screen: screen)
  }

  /// What's under [area] is drawn again: only the writing's tiles when [writingOnly] (writing,
  /// shapes and text changed; the paper and PDF under them didn't).
  func invalidate(_ area: CGRect?, writingOnly: Bool = false) {
    if area == nil, !writingOnly { return invalidateWhole() }
    if !writingOnly {
      back.invalidate(area)
      sharp.changed(area)
    }
    front.invalidate(area)
  }

  private var whole = 0

  /// The whole page changes (its paper, light or dark): the paper and the writing go up together. The
  /// paper is drawn far quicker, so on its own it left dark writing on dark paper until the writing
  /// was ready (the owner, 23 Dec 2026).
  private func invalidateWhole() {
    whole += 1
    let ticket = whole, began = CACurrentMediaTime()
    let look: () -> Void = { [weak self] in
      guard let self, self.whole == ticket, self.back.held, self.back.allReady, self.front.allReady else { return }
      self.releaseWhole()
      FrameMeter.shared.event("whole page changed in \(Int((CACurrentMediaTime() - began) * 1000))ms")
    }
    back.readied = look
    front.readied = look
    back.hold()
    front.hold()
    back.invalidate(nil)
    sharp.changed(nil)
    front.invalidate(nil)
    look()
    // Never longer than this, whatever is still being drawn.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
      guard let self, self.whole == ticket else { return }
      self.releaseWhole()
    }
  }

  private func releaseWhole() {
    back.readied = {}
    front.readied = {}
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    back.release()
    front.release()
    CATransaction.commit()
  }

  /// Whether something asked for isn't on screen yet.
  var busy: Bool { back.busy || front.busy }

  func drawNow(_ area: CGRect, writingOnly: Bool = false) {
    if !writingOnly {
      back.drawNow(area)
      sharp.changed(area)
    }
    front.drawNow(area)
  }

  /// Runs [f] in the frame both sets show every change asked for so far.
  func whenShown(_ f: @escaping () -> Void) {
    back.whenShown { [weak self] in
      guard let self else { return f() }
      self.front.whenShown(f)
    }
  }

  func reset(shift: CGVector = .zero) {
    sharp.changed(nil)
    back.reset(shift: shift)
    front.reset(shift: shift)
  }

  /// See `PageTiles.waitsForNow`.
  var waitsForNow: Bool {
    get { front.waitsForNow }
    set {
      back.waitsForNow = newValue
      front.waitsForNow = newValue
    }
  }

  var onScreenOnly: Bool {
    get { front.onScreenOnly }
    set {
      back.onScreenOnly = newValue
      front.onScreenOnly = newValue
    }
  }

  /// What's on screen now (page units).
  var onScreen: CGRect { front.visible }

  // MARK: Letting through

  private var holes: [(n: Int, layers: [CALayer])] = []
  private var holeCount = 0

  /// What's at [outlines] (shape layers) and [pictures] (fills that went) stops showing in this frame:
  /// the back's pictures are put over the front's there, cut to them, and [kept] (what stays there,
  /// bottom first, each with the page it's kept to, if any) drawn back over. All in page units.
  /// [pages]: what went only shows on these (nil: anywhere). [area]: where all this is, on screen.
  ///
  /// One group holding everything once (see ErasePatch.swift): see-through ink drawn back more than
  /// once came out darker.
  func hide(_ outlines: [CAShapeLayer], pictures: [CALayer] = [], keep kept: [(layer: CALayer, clip: CGRect?)] = [], pages: [CGRect]? = nil, area: CGRect, in host: CALayer) {
    holeCount += 1
    guard !(outlines.isEmpty && pictures.isEmpty), !area.isEmpty else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    // Page units come from each holder's bounds, no transforms (Core Animation applies a
    // sublayerTransform to the mask too).
    func holder() -> CALayer {
      let l = CALayer()
      l.anchorPoint = .zero
      l.bounds = area
      l.position = .zero
      return l
    }
    func put(_ l: CALayer, in parent: CALayer, clip: CGRect? = nil) {
      let box = clip ?? area
      if l is CAShapeLayer {
        l.anchorPoint = .zero
        l.bounds = box
        l.position = box.origin
      }
      guard let clip else { return parent.addSublayer(l) }
      let window = CALayer()
      window.anchorPoint = .zero
      window.bounds = clip
      window.position = clip.origin
      window.masksToBounds = true
      window.addSublayer(l)
      parent.addSublayer(window)
    }
    let patch = CALayer()
    patch.anchorPoint = .zero
    patch.frame = area
    patch.zPosition = 1
    patch.masksToBounds = true
    let content = holder()
    var paper = back.shown(over: area)
    // A PDF drawn sharp over its tiles (zoomed in).
    if let p = sharp.patch, p.rect.intersects(area) { paper.append((p.rect, p.image)) }
    for (rect, image) in paper {
      let l = CALayer()
      l.frame = rect
      l.contents = image
      l.contentsGravity = .resize
      l.edgeAntialiasingMask = []
      content.addSublayer(l)
    }
    for k in kept { put(k.layer, in: content, clip: k.clip.flatMap { $0.contains(area) ? nil : $0 }) }
    patch.addSublayer(content)

    let mask = CALayer()
    mask.anchorPoint = .zero
    mask.frame = CGRect(origin: .zero, size: area.size)
    let gone = CALayer()
    gone.anchorPoint = .zero
    gone.frame = mask.frame
    if let pages, !pages.contains(where: { $0.contains(area) }) {
      let limit = CAShapeLayer()
      limit.anchorPoint = .zero
      limit.bounds = area
      limit.position = .zero
      let path = CGMutablePath()
      path.addRects(pages.map { $0.intersection(area) }.filter { !$0.isNull })
      limit.path = path
      limit.fillColor = UIColor.black.cgColor
      gone.mask = limit
    }
    let what = holder()
    for o in outlines { put(o, in: what) }
    for p in pictures { put(p, in: what) }
    gone.addSublayer(what)
    mask.addSublayer(gone)
    patch.mask = mask
    host.addSublayer(patch)
    CATransaction.commit()
    holes.append((holeCount, [patch]))
  }

  /// The holes up to [upTo] go in the frame the front's pictures show what they hid gone.
  func unhideWhenShown(upTo: Int? = nil) {
    let n = upTo ?? holeCount
    front.whenShown { [weak self] in self?.unhide(upTo: n) }
  }

  func unhide(upTo: Int = .max) {
    guard holes.contains(where: { $0.n <= upTo }) else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for h in holes where h.n <= upTo {
      for l in h.layers { l.removeFromSuperlayer() }
    }
    CATransaction.commit()
    holes.removeAll { $0.n <= upTo }
  }
}

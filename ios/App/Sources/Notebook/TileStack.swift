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

  init(host: CALayer, painter: PagesLayer) {
    back = PageTiles(host: host, painter: painter, layer: .backdrop)
    front = PageTiles(host: host, painter: painter, layer: .content)
  }

  func setView(world: CGSize, visible: CGRect, zoom: CGFloat, screen: CGFloat) {
    back.setView(world: world, visible: visible, zoom: zoom, screen: screen)
    front.setView(world: world, visible: visible, zoom: zoom, screen: screen)
  }

  /// What's under [area] is drawn again: only the writing's tiles when [writingOnly] (writing,
  /// shapes and text changed; the paper and PDF under them didn't).
  func invalidate(_ area: CGRect?, writingOnly: Bool = false) {
    if !writingOnly { back.invalidate(area) }
    front.invalidate(area)
  }

  func drawNow(_ area: CGRect, writingOnly: Bool = false) {
    if !writingOnly { back.drawNow(area) }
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
    back.reset(shift: shift)
    front.reset(shift: shift)
  }

  var onScreenOnly: Bool {
    get { front.onScreenOnly }
    set {
      back.onScreenOnly = newValue
      front.onScreenOnly = newValue
    }
  }

  // MARK: Letting through

  private var holes: [(n: Int, layers: [CALayer])] = []
  private var holeCount = 0

  /// What's at [outlines] (shape layers in page units: the outlines of what went) stops showing in
  /// this frame: the back's pictures are put over the front's there, cut to those outlines, and
  /// [kept] (what stays of it, the precise eraser's pieces) drawn back over them. Returns a number
  /// for `unhide`, once the front's own pictures show the change.
  /// [pictures]: fills that went, as their pictures (page units), whose own coloured part is let through.
  @discardableResult
  /// [kept]: each with the page it's kept to (nil: none), so a stroke run off its page stays hidden
  /// past the edge here too.
  /// [only]: where it may be let through at all (page units; nil: anywhere).
  /// [fillsUnder]: fills that stay, drawn back over the paper first (before [kept]): the patch is
  /// the paper's, and an erased line over a fill showed a white line through it for a moment.
  func hide(_ outlines: [CAShapeLayer], pictures: [(rect: CGRect, image: CGImage, flipX: Bool, flipY: Bool)] = [], fillsUnder: [(rect: CGRect, image: CGImage, flipX: Bool, flipY: Bool)] = [], keep kept: [(layer: CAShapeLayer, clip: CGRect?)] = [], only: CGPath? = nil, in host: CALayer) -> Int {
    holeCount += 1
    guard !(outlines.isEmpty && pictures.isEmpty) else { return holeCount }
    var box = outlines.reduce(CGRect.null) { $0.union($1.path?.boundingBoxOfPath.insetBy(dx: -$1.lineWidth, dy: -$1.lineWidth) ?? .null) }
    for p in pictures { box = box.union(p.rect) }
    guard !box.isNull else { return holeCount }
    var made: [CALayer] = []
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (rect, image) in back.shown(over: box) {
      // In page units, no transforms (Core Animation applies a sublayerTransform to the mask too):
      // each layer's bounds start where the tile does.
      func place(_ l: CALayer) {
        l.anchorPoint = .zero
        l.bounds = rect
        l.position = .zero
      }
      let patch = CALayer()
      patch.anchorPoint = .zero
      patch.frame = rect
      patch.zPosition = 1
      patch.contents = image
      patch.contentsGravity = .resize
      let mask = CALayer()
      mask.anchorPoint = .zero
      mask.frame = CGRect(origin: .zero, size: rect.size)
      // What went, kept to [only] (a mask of its own on the layer holding it).
      let gone = CALayer()
      gone.anchorPoint = .zero
      gone.frame = CGRect(origin: .zero, size: rect.size)
      if let only {
        let limit = CAShapeLayer()
        place(limit)
        limit.path = only
        limit.fillColor = UIColor.black.cgColor
        gone.mask = limit
      }
      mask.addSublayer(gone)
      for o in outlines {
        let l = Self.copy(o)
        place(l)
        gone.addSublayer(l)
      }
      if !pictures.isEmpty {
        let holder = CALayer()
        place(holder)
        for p in pictures {
          let l = CALayer()
          l.frame = p.rect
          l.contents = p.image
          l.contentsGravity = .resize
          l.setAffineTransform(CGAffineTransform(scaleX: p.flipX ? -1 : 1, y: p.flipY ? -1 : 1))
          holder.addSublayer(l)
        }
        gone.addSublayer(holder)
      }
      patch.mask = mask
      if !fillsUnder.isEmpty {
        let holder = CALayer()
        place(holder)
        for p in fillsUnder {
          let l = CALayer()
          l.frame = p.rect
          l.contents = p.image
          l.contentsGravity = .resize
          l.setAffineTransform(CGAffineTransform(scaleX: p.flipX ? -1 : 1, y: p.flipY ? -1 : 1))
          holder.addSublayer(l)
        }
        patch.addSublayer(holder)
      }
      for k in kept {
        let l = Self.copy(k.layer)
        if let clip = k.clip {
          // A window onto its page, in page units like everything else here.
          let holder = CALayer()
          place(holder)
          let window = CALayer()
          window.anchorPoint = .zero
          window.position = clip.origin
          window.bounds = clip
          window.masksToBounds = true
          l.frame = clip
          l.bounds = clip
          window.addSublayer(l)
          holder.addSublayer(window)
          patch.addSublayer(holder)
        } else {
          place(l)
          patch.addSublayer(l)
        }
      }
      host.addSublayer(patch)
      made.append(patch)
    }
    CATransaction.commit()
    holes.append((holeCount, made))
    return holeCount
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

  private static func copy(_ s: CAShapeLayer) -> CAShapeLayer {
    let l = CAShapeLayer()
    l.path = s.path
    l.fillColor = s.fillColor
    l.strokeColor = s.strokeColor
    l.lineWidth = s.lineWidth
    l.lineCap = s.lineCap
    l.lineJoin = s.lineJoin
    l.miterLimit = s.miterLimit
    return l
  }
}

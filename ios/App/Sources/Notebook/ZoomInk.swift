import PencilKit
import TaliCore
import UIKit

/// The page and the writing while she pinches (the owner's videos, 28 Nov 2026).
///
/// PencilKit keeps its writing drawn sharp for the zoom it's at and draws it all again for a new
/// one: zooming in, the writing stayed blurry until the fingers lifted; zooming out quickly, it was
/// gone for a moment, then came back bit by bit. And the page's tiles (paper, pictures, shapes,
/// text, writing under shapes) are drawn for each level of zoom as it's reached, so zooming out
/// showed the page's things loading again.
///
/// So while the page rests, pictures of it are drawn ahead, off the main thread: the page as the
/// tiles draw it, for a wide area round the screen (several screens each way), and the writing as
/// PencilKit draws it, sharp for the screen and coarser for the wide area. As a pinch begins they're
/// put in at once: the page's picture under the page's tiles (any tile not drawn yet shows it
/// instead of blank paper; a drawn tile is opaque and covers it), the writing's picture over the
/// page with PencilKit's own views hidden. While the pinch goes on, what's on screen is drawn again
/// as sharp as the zoom asks whenever the picture has gone soft. Once it's over and PencilKit has
/// drawn the writing for the new zoom, PencilKit's views come back and the writing's picture goes;
/// the page's picture stays under the tiles a moment longer, and goes at once if the page changes.
struct ZoomInkState {
  /// Bumped for each picture asked for, and when one is given up, so a late one is dropped.
  var ticket = 0
  /// The writing's picture, over the page, in page units.
  var view: UIView?
  /// The page's picture, under the page's tiles, in page units.
  var backdrop: UIView?
  /// PencilKit's own views, hidden while the writing's picture stands in, with their opacity.
  var hidden: [(view: UIView, alpha: CGFloat)] = []
  /// A pinch is going on.
  var pinching = false
  /// The sharp picture of what's on screen, what it covers (page units) and its pixels per unit.
  var close: CALayer?
  var closeArea = CGRect.null
  var closeScale: CGFloat = 0
  /// A sharper picture is being drawn.
  var sharpening = false
  /// Pictures drawn ahead while the page rests, and whether that's under way.
  var ready: ZoomPictures?
  var preparing = false
  var prepareTicket = 0
  /// Bumped whenever PencilKit's drawing is set or she writes, so pictures of older writing aren't used.
  var inkVersion = 0
}

/// Pictures of the page and the writing round the screen (see `ZoomInkState`).
struct ZoomPictures: @unchecked Sendable {
  var inkVersion: Int
  var pageGeneration: Int
  /// The wide area, and the page's and the writing's pictures of it.
  var wide: CGRect
  var page: CGImage?
  var inkWide: CGImage?
  /// The screen and a little round it, and the writing's sharp picture of it.
  var close: CGRect
  var inkClose: CGImage?
  var closeScale: CGFloat
}

@MainActor enum ZoomInkNote {
  static var told = false
}

extension NoteCanvas.Coordinator {
  /// Most pixels each picture may hold.
  private static let zoomPicturePixels: CGFloat = 3_000_000
  /// How far round the screen the wide pictures reach, in screens on every side.
  private static let zoomInkReach: CGFloat = 2
  /// How long the page rests before pictures are drawn ahead.
  private static let zoomPrepareWait: TimeInterval = 0.6

  private var seenArea: CGRect {
    guard let canvas else { return .null }
    let z = max(canvas.zoomScale, 0.01)
    return CGRect(x: canvas.bounds.minX / z, y: canvas.bounds.minY / z, width: canvas.bounds.width / z, height: canvas.bounds.height / z)
  }

  /// Draws the pictures for [wide] and [close] off the main thread, then hands them to [done] on it.
  private func drawZoomPictures(wide: CGRect, close: CGRect, page: Bool, ahead: Bool = false, _ done: @escaping (ZoomPictures) -> Void) {
    guard let canvas, let pages else { return }
    let z = max(canvas.zoomScale, 0.01)
    let screen = canvas.traitCollection.displayScale
    let wideScale = min(z * screen, (Self.zoomPicturePixels / max(wide.width * wide.height, 1)).squareRoot())
    let closeScale = min(z * screen, (Self.zoomPicturePixels / max(close.width * close.height, 1)).squareRoot())
    let dark = parent.settings.dark
    let layer = pages.pages
    nonisolated(unsafe) let drawing = Self.visibleInk(canvas.drawing)
    let hasInk = !drawing.strokes.isEmpty
    let base = ZoomPictures(
      inkVersion: zoomInk.inkVersion, pageGeneration: layer.generation, wide: wide, close: close, closeScale: closeScale)
    nonisolated(unsafe) let finish = done
    // Drawn ahead at a lower priority, out of the way of the page's own tiles.
    DispatchQueue.global(qos: ahead ? .utility : .userInitiated).async {
      var pictures = base
      if page {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let size = CGSize(width: max(wide.width * wideScale, 1), height: max(wide.height * wideScale, 1))
        pictures.page = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
          let cg = ctx.cgContext
          cg.scaleBy(x: wideScale, y: wideScale)
          cg.translateBy(x: -wide.minX, y: -wide.minY)
          cg.clip(to: wide)
          layer.paint(in: cg, scale: wideScale, pdf: .picture)
        }.cgImage
      }
      if hasInk {
        let style = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        style.performAsCurrent {
          pictures.inkWide = drawing.image(from: wide, scale: wideScale).cgImage
          pictures.inkClose = drawing.image(from: close, scale: closeScale).cgImage
        }
      }
      let result = pictures
      DispatchQueue.main.async { finish(result) }
    }
  }

  /// The strokes PencilKit shows (those it hides behind an empty mask are drawn by the notebook).
  static func visibleInk(_ d: PKDrawing) -> PKDrawing {
    guard d.strokes.contains(where: isHidden) else { return d }
    return PKDrawing(strokes: d.strokes.filter { !isHidden($0) })
  }

  /// The page has come to rest (or changed): pictures for the next pinch are drawn a moment later.
  func prepareZoomPictures() {
    zoomInk.prepareTicket += 1
    let ticket = zoomInk.prepareTicket
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.zoomPrepareWait) { [weak self] in
      guard let self, ticket == self.zoomInk.prepareTicket, !self.zoomInk.pinching, !self.zoomInk.preparing,
        let canvas = self.canvas, let pages = self.pages, canvas.window != nil,
        !canvas.isDragging, !canvas.isDecelerating, !canvas.isZooming
      else { return }
      let seen = self.seenArea
      let world = CGRect(origin: .zero, size: pages.worldSize)
      let wide = seen.insetBy(dx: -seen.width * Self.zoomInkReach, dy: -seen.height * Self.zoomInkReach).intersection(world)
      let close = seen.insetBy(dx: -seen.width * 0.25, dy: -seen.height * 0.25).intersection(world)
      guard !wide.isNull, !close.isNull, wide.width > 0, close.width > 0 else { return }
      self.zoomInk.preparing = true
      self.drawZoomPictures(wide: wide, close: close, page: true, ahead: true) { [weak self] pictures in
        guard let self else { return }
        self.zoomInk.preparing = false
        // Kept only if nothing changed meanwhile (else the next rest draws them again).
        if ticket == self.zoomInk.prepareTicket, pictures.inkVersion == self.zoomInk.inkVersion,
          pictures.pageGeneration == self.pages?.pages.generation
        {
          self.zoomInk.ready = pictures
        }
      }
    }
  }

  /// PencilKit's drawing was set, or she wrote: pictures of the writing drawn before are out of date.
  func zoomInkChanged() {
    zoomInk.inkVersion += 1
    zoomInk.ready = nil
    if !zoomInk.pinching { prepareZoomPictures() }
  }

  /// The page's tiles were asked to draw again: its picture is out of date, under the tiles too.
  func zoomBackdropStale() {
    zoomInk.ready = nil
    if !zoomInk.pinching {
      removeZoomBackdrop()
      prepareZoomPictures()
    }
  }

  private func removeZoomBackdrop() {
    guard let b = zoomInk.backdrop else { return }
    zoomInk.backdrop = nil
    b.removeFromSuperview()
  }

  /// A pinch begins (the scroll view's own or the endless canvas's).
  func zoomInkBegin() {
    guard canvas != nil, let pages else { return }
    zoomInk.pinching = true
    zoomInk.prepareTicket += 1
    // Still standing in from the last pinch (PencilKit hadn't caught up yet): it carries on.
    if zoomInk.view != nil || zoomInk.backdrop != nil {
      zoomInk.ticket += 1
      return
    }
    zoomInk.ticket += 1
    let seen = seenArea
    if let r = zoomInk.ready, r.inkVersion == zoomInk.inkVersion, r.pageGeneration == pages.pages.generation, r.wide.contains(seen) {
      // Drawn ahead: in at once, before PencilKit or the tiles drop anything.
      putInZoomPictures(r)
      return
    }
    let world = CGRect(origin: .zero, size: pages.worldSize)
    let wide = seen.insetBy(dx: -seen.width * Self.zoomInkReach, dy: -seen.height * Self.zoomInkReach).intersection(world)
    let close = seen.insetBy(dx: -seen.width * 0.25, dy: -seen.height * 0.25).intersection(world)
    guard !wide.isNull, !close.isNull, wide.width > 0, close.width > 0 else { return }
    let ticket = zoomInk.ticket
    drawZoomPictures(wide: wide, close: close, page: true) { [weak self] pictures in
      guard let self, ticket == self.zoomInk.ticket, self.zoomInk.pinching, self.zoomInk.view == nil, self.zoomInk.backdrop == nil else { return }
      self.putInZoomPictures(pictures)
    }
  }

  /// PencilKit's own views: whatever the canvas holds that isn't the notebook's.
  private func pencilKitViews() -> [UIView] {
    guard let canvas else { return [] }
    let plainOurs: [UIView] = patches + [zoomInk.view, zoomInk.backdrop, liftCover].compactMap { $0 }
    return canvas.subviews.filter { v in
      let name = NSStringFromClass(type(of: v))
      // The notebook's own classes (named "TalisNotes.…", or mangled with "10TalisNotes" when nested or private).
      if name.contains("TalisNotes") || name.hasPrefix("_UIScrollView") || v is UITextView { return false }
      if plainOurs.contains(where: { $0 === v }) { return false }
      return v.alpha > 0 && !v.isHidden
    }
  }

  private func putInZoomPictures(_ p: ZoomPictures) {
    guard let canvas, let pages else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if let page = p.page {
      let b = UIView(frame: .zero)
      b.isUserInteractionEnabled = false
      b.isOpaque = false
      b.backgroundColor = .clear
      b.layer.anchorPoint = .zero
      let l = CALayer()
      l.frame = p.wide
      l.contents = page
      l.contentsGravity = .resize
      l.minificationFilter = .trilinear
      b.layer.addSublayer(l)
      // Under the page's tiles, over the plain paper under them.
      canvas.insertSubview(b, belowSubview: pages)
      zoomInk.backdrop = b
    }
    if p.inkWide != nil || p.inkClose != nil {
      let own = pencilKitViews()
      if own.isEmpty {
        if !ZoomInkNote.told {
          ZoomInkNote.told = true
          CrashNote.log("zoom stand-in: no PencilKit views among \(canvas.subviews.map { NSStringFromClass(type(of: $0)) })")
        }
      } else {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        v.isOpaque = false
        v.backgroundColor = .clear
        v.layer.anchorPoint = .zero
        for (rect, image) in [(p.wide, p.inkWide), (p.close, p.inkClose)] {
          guard let image else { continue }
          let l = CALayer()
          l.frame = rect
          l.contents = image
          l.contentsGravity = .resize
          l.minificationFilter = .trilinear
          v.layer.addSublayer(l)
          if rect == p.close { zoomInk.close = l }
        }
        canvas.insertSubview(v, aboveSubview: highlights ?? pages)
        zoomInk.view = v
        zoomInk.closeArea = p.close
        zoomInk.closeScale = p.closeScale
        zoomInk.hidden = own.map { (view: $0, alpha: $0.alpha) }
        for o in own { o.alpha = 0 }
      }
    }
    layoutZoomInk()
    CATransaction.commit()
  }

  /// The pictures follow the zoom, as the page's own layers do.
  func layoutZoomInk() {
    guard let canvas, let pages else { return }
    let z = canvas.zoomScale
    for v in [zoomInk.view, zoomInk.backdrop].compactMap({ $0 }) {
      v.bounds = CGRect(origin: .zero, size: pages.worldSize)
      v.transform = CGAffineTransform(scaleX: z, y: z)
      v.layer.position = .zero
    }
    sharpenZoomInk()
  }

  /// While she holds a pinch, what's on screen is drawn again as sharp as the zoom now asks, off the
  /// main thread, whenever the picture has gone soft or no longer covers the screen (as Android's
  /// tiles are drawn again while the view rests).
  func sharpenZoomInk() {
    guard let canvas, let pages, zoomInk.pinching, zoomInk.view != nil, !zoomInk.sharpening else { return }
    let z = max(canvas.zoomScale, 0.01)
    let screen = canvas.traitCollection.displayScale
    let seen = seenArea
    let world = CGRect(origin: .zero, size: pages.worldSize)
    let want = z * screen
    if zoomInk.closeArea.contains(seen.intersection(world)), zoomInk.closeScale >= want * 0.85 { return }
    let area = seen.insetBy(dx: -seen.width * 0.15, dy: -seen.height * 0.15).intersection(world)
    guard !area.isNull, area.width > 0, area.height > 0 else { return }
    let scale = min(want, (Self.zoomPicturePixels / (area.width * area.height)).squareRoot())
    let dark = parent.settings.dark
    let ticket = zoomInk.ticket
    zoomInk.sharpening = true
    nonisolated(unsafe) let d = Self.visibleInk(canvas.drawing)
    DispatchQueue.global(qos: .userInitiated).async {
      let style = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
      var image: CGImage?
      style.performAsCurrent { image = d.image(from: area, scale: scale).cgImage }
      nonisolated(unsafe) let done = image
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.zoomInk.sharpening = false
        guard ticket == self.zoomInk.ticket, let v = self.zoomInk.view, let done else { return }
        let l = CALayer()
        l.frame = area
        l.contents = done
        l.contentsGravity = .resize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The sharper picture goes over the old one before that goes, so nothing blinks.
        v.layer.addSublayer(l)
        self.zoomInk.close?.removeFromSuperlayer()
        CATransaction.commit()
        self.zoomInk.close = l
        self.zoomInk.closeArea = area
        self.zoomInk.closeScale = scale
        // The fingers may have moved on meanwhile.
        self.sharpenZoomInk()
      }
    }
  }

  /// The pinch is over: PencilKit's views come back once it has drawn the writing for this zoom.
  func zoomInkEnd() {
    zoomInk.pinching = false
    guard zoomInk.view != nil || zoomInk.backdrop != nil else {
      zoomInk.ticket += 1
      prepareZoomPictures()
      return
    }
    let ticket = zoomInk.ticket
    afterRender { [weak self] in self?.zoomInkDone(ticket) }
  }

  /// PencilKit shows the writing itself again and the writing's picture goes; the page's picture
  /// stays under the tiles while they're drawn for the new zoom (they cover it as they come).
  /// [ticket]: only for the pictures it was asked for (nil: whichever are up, now).
  func zoomInkDone(_ ticket: Int? = nil) {
    guard !zoomInk.pinching || ticket == nil else { return }
    if let ticket, ticket != zoomInk.ticket { return }
    zoomInk.ticket += 1
    let mine = zoomInk.ticket
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for h in zoomInk.hidden { h.view.alpha = h.alpha }
    zoomInk.view?.removeFromSuperview()
    CATransaction.commit()
    zoomInk.hidden = []
    zoomInk.view = nil
    zoomInk.close = nil
    zoomInk.closeArea = .null
    zoomInk.closeScale = 0
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
      guard let self, self.zoomInk.ticket == mine, !self.zoomInk.pinching else { return }
      self.removeZoomBackdrop()
    }
    prepareZoomPictures()
  }
}

import PencilKit
import TaliCore
import UIKit

/// The writing while she pinches. PencilKit keeps its writing drawn sharp for the zoom it's at and
/// draws it all again for a new one; zooming out quickly from close in, it dropped what it had
/// before the new drawing was ready, and the writing was gone from the screen for a moment, then
/// came back bit by bit (the owner's video, 28 Nov 2026). So as a pinch begins, a picture of the
/// writing is drawn off the main thread, as PencilKit draws it: sharp for what's on screen, and
/// coarser for a wide area round it that zooming out brings into view. It scales with the page like
/// the page's own layers, and PencilKit's views are hidden while it stands in. Once the pinch is
/// over and PencilKit has drawn the writing for the new zoom, its views come back and the picture goes.
struct ZoomInkState {
  /// Bumped for each picture asked for, and when one is given up, so a late one is dropped.
  var ticket = 0
  /// The picture standing in for PencilKit's writing, in page units.
  var view: UIView?
  /// PencilKit's own views, hidden while the picture stands in.
  var hidden: [UIView] = []
  /// A pinch is going on.
  var pinching = false
  /// The sharp picture of what's on screen, what it covers (page units) and its pixels per unit.
  var close: CALayer?
  var closeArea = CGRect.null
  var closeScale: CGFloat = 0
  /// A sharper picture is being drawn.
  var sharpening = false
}

@MainActor enum ZoomInkNote {
  static var told = false
}

extension NoteCanvas.Coordinator {
  /// Most pixels the two pictures may hold between them.
  private static let zoomInkPixels: CGFloat = 8_000_000
  /// How far round the screen the wide picture reaches, in screens on every side.
  private static let zoomInkReach: CGFloat = 2

  /// A pinch begins (the scroll view's own or the endless canvas's).
  func zoomInkBegin() {
    guard let canvas, let pages else { return }
    zoomInk.pinching = true
    // Still standing in from the last pinch (PencilKit hadn't caught up yet): it carries on.
    if zoomInk.view != nil { return }
    let drawing = canvas.drawing
    guard drawing.strokes.contains(where: { !Self.isHidden($0) }) else { return }
    let z = max(canvas.zoomScale, 0.01)
    let screen = canvas.traitCollection.displayScale
    let world = CGRect(origin: .zero, size: pages.worldSize)
    let seen = CGRect(x: canvas.bounds.minX / z, y: canvas.bounds.minY / z, width: canvas.bounds.width / z, height: canvas.bounds.height / z)
    let close = seen.insetBy(dx: -seen.width * 0.25, dy: -seen.height * 0.25).intersection(world)
    let wide = seen.insetBy(dx: -seen.width * Self.zoomInkReach, dy: -seen.height * Self.zoomInkReach).intersection(world)
    guard !close.isNull, !wide.isNull, close.width > 0, close.height > 0 else { return }
    let half = Self.zoomInkPixels / 2
    let closeScale = min(z * screen, (half / (close.width * close.height)).squareRoot())
    let wideScale = min(z * screen, (half / (wide.width * wide.height)).squareRoot())
    let dark = parent.settings.dark
    zoomInk.ticket += 1
    let ticket = zoomInk.ticket
    nonisolated(unsafe) let d = drawing
    DispatchQueue.global(qos: .userInteractive).async {
      let style = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
      var wideImage: CGImage?, closeImage: CGImage?
      style.performAsCurrent {
        wideImage = d.image(from: wide, scale: wideScale).cgImage
        closeImage = d.image(from: close, scale: closeScale).cgImage
      }
      nonisolated(unsafe) let done = (wideImage, closeImage)
      DispatchQueue.main.async { [weak self] in
        self?.zoomInkReady(ticket, wide: (wide, done.0), close: (close, done.1))
      }
    }
  }

  private func zoomInkReady(_ ticket: Int, wide: (CGRect, CGImage?), close: (CGRect, CGImage?)) {
    // Given up (the pinch was over before it came, or PencilKit's drawing changed).
    guard let canvas, let pages, ticket == zoomInk.ticket, zoomInk.pinching, zoomInk.view == nil,
      let wideImage = wide.1, let closeImage = close.1
    else { return }
    // PencilKit's own views, to hide; without them nothing could stand in for it.
    let own = canvas.subviews.filter { NSStringFromClass(type(of: $0)).hasPrefix("PK") && $0.alpha > 0 && !$0.isHidden }
    guard !own.isEmpty else {
      // Noted once, so a report from the owner says what PencilKit's views are called on that iPad.
      if !ZoomInkNote.told {
        ZoomInkNote.told = true
        CrashNote.log("zoom stand-in: no PencilKit views among \(canvas.subviews.map { NSStringFromClass(type(of: $0)) })")
      }
      return
    }
    let v = UIView(frame: .zero)
    v.isUserInteractionEnabled = false
    v.isOpaque = false
    v.backgroundColor = .clear
    v.layer.anchorPoint = .zero
    for (rect, image) in [(wide.0, wideImage), (close.0, closeImage)] {
      let l = CALayer()
      l.frame = rect
      l.contents = image
      l.contentsGravity = .resize
      // Smooth when zoomed far out (the wide picture shrinks a lot).
      l.minificationFilter = .trilinear
      v.layer.addSublayer(l)
      if rect == close.0 { zoomInk.close = l }
    }
    zoomInk.closeArea = close.0
    zoomInk.closeScale = CGFloat(closeImage.width) / max(close.0.width, 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    canvas.insertSubview(v, aboveSubview: highlights ?? pages)
    zoomInk.view = v
    layoutZoomInk()
    zoomInk.hidden = own
    for o in own { o.alpha = 0 }
    CATransaction.commit()
  }

  /// The picture follows the zoom, as the page's own layers do.
  func layoutZoomInk() {
    guard let canvas, let pages, let v = zoomInk.view else { return }
    let z = canvas.zoomScale
    v.bounds = CGRect(origin: .zero, size: pages.worldSize)
    v.transform = CGAffineTransform(scaleX: z, y: z)
    v.layer.position = .zero
    sharpenZoomInk()
  }

  /// While she holds a pinch, what's on screen is drawn again as sharp as the zoom now asks, off the
  /// main thread, whenever the picture has gone soft or no longer covers the screen (as Android's
  /// tiles are drawn again while the view rests): zoomed in and held, the writing used to stay
  /// blurry until the fingers lifted.
  func sharpenZoomInk() {
    guard let canvas, let pages, zoomInk.pinching, zoomInk.view != nil, !zoomInk.sharpening else { return }
    let z = max(canvas.zoomScale, 0.01)
    let screen = canvas.traitCollection.displayScale
    let seen = CGRect(x: canvas.bounds.minX / z, y: canvas.bounds.minY / z, width: canvas.bounds.width / z, height: canvas.bounds.height / z)
    let want = z * screen
    if zoomInk.closeArea.contains(seen.intersection(CGRect(origin: .zero, size: pages.worldSize))), zoomInk.closeScale >= want * 0.8 { return }
    let area = seen.insetBy(dx: -seen.width * 0.15, dy: -seen.height * 0.15).intersection(CGRect(origin: .zero, size: pages.worldSize))
    guard !area.isNull, area.width > 0, area.height > 0 else { return }
    let scale = min(want, (Self.zoomInkPixels / 2 / (area.width * area.height)).squareRoot())
    let dark = parent.settings.dark
    let ticket = zoomInk.ticket
    zoomInk.sharpening = true
    nonisolated(unsafe) let d = canvas.drawing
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
    guard zoomInk.view != nil else {
      zoomInk.ticket += 1
      return
    }
    let ticket = zoomInk.ticket
    afterRender { [weak self] in self?.zoomInkDone(ticket) }
  }

  /// PencilKit shows the writing itself again, and the picture goes. [ticket]: only for the picture
  /// it was asked for (nil: whichever is up, now).
  func zoomInkDone(_ ticket: Int? = nil) {
    guard let v = zoomInk.view, !zoomInk.pinching || ticket == nil else { return }
    if let ticket, ticket != zoomInk.ticket { return }
    zoomInk.ticket += 1
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for o in zoomInk.hidden { o.alpha = 1 }
    v.removeFromSuperview()
    CATransaction.commit()
    zoomInk.hidden = []
    zoomInk.view = nil
    zoomInk.close = nil
    zoomInk.closeArea = .null
    zoomInk.closeScale = 0
  }
}

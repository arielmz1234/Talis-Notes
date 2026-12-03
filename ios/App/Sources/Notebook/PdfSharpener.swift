import UIKit

/// Sharpens imported PDF pages behind the scenes, so moving about never waits for the PDF (Android's
/// `SharpPdf.refresh`): the tiles show the page's picture at once (`SharpPage`), and
/// - pages on screen or next to it are drawn from the PDF as whole pictures, which their tiles then use;
/// - zoomed in past what those hold, the part on screen is drawn again from the PDF once the view rests,
///   in one piece over the paper's tiles and under the writing's.
/// One at a time, always whatever the screen needs most by then.
@MainActor
final class PdfSharpener {
  /// How long the view rests before the part on screen is drawn sharp (Android's `SHARP_WAIT_MS`).
  static let wait: TimeInterval = 0.14
  /// How far round the screen it's drawn, so a small move is still sharp.
  static let room: CGFloat = 0.15

  private weak var host: CALayer?
  private let painter: PagesLayer
  private let repaint: (CGRect) -> Void
  private var visible = CGRect.null
  /// Screen pixels, and the tiles' pixels, per world unit.
  private var pixels: CGFloat = 1
  private var scale: CGFloat = 1
  private var screen: CGFloat = 2
  private var moves = 0
  private var settled = false
  private var zooming = false
  private var looked: CFTimeInterval = 0
  private var working = false
  /// Pages drawn while near the screen: not again until they've been away, even if memory ran short.
  private var made: Set<String> = []
  /// The sharp part that's up, and what counts as a newer page than the one it was drawn from.
  private(set) var patch: (rect: CGRect, scale: CGFloat, image: CGImage)?
  private let layer = CALayer()
  private var turn = 0
  private let under: PdfUnderlay

  init(host: CALayer, painter: PagesLayer, repaint: @escaping (CGRect) -> Void) {
    self.host = host
    self.painter = painter
    self.repaint = repaint
    under = PdfUnderlay(host: host)
    // Between the paper's tiles and the writing's (see `PageTiles.put`).
    layer.zPosition = -150
    layer.edgeAntialiasingMask = []
  }

  func look(visible: CGRect, pixels: CGFloat, scale: CGFloat, screen: CGFloat) {
    guard visible != self.visible || pixels != self.pixels else { return }
    zooming = pixels != self.pixels
    self.visible = visible
    self.pixels = pixels
    self.scale = scale
    self.screen = screen
    rest()
    let now = CACurrentMediaTime()
    if now - looked > 0.1 {
      looked = now
      under.look(painter.pdfPages, at: visible.midY)
      if !zooming { next() }
    }
  }

  /// What's behind the writing changed under [area] (nil: anywhere).
  func changed(_ area: CGRect?) {
    turn += 1
    if let p = patch, area.map({ $0.intersects(p.rect) }) ?? true { drop() }
    rest()
  }

  private func rest() {
    settled = false
    moves += 1
    let n = moves
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.wait) { [weak self] in
      guard let self, self.moves == n else { return }
      self.settled = true
      self.zooming = false
      self.under.look(self.painter.pdfPages, at: self.visible.midY)
      self.next()
    }
  }

  private func drop() {
    guard patch != nil else { return }
    patch = nil
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.removeFromSuperlayer()
    layer.contents = nil
    CATransaction.commit()
  }

  private func next() {
    guard !working, !zooming, !visible.isNull else { return }
    let pages = painter.pdfPages
    if settled, let area = partWanted(pages) { return drawPart(area) }
    let near = visible.insetBy(dx: 0, dy: -visible.height * 0.35)
    let mid = visible.midY
    let close = pages.filter { $0.rect.intersects(near) }.sorted { gap($0.rect, mid) < gap($1.rect, mid) }.prefix(3)
    let scale = self.scale
    func tag(_ p: SharpPage) -> String { "\(p.name)@\(scale)" }
    made.formIntersection(close.map { tag($0.page) })
    guard let p = close.first(where: { !made.contains(tag($0.page)) && $0.page.wantsPicture($0.rect, for: scale) }) else { return }
    made.insert(tag(p.page))
    working = true
    let page = p.page, rect = p.rect
    DispatchQueue.global(qos: .userInitiated).async {
      page.makePicture(rect, for: scale)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.working = false
        self.repaint(rect)
        self.next()
      }
    }
  }

  private func gap(_ r: CGRect, _ y: CGFloat) -> CGFloat { max(r.minY - y, y - r.maxY, 0) }

  /// What to draw sharp: nil when the tiles' pictures do, or the part that's up still does.
  private func partWanted(_ pages: [(id: String, rect: CGRect, page: SharpPage)]) -> CGRect? {
    let deep = pages.filter { $0.rect.intersects(visible) && pixels > SharpPage.pictureScale($0.rect, for: scale) * 1.1 }
    guard !deep.isEmpty else {
      drop()
      return nil
    }
    if let p = patch, p.scale >= pixels * 0.9, p.scale <= pixels * 1.6 {
      let box = p.rect.insetBy(dx: -0.5, dy: -0.5)
      if deep.allSatisfy({ box.contains($0.rect.intersection(visible)) }) { return nil }
    }
    // Whole pixels from the screen's corner, so it lies exactly on the screen's own.
    let dx = (visible.width * Self.room * pixels).rounded() / pixels, dy = (visible.height * Self.room * pixels).rounded() / pixels
    return visible.insetBy(dx: -dx, dy: -dy)
  }

  private func drawPart(_ area: CGRect) {
    let w = Int((area.width * pixels).rounded()), h = Int((area.height * pixels).rounded())
    guard w > 0, h > 0 else { return }
    working = true
    let painter = self.painter, pixels = self.pixels, screen = self.screen, asked = turn
    let rect = CGRect(x: area.minX, y: area.minY, width: CGFloat(w) / pixels, height: CGFloat(h) / pixels)
    DispatchQueue.global(qos: .userInitiated).async {
      var image: CGImage?
      if let cg = SharpPage.bitmap(w, h) {
        cg.translateBy(x: 0, y: CGFloat(h))
        cg.scaleBy(x: pixels, y: -pixels)
        cg.translateBy(x: -rect.minX, y: -rect.minY)
        cg.clip(to: rect)
        _ = painter.paint(in: cg, scale: pixels / max(screen, 1), pdf: .lines, part: .backdrop)
        image = cg.makeImage()
      }
      nonisolated(unsafe) let done = image
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.working = false
        // Changed meanwhile: what's drawn is out of date.
        if asked == self.turn, let done { self.show(done, rect, pixels) }
        // Nothing came of it: not again until the view moves.
        if done != nil { self.next() }
      }
    }
  }

  private func show(_ image: CGImage, _ rect: CGRect, _ scale: CGFloat) {
    patch = (rect, scale, image)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.frame = rect
    layer.contents = image
    if layer.superlayer == nil { host?.addSublayer(layer) }
    CATransaction.commit()
  }
}

/// Small copies of the PDF pages round the screen, always up under the tiles: however quick the scroll,
/// a page shows (soft for a moment), never white.
@MainActor
private final class PdfUnderlay {
  /// How many pages are kept, nearest first (about 1 MB each).
  static let most = 20

  private weak var host: CALayer?
  private var up: [String: CALayer] = [:]
  private var wanted: [(id: String, rect: CGRect, page: SharpPage)] = []
  private var failed: Set<String> = []
  private var loading = false

  init(host: CALayer) {
    self.host = host
  }

  func look(_ pages: [(id: String, rect: CGRect, page: SharpPage)], at y: CGFloat) {
    guard !(pages.isEmpty && up.isEmpty), !y.isNaN, y.isFinite else { return }
    func gap(_ r: CGRect) -> CGFloat { abs(r.midY - y) }
    wanted = Array(pages.sorted { gap($0.rect) < gap($1.rect) }.prefix(Self.most))
    let ids = Set(wanted.map(\.id))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (id, l) in up where !ids.contains(id) {
      l.removeFromSuperlayer()
      up[id] = nil
    }
    for p in wanted {
      if let l = up[p.id], l.frame != p.rect { l.frame = p.rect }
    }
    CATransaction.commit()
    load()
  }

  private func load() {
    guard !loading, let p = wanted.first(where: { up[$0.id] == nil && !failed.contains($0.id) }) else { return }
    loading = true
    let page = p.page, id = p.id
    DispatchQueue.global(qos: .userInitiated).async {
      nonisolated(unsafe) let image = page.small()
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.loading = false
        if let image {
          if let now = self.wanted.first(where: { $0.id == id }) { self.show(image, id, now.rect) }
        } else {
          self.failed.insert(id)
        }
        self.load()
      }
    }
  }

  private func show(_ image: CGImage, _ id: String, _ rect: CGRect) {
    let l = CALayer()
    l.contents = image
    // Under every tile (see `PageTiles.put`).
    l.zPosition = -250
    l.edgeAntialiasingMask = []
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    l.frame = rect
    host?.addSublayer(l)
    CATransaction.commit()
    up[id] = l
  }
}

import PencilKit
import TaliCore
import UIKit

/// What's picked up from the page layer (shapes, text, pictures, fills, locked writing): these keep
/// the layer's lists and the database in step, and carry what's picked up in an overlay while it's
/// dragged (redrawing the page's tiles every frame would flicker).
extension NoteCanvas.Coordinator {
  /// The notebook's shapes as drawn now.
  var shapes: [ShapeRow] { pages?.pages.under.shapes ?? [] }

  /// Makes [new] the notebook's shapes: what changed is saved, what's gone is removed.
  func setShapes(_ new: [ShapeRow]) {
    guard let pages else { return }
    let old = pages.pages.under.shapes
    if old == new { return }
    let keep = Set(new.map(\.id))
    var before: [String: ShapeRow] = [:]
    for s in old { before[s.id] = s }
    let changed = new.filter { before[$0.id] != $0 }.map(\.itemRow)
    save(remove: old.map(\.id).filter { !keep.contains($0) }) { changed }
    pages.pages.under.shapes = new
    let after = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    redrawPage(unionOf(old.filter { after[$0.id] != $0 } + new.filter { before[$0.id] != $0 }), writingOnly: true)
    touch()
  }

  /// The page is drawn again under [area] (world units; nil: nothing changed). What it showed
  /// stays up until the new tiles are all ready (see PageTiles).
  /// [writingOnly]: only writing, shapes or text changed, so only the tiles over the paper are
  /// drawn again (see TileStack).
  func redrawPage(_ area: CGRect?, writingOnly: Bool = false) {
    guard let pages, let area else { return }
    pages.tiles.invalidate(area.insetBy(dx: -4, dy: -4), writingOnly: writingOnly)
  }

  /// Everything on the page is drawn again (the paper changed, a picture paper came in).
  func redrawWholePage() {
    pages?.tiles.invalidate(nil)
  }

  /// Takes what's picked up off the page and into the overlay, ready to be carried.
  func liftShapes() {
    guard let canvas, let pages else { return }
    let under = pages.pages.under
    lasso.lifted = under
    lasso.liftedBack = false
    let picked = lasso.picked
    let upShapes = under.shapes.filter { picked.contains($0.id) }, upTexts = under.texts.filter { picked.contains($0.id) }
    let upPictures = under.pictures.filter { picked.contains($0.row.id) }, upFills = under.fills.filter { picked.contains($0.row.id) }
    let upInk = under.lockedDrawn.filter { picked.contains($0.stroke.id) }
    guard !(upShapes.isEmpty && upTexts.isEmpty && upPictures.isEmpty && upFills.isEmpty && upInk.isEmpty) else { return }
    lasso.liftedBack = upPictures.contains { !$0.row.front }
    lasso.overlayTicket += 1
    let z = canvas.zoomScale
    let scale = canvas.traitCollection.displayScale
    func placed(_ world: CGRect) -> CALayer {
      let l = CALayer()
      l.frame = CGRect(x: world.minX * z, y: world.minY * z, width: world.width * z, height: world.height * z)
      l.contentsScale = scale
      return l
    }
    var layers: [CALayer] = upPictures.filter { !$0.row.front }.map { pic in
      let l = placed(pic.rect)
      l.contents = pic.image
      return l
    }
    layers += upFills.map { fill in
      let l = placed(CGRect(fill.row.rect))
      l.contents = fill.image
      l.setAffineTransform(CGAffineTransform(scaleX: fill.row.flipX ? -1 : 1, y: fill.row.flipY ? -1 : 1))
      return l
    }
    layers += upShapes.map { (s: ShapeRow) -> CALayer in
      let l = CAShapeLayer()
      l.name = s.id
      l.drawsShapes()
      trace(s, on: l, zoom: z)
      return l
    }
    // Text boxes and locked writing ride along as pictures of themselves at this zoom.
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    layers += upTexts.map { t in
      let f = TextLook.frame(t)
      let l = placed(f)
      l.contents = UIGraphicsImageRenderer(size: l.frame.size, format: format).image { ctx in
        ctx.cgContext.scaleBy(x: z, y: z)
        var shown = t
        if parent.settings.dark { shown.color = DarkInk.onDarkPaper(t.color) }
        TextLook.attributed(shown).draw(with: CGRect(x: 0, y: 0, width: f.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil)
      }.cgImage
      return l
    }
    layers += upPictures.filter(\.row.front).map { pic in
      let l = placed(pic.rect)
      l.contents = pic.image
      return l
    }
    // Whole while carried, as the rest of the writing (see liftInk).
    if let l = carriedInkLayer(upInk) { layers.append(l) }
    var left = under
    left.shapes.removeAll { picked.contains($0.id) }
    left.texts.removeAll { picked.contains($0.id) }
    left.pictures.removeAll { picked.contains($0.row.id) }
    left.fills.removeAll { picked.contains($0.row.id) }
    left.setLockedInk(under.lockedInk.filter { !picked.contains($0.id) }) { self.page(of: $0) }
    // Without actions: left to animate, the lifted shapes faded in while the page's had already gone.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    lasso.shapeLayer.sublayers = layers
    lasso.shapeLayer.setAffineTransform(.identity)
    CATransaction.commit()
    pages.pages.under = left
    redrawPage(lasso.bounds, writingOnly: !lasso.liftedBack)
  }

  /// The overlay shows what it carries in the frame the page shows itself without it (see
  /// `afterRender`): never twice (darker, where it's see-through) or nowhere.
  func revealCarried() {
    lasso.revealTicket += 1
    let ticket = lasso.revealTicket
    let hiddenAt = CACurrentMediaTime()
    // The tiles under it drawn now: the page shows itself without it in this frame, so the copy
    // shows at once (it was hidden 170-190 ms, half of a quick move: the owner's video, 30 Nov 2026).
    // Not hidden first: an explicit transaction goes to the screen at once, so the copy blinked out
    // while the tiles were drawn (a flicker on a quick move, 30 Nov 2026).
    if let b = lasso.bounds, let pages {
      // Only the tiles over the paper, unless pictures at the back or fills were picked up: the
      // paper and PDF under writing didn't change.
      pages.tiles.drawNow(b, writingOnly: !lasso.liftedBack)
      FrameMeter.shared.event("tiles under the pick-up drawn in \(Int((CACurrentMediaTime() - hiddenAt) * 1000))ms")
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      lasso.shapeLayer.opacity = 1
      CATransaction.commit()
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    lasso.shapeLayer.opacity = 0
    CATransaction.commit()
    afterRender { [weak self] in
      guard let self, self.lasso.revealTicket == ticket else { return }
      FrameMeter.shared.event("carried copy hidden for \(Int((CACurrentMediaTime() - hiddenAt) * 1000))ms")
      self.lasso.shapeLayer.opacity = 1
    }
  }

  /// Writing carried whole (its page doesn't cut it while it moves), the highlighter under the
  /// rest, drawn as the page draws it, at this zoom.
  func carriedInkLayer(_ strokes: [PageInk], detail: CGFloat = 1) -> CALayer? {
    guard let canvas, !strokes.isEmpty else { return nil }
    // Those its page cuts off are drawn whole; the rest are drawn as they are.
    let shown = InkWork.each(Self.highlighterFirst(strokes) { $0.stroke }) { $0.clip == nil ? $0 : PageInk($0.stroke, page: nil) }
    // With room round it: the writing is drawn as the page draws it, a little past PencilKit's own
    // bounds, and a tight picture cut the carried copy's ends (30 Nov 2026).
    let box = shown.reduce(CGRect.null) { $0.union($1.box) }.insetBy(dx: -12, dy: -12)
    guard !box.isNull, box.width > 0, box.height > 0 else { return nil }
    let z = canvas.zoomScale
    let scale = canvas.traitCollection.displayScale * detail
    let dark = parent.settings.dark
    let l = CALayer()
    l.name = Self.carriedInk
    l.frame = CGRect(x: box.minX * z, y: box.minY * z, width: box.width * z, height: box.height * z)
    l.contentsScale = scale
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    format.opaque = false
    l.contents = UIGraphicsImageRenderer(size: l.frame.size, format: format).image { ctx in
      let cg = ctx.cgContext
      cg.scaleBy(x: z, y: z)
      cg.translateBy(x: -box.minX, y: -box.minY)
      for m in shown {
        guard let outline = m.outline else { continue }
        cg.addPath(outline)
        cg.setFillColor(HighlightLook.colour(m.stroke, dark: dark))
        cg.fillPath()
      }
      // Drawn as the page draws writing (vector lines), so it looks the same carried as put down.
      for l in shown where l.outline == nil {
        if let lines = l.lines {
          lines.draw(in: cg, colour: UIColor(argb: dark ? DarkInk.onDarkPaper(l.stroke.color) : l.stroke.color).cgColor, px: z * scale)
        } else {
          l.stroke.draw(in: cg, dark: dark)
        }
      }
    }.cgImage
    return l
  }

  /// What was carried is put back where it was. With [redraw] off (a change to it follows at once)
  /// the overlay is left as it is, so nothing shows at the old place in between. The writing stays
  /// as the page has it (see `restack`).
  func restoreLifted(redraw: Bool = true) {
    guard let pages, var lifted = lasso.lifted else { return }
    lasso.lifted = nil
    lifted.ink = pages.pages.under.ink
    pages.pages.under = lifted
    guard redraw else { return }
    redrawPage(lasso.bounds)
    carryShapes(.identity)
  }

  private func trace(_ s: ShapeRow, on l: CAShapeLayer, zoom z: CGFloat) {
    // A table's filled cells lie under its lines, so its lines go on a layer of their own over them.
    if s.table != nil {
      let cells = s.filledAreas.map { outline, fill in
        let cell = CAShapeLayer(), path = CGMutablePath()
        path.addLines(between: outline.map { CGPoint(x: CGFloat($0.x) * z, y: CGFloat($0.y) * z) })
        path.closeSubpath()
        cell.path = path
        cell.fillColor = UIColor(argb: fill).cgColor
        return cell
      }
      let lines = CAShapeLayer()
      lines.drawsShapes()
      lines.path = s.outlinePath(scale: z)
      lines.fillColor = nil
      lines.strokeColor = UIColor(argb: parent.settings.dark ? DarkInk.onDarkPaper(s.inkColor) : s.inkColor).cgColor
      lines.lineWidth = CGFloat(s.size) * z
      l.path = nil
      l.sublayers = cells + [lines]
      return
    }
    l.path = s.outlinePath(scale: z)
    l.strokeColor = UIColor(argb: parent.settings.dark ? DarkInk.onDarkPaper(s.inkColor) : s.inkColor).cgColor
    l.lineWidth = CGFloat(s.size) * z
    if let fill = s.fill, s.geometry.closed { l.fillColor = UIColor(argb: fill).cgColor } else { l.fillColor = UIColor.clear.cgColor }
  }

  /// What's carried follows the drag: moved, resized or turned by [t] (world units).
  /// While a resize grows the carried writing well past the detail its picture has (by 1.5×, up to
  /// 6× the screen's and about 4000 pixels across), its picture is drawn again finer, at the same
  /// place: magnified, a tiny stroke pulled big in one go looked blocky until it was put down.
  func sharpenCarriedInk(for s: Float) {
    guard let canvas, !lasso.carriedStrokes.isEmpty else { return }
    let want = min(max(CGFloat(s), 1), 6)
    guard want > lasso.carriedDetail * 1.5 else { return }
    guard let old = lasso.shapeLayer.sublayers?.first(where: { $0.name == Self.carriedInk }) else { return }
    let px = max(old.bounds.width, old.bounds.height) * canvas.traitCollection.displayScale * want
    guard px <= 4000 else { return }
    guard let fresh = carriedInkLayer(lasso.carriedStrokes, detail: want) else { return }
    lasso.carriedDetail = want
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    old.contents = fresh.contents
    old.contentsScale = fresh.contentsScale
    CATransaction.commit()
  }

  func carryShapes(_ t: Affine) {
    guard let canvas, lasso.shapeLayer.sublayers?.isEmpty == false else { return }
    let z = canvas.zoomScale
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    lasso.shapeLayer.setAffineTransform(CGAffineTransform(a: CGFloat(t.a), b: CGFloat(t.b), c: CGFloat(t.c), d: CGFloat(t.d), tx: CGFloat(t.tx) * z, ty: CGFloat(t.ty) * z))
    CATransaction.commit()
  }

  /// The one shape carried, drawn as it is now (a dot of it is being dragged).
  func showLive(_ s: ShapeRow) {
    guard let canvas, let l = lasso.shapeLayer.sublayers?.compactMap({ $0 as? CAShapeLayer }).first(where: { $0.name == s.id }) else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    trace(s, on: l, zoom: canvas.zoomScale)
    CATransaction.commit()
  }

  /// The shapes carried, drawn [size] thick (the menu's thickness slider is moving).
  func showThickness(_ size: Float) {
    for var s in lasso.lifted?.shapes ?? [] where lasso.picked.contains(s.id) {
      s.size = size
      showLive(s)
    }
  }

  /// The overlay goes in the frame the page shows again what it carried (see `afterRender`).
  func dropShapes() {
    lasso.overlayTicket += 1
    let ticket = lasso.overlayTicket
    afterRender { [weak self] in
      guard let self, self.lasso.overlayTicket == ticket else { return }
      self.lasso.revealTicket += 1
      self.lasso.shapeLayer.sublayers = nil
      self.lasso.shapeLayer.setAffineTransform(.identity)
      self.lasso.shapeLayer.opacity = 1
    }
  }
}
